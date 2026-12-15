import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../models/library_groups.dart';
import '../../../models/player_state_model.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../../ui/widgets/detail/ambient_color_extractor.dart';
import '../../artist_splitter.dart';
import '../../audio/aura_audio_handler.dart';
import '../../audio/playback_controller.dart';
import '../../database/app_database.dart';
import '../../metadata/artist_cover_service.dart';
import '../../metadata/embedded_metadata_writer.dart';
import '../../metadata/metadata_scanner.dart';
import '../../metadata/pending_tag_write_service.dart';
import '../../permissions/folder_picker_service.dart';
import '../../services/file_deletion_service.dart';
import '../../storage/app_storage_guard.dart';
import '../../utils/path_utils.dart';
import '../playback_providers.dart';

export 'track_selection_provider.dart';

part 'library_metadata_mutations.dart';
part 'library_playlist_mutations.dart';

/// Sort columns for the Tracks view.
enum TrackSortField {
  title,
  artist,
  album,
  genre,
  duration,
}

/// Complete state of the music library managed by [LibraryNotifier].
class LibraryState {
  final List<Track> tracks;
  final List<Playlist> playlists;
  final Map<String, String> artistCovers;
  final AppSettings settings;
  final bool isInitialized;
  final bool isScanning;
  final bool isManualScan;
  final int scanCurrent;
  final int scanTotal;
  final String scanCurrentFile;
  final ScanSummary? lastScanSummary;
  final String searchQuery;
  final TrackSortField sortField;
  final bool sortAscending;

  const LibraryState({
    this.tracks = const [],
    this.playlists = const [],
    this.artistCovers = const {},
    this.settings = const AppSettings(),
    this.isInitialized = false,
    this.isScanning = false,
    this.isManualScan = false,
    this.scanCurrent = 0,
    this.scanTotal = 0,
    this.scanCurrentFile = '',
    this.lastScanSummary,
    this.searchQuery = '',
    this.sortField = TrackSortField.title,
    this.sortAscending = true,
  });

  Track? trackByPath(String? path) {
    if (path == null) return null;
    for (final t in tracks) {
      if (pathsEqual(t.path, path)) return t;
    }
    return null;
  }

  Set<String> get favoritePaths {
    for (final pl in playlists) {
      if (pl.id == SmartPlaylistIds.favorites) {
        return pl.trackPaths.toSet();
      }
    }
    return const {};
  }

  LibraryState copyWith({
    List<Track>? tracks,
    List<Playlist>? playlists,
    Map<String, String>? artistCovers,
    AppSettings? settings,
    bool? isInitialized,
    bool? isScanning,
    bool? isManualScan,
    int? scanCurrent,
    int? scanTotal,
    String? scanCurrentFile,
    ScanSummary? Function()? lastScanSummary,
    String? searchQuery,
    TrackSortField? sortField,
    bool? sortAscending,
  }) {
    return LibraryState(
      tracks: tracks ?? this.tracks,
      playlists: playlists ?? this.playlists,
      artistCovers: artistCovers ?? this.artistCovers,
      settings: settings ?? this.settings,
      isInitialized: isInitialized ?? this.isInitialized,
      isScanning: isScanning ?? this.isScanning,
      isManualScan: isManualScan ?? this.isManualScan,
      scanCurrent: scanCurrent ?? this.scanCurrent,
      scanTotal: scanTotal ?? this.scanTotal,
      scanCurrentFile: scanCurrentFile ?? this.scanCurrentFile,
      lastScanSummary:
          lastScanSummary != null ? lastScanSummary() : this.lastScanSummary,
      searchQuery: searchQuery ?? this.searchQuery,
      sortField: sortField ?? this.sortField,
      sortAscending: sortAscending ?? this.sortAscending,
    );
  }
}

/// Provides the initialized [AppDatabase] singleton (overridden in `main()`).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('appDatabaseProvider must be overridden at startup');
});

/// Optional mobile/desktop `AuraAudioHandler` initialized at startup.
final auraAudioHandlerProvider = Provider<AuraAudioHandler?>((ref) => null);

/// Flag enabling native audio plugins (disabled in widget tests).
final enableNativeAudioProvider = Provider<bool>((ref) => true);

/// Abstract base exposing shared helpers to `LibraryNotifier` mixins.
abstract class _LibraryNotifierBase extends Notifier<LibraryState> {
  AppDatabase get _db => ref.read(appDatabaseProvider);
  bool _pathsEqual(String a, String b) => pathsEqual(a, b);
  void markPathUpdating(String trackPath);
  void unmarkPathUpdating(
    String trackPath, {
    Duration cooldown = const Duration(seconds: 3),
  });
  void applyUpdatedTrack(Track updated);
}

/// Central library store notifier (Riverpod port of `python/core/library_store.py`).
class LibraryNotifier extends _LibraryNotifierBase
    with _LibraryMetadataMutations, _LibraryPlaylistMutations {
  final List<StreamSubscription<FileSystemEvent>> _watchSubscriptions = [];
  final Map<String, DateTime> _updatingPathsUntil = <String, DateTime>{};
  Timer? _watchDebounceTimer;
  Timer? _resumeDebounceTimer;
  DateTime? _lastResumeSyncAt;
  bool _pendingResync = false;
  bool _isDeltaScanning = false;

  @override
  LibraryState build() {
    ref.onDispose(_disposeWatchers);
    Future.microtask(_loadInitialData);
    return const LibraryState();
  }

  void _disposeWatchers() {
    _watchDebounceTimer?.cancel();
    _watchDebounceTimer = null;
    _resumeDebounceTimer?.cancel();
    _resumeDebounceTimer = null;
    for (final sub in _watchSubscriptions) {
      unawaited(sub.cancel());
    }
    _watchSubscriptions.clear();
  }

  void _setupDirectoryWatchers(List<String> folders) {
    _disposeWatchers();
    if (Platform.isIOS || !FileSystemEntity.isWatchSupported) return;

    for (final rawFolder in folders) {
      final dir = Directory(p.normalize(rawFolder));
      if (!dir.existsSync()) continue;
      try {
        final sub = dir.watch(recursive: true).listen(
          _handleWatchEvent,
          onError: (Object _) {},
        );
        _watchSubscriptions.add(sub);
      } catch (_) {
        if (Platform.isLinux || Platform.isMacOS) {
          try {
            final sub = dir.watch(recursive: false).listen(
              _handleWatchEvent,
              onError: (Object _) {},
            );
            _watchSubscriptions.add(sub);
          } catch (_) {}
        }
      }
    }
  }

  String _normWatchPath(String path) => normalizePathKey(path);

  /// Temporarily suppresses file-watcher deletion/move handling and background
  /// missing-track pruning for [trackPath] while AuraPlayer itself rewrites the
  /// audio file (e.g., saving embedded lyrics tags).
  @override
  void markPathUpdating(String trackPath) {
    if (trackPath.isEmpty) return;
    _updatingPathsUntil[_normWatchPath(trackPath)] =
        DateTime.now().add(const Duration(seconds: 30));
  }

  /// Ends active write suppression for [trackPath] after a short [cooldown] so
  /// delayed OS watcher events from atomic file replacement are also ignored.
  @override
  void unmarkPathUpdating(
    String trackPath, {
    Duration cooldown = const Duration(seconds: 3),
  }) {
    if (trackPath.isEmpty) return;
    final key = _normWatchPath(trackPath);
    if (cooldown <= Duration.zero) {
      _updatingPathsUntil.remove(key);
    } else {
      _updatingPathsUntil[key] = DateTime.now().add(cooldown);
    }
  }

  /// Returns `true` while [trackPath] is actively being rewritten by the app
  /// or within its post-write watcher cooldown window.
  bool isPathUpdating(String trackPath) {
    if (trackPath.isEmpty || _updatingPathsUntil.isEmpty) return false;
    final key = _normWatchPath(trackPath);
    final until = _updatingPathsUntil[key];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _updatingPathsUntil.remove(key);
      return false;
    }
    return true;
  }

  /// Test hook to simulate a file-watcher delete/move event for [path].
  void handleWatchDeleteEventForTest(String path) =>
      _handleDeletedOrMovedPath(path);

  void _handleDeletedOrMovedPath(String eventPath) {
    if (isPathUpdating(eventPath)) {
      return;
    }
    final matches = state.tracks
        .where((t) => _pathsEqual(t.path, eventPath))
        .toList();
    if (matches.isNotEmpty) {
      final deletedPaths = matches.map((m) => m.path).toList();
      for (final m in matches) {
        unawaited(_db.deleteTrack(m.path));
      }
      unawaited(() async {
        await _db.removeTracksFromAllPlaylists(deletedPaths);
        final refreshedPlaylists = await _db.getAllPlaylists();
        state = state.copyWith(playlists: refreshedPlaylists);
      }());
      state = state.copyWith(
        tracks: state.tracks
            .where((t) => !_pathsEqual(t.path, eventPath))
            .toList(),
      );
      unawaited(
        ref.read(playbackControllerProvider).handleDeletedTracks(deletedPaths),
      );
    }
  }

  void _handleWatchEvent(FileSystemEvent event) {
    if (isPathUpdating(event.path)) {
      return;
    }
    if (event is FileSystemDeleteEvent || event is FileSystemMoveEvent) {
      _handleDeletedOrMovedPath(event.path);
    }

    _watchDebounceTimer?.cancel();
    _watchDebounceTimer = Timer(
      const Duration(milliseconds: 1500),
      _triggerWatchedResync,
    );
  }

  Future<void> _triggerWatchedResync() async {
    if (state.settings.musicFolders.isEmpty) return;
    if (state.isScanning) {
      _pendingResync = true;
      return;
    }
    _pendingResync = false;
    await _silentBackgroundDeltaCheck(state.settings.musicFolders);
    if (_pendingResync) {
      _pendingResync = false;
      unawaited(_triggerWatchedResync());
    }
  }

  Future<void> _loadInitialData() async {
    final settings = await _db.loadSettings();
    final tracks = await _db.getAllTracks();
    final playlists = await _db.getAllPlaylists();
    final artistCovers = await _db.getAllArtistCovers();

    state = state.copyWith(
      tracks: tracks,
      playlists: playlists,
      artistCovers: artistCovers,
      settings: settings,
      isInitialized: true,
    );

    if (settings.musicFolders.isNotEmpty) {
      _setupDirectoryWatchers(settings.musicFolders);
      unawaited(_silentBackgroundDeltaCheck(settings.musicFolders));
    }
  }

  /// Called when the app returns to foreground (`AppLifecycleState.resumed`).
  Future<void> onAppResumed() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    if (!state.isInitialized || state.settings.musicFolders.isEmpty) return;

    final now = DateTime.now();
    if (_lastResumeSyncAt != null &&
        now.difference(_lastResumeSyncAt!) < const Duration(seconds: 3)) {
      return;
    }

    _setupDirectoryWatchers(state.settings.musicFolders);

    _resumeDebounceTimer?.cancel();
    _resumeDebounceTimer = Timer(const Duration(milliseconds: 500), () async {
      if (state.isScanning || state.settings.musicFolders.isEmpty) return;
      final hasPerm = await FolderPickerService.hasAudioPermissions();
      if (!hasPerm) return;
      _lastResumeSyncAt = DateTime.now();
      await _silentBackgroundDeltaCheck(state.settings.musicFolders);
    });
  }

  Future<void> _silentBackgroundDeltaCheck(List<String> folders) async {
    if (state.isScanning || _isDeltaScanning || folders.isEmpty) return;
    _isDeltaScanning = true;
    try {
      final artworkCacheDir = await _db.getArtworkCacheDirectory();
      final summary = await MetadataScanner.scanFolders(
        database: _db,
        folders: folders,
        activeSeparators: state.settings.activeSeparators,
        artworkCacheDir: artworkCacheDir,
      );
      final effectiveMissingPaths = summary.missingPaths
          .where((path) => !isPathUpdating(path))
          .toList(growable: false);
      if (summary.added > 0 ||
          summary.updated > 0 ||
          effectiveMissingPaths.isNotEmpty) {
        if (effectiveMissingPaths.isNotEmpty) {
          await _db.removeTracksFromAllPlaylists(effectiveMissingPaths);
        }
        final refreshedTracks = await _db.getAllTracks();
        final refreshedPlaylists = await _db.getAllPlaylists();
        state = state.copyWith(
          tracks: refreshedTracks,
          playlists: refreshedPlaylists,
          lastScanSummary: () => summary,
        );
        if (effectiveMissingPaths.isNotEmpty) {
          await ref
              .read(playbackControllerProvider)
              .handleDeletedTracks(effectiveMissingPaths);
        }
      }
    } catch (_) {
    } finally {
      _isDeltaScanning = false;
    }
  }

  /// Opens the native folder picker and scans the chosen folder immediately.
  Future<ScanSummary?> selectAndScanMusicFolder() async {
    if (state.isScanning) return null;
    final pickedPath = await FolderPickerService.pickMusicDirectory();
    if (pickedPath == null || pickedPath.trim().isEmpty) {
      return null;
    }
    return addAndScanFolder(pickedPath);
  }

  /// Adds [folderPath] to persisted settings (if not already present) and scans it.
  Future<ScanSummary?> addAndScanFolder(String folderPath) async {
    final normalized = p.normalize(folderPath);
    final updatedFolders = List<String>.of(state.settings.musicFolders);
    if (!updatedFolders.any((f) => p.equals(f, normalized))) {
      updatedFolders.add(normalized);
      final updatedSettings = state.settings.copyWith(
        musicFolders: updatedFolders,
      );
      await _db.saveSettings(updatedSettings);
      state = state.copyWith(settings: updatedSettings);
      _setupDirectoryWatchers(updatedFolders);
    }
    return scanFolders([normalized]);
  }

  /// Scans [folders] and refreshes the in-memory track list.
  Future<ScanSummary?> scanFolders(
    List<String> folders, {
    bool forceFullRescan = false,
  }) async {
    if (state.isScanning || folders.isEmpty) return null;

    state = state.copyWith(
      isScanning: true,
      isManualScan: true,
      scanCurrent: 0,
      scanTotal: 0,
      scanCurrentFile: '',
    );

    try {
      final artworkCacheDir = await _db.getArtworkCacheDirectory();
      final summary = await MetadataScanner.scanFolders(
        database: _db,
        folders: folders,
        activeSeparators: state.settings.activeSeparators,
        artworkCacheDir: artworkCacheDir,
        forceFullRescan: forceFullRescan,
        onProgress: (current, total, filename) {
          state = state.copyWith(
            scanCurrent: current,
            scanTotal: total,
            scanCurrentFile: filename,
          );
        },
      );

      if (summary.missingPaths.isNotEmpty) {
        await _db.removeTracksFromAllPlaylists(summary.missingPaths);
      }
      final refreshedTracks = await _db.getAllTracks();
      final refreshedPlaylists = await _db.getAllPlaylists();
      state = state.copyWith(
        tracks: refreshedTracks,
        playlists: refreshedPlaylists,
        isScanning: false,
        isManualScan: false,
        lastScanSummary: () => summary,
      );
      ref.read(playbackControllerProvider).clearAllUnplayablePaths();
      if (summary.missingPaths.isNotEmpty) {
        await ref
            .read(playbackControllerProvider)
            .handleDeletedTracks(summary.missingPaths);
      }
      return summary;
    } catch (_) {
      state = state.copyWith(isScanning: false, isManualScan: false);
      return null;
    }
  }

  Future<ScanSummary?> rescanAllFolders({bool forceFullRescan = false}) async {
    if (state.settings.musicFolders.isEmpty) return null;
    return scanFolders(
      state.settings.musicFolders,
      forceFullRescan: forceFullRescan,
    );
  }

  Future<ScanSummary?> fullRescanAllFolders() =>
      rescanAllFolders(forceFullRescan: true);

  Future<void> removeMusicFolder(String folderPath) async {
    await _db.deleteTracksByFolder(folderPath);
    final updatedFolders = state.settings.musicFolders
        .where((f) => !p.equals(f, folderPath))
        .toList();
    final updatedSettings = state.settings.copyWith(
      musicFolders: updatedFolders,
    );
    await _db.saveSettings(updatedSettings);
    final refreshedTracks = await _db.getAllTracks();
    state = state.copyWith(
      settings: updatedSettings,
      tracks: refreshedTracks,
    );
    _setupDirectoryWatchers(updatedFolders);
  }

  Future<void> removeTrackFromLibrary(String trackPath) async {
    await _db.deleteTrack(trackPath);
    await _db.removeTracksFromAllPlaylists([trackPath]);
    final refreshedPlaylists = await _db.getAllPlaylists();
    state = state.copyWith(
      tracks: state.tracks.where((t) => !_pathsEqual(t.path, trackPath)).toList(),
      playlists: refreshedPlaylists,
    );
  }

  /// Permanently deletes [trackPaths] from disk across all platforms
  /// and ONLY removes confirmed deleted files from SQLite, playlists, UI state,
  /// and `QueueManager`.
  Future<FileDeletionResult> deleteTrackFilesFromDevice(
    List<String> trackPaths,
  ) async {
    if (trackPaths.isEmpty) return const FileDeletionResult();

    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return const FileDeletionResult(cancelled: true);
    }

    final wasPlaying = ref.read(playbackStateProvider).isPlaying;
    await ref
        .read(playbackControllerProvider)
        .releaseFileHandlesIfActive(trackPaths);

    final result = await FileDeletionService.deleteAudioFiles(trackPaths);
    final deletedPaths = result.deletedPaths;

    if (deletedPaths.isNotEmpty) {
      for (final path in deletedPaths) {
        await _db.deleteTrack(path);
      }
      await _db.removeTracksFromAllPlaylists(deletedPaths);
      final refreshedPlaylists = await _db.getAllPlaylists();

      final normDeleted = deletedPaths.map(normalizePathKey).toSet();
      state = state.copyWith(
        tracks: state.tracks
            .where((t) => !normDeleted.contains(normalizePathKey(t.path)))
            .toList(),
        playlists: refreshedPlaylists,
      );
      await ref.read(playbackControllerProvider).handleDeletedTracks(
            deletedPaths,
            wasPlayingOverride: wasPlaying,
          );
    }
    return result;
  }

  @override
  void applyUpdatedTrack(Track updated) {
    final next = state.tracks
        .map((t) => t.path == updated.path ? updated : t)
        .toList();
    state = state.copyWith(tracks: next);
  }

  Future<void> _reparseArtistsAfterSeparatorChange({
    required bool rescanFromDisk,
  }) async {
    final active = state.settings.activeSeparators;
    final changed = <Track>[];
    final nextTracks = <Track>[];
    for (final track in state.tracks) {
      final resplit = splitArtists(
        track.artists,
        active,
        userEdited: track.isMetadataUserEdited,
      );
      final resplitAlbum = splitArtists(
        track.albumArtists,
        active,
        userEdited: track.isMetadataUserEdited,
      );
      if (resplit.join('\u0000') != track.artists.join('\u0000') ||
          resplitAlbum.join('\u0000') != track.albumArtists.join('\u0000')) {
        final updatedTrack = track.copyWith(
          artists: resplit,
          albumArtists: resplitAlbum,
        );
        changed.add(updatedTrack);
        nextTracks.add(updatedTrack);
      } else {
        nextTracks.add(track);
      }
    }
    if (changed.isNotEmpty) {
      await _db.upsertTracks(changed);
      state = state.copyWith(tracks: nextTracks);
    }
    if (rescanFromDisk &&
        state.settings.musicFolders.isNotEmpty &&
        !state.isScanning) {
      unawaited(rescanAllFolders(forceFullRescan: true));
    }
  }

  /// Internal state read/write hooks used by sibling provider extensions.
  LibraryState get currentState => state;

  void updateLibraryState(LibraryState next) {
    state = next;
  }

  Future<void> persistSettings(AppSettings next) async {
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> reparseArtistsAfterSeparatorChange({
    required bool rescanFromDisk,
  }) =>
      _reparseArtistsAfterSeparatorChange(rescanFromDisk: rescanFromDisk);
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);
