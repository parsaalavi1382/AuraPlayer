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
import '../playback_providers.dart';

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
      if (t.path == path) return t;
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

/// Central library store notifier (Riverpod port of `python/core/library_store.py`).
class LibraryNotifier extends Notifier<LibraryState> {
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

  bool _pathsEqual(String a, String b) {
    final na = p.normalize(a);
    final nb = p.normalize(b);
    if (Platform.isWindows) {
      return na.toLowerCase() == nb.toLowerCase();
    }
    return na == nb;
  }

  void _setupDirectoryWatchers(List<String> folders) {
    _disposeWatchers();
    // iOS document-provider folders do not reliably support recursive
    // FileSystemEvent watchers; iOS relies on startup + onAppResumed scans.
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
        // On Linux (inotify watch limits) or restricted macOS folders, fall
        // back to a non-recursive watch or rely on startup/manual scans.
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

  String _normWatchPath(String path) {
    final normalized = p.normalize(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  /// Temporarily suppresses file-watcher deletion/move handling and background
  /// missing-track pruning for [trackPath] while AuraPlayer itself rewrites the
  /// audio file (e.g., saving embedded lyrics tags).
  void markPathUpdating(String trackPath) {
    if (trackPath.isEmpty) return;
    _updatingPathsUntil[_normWatchPath(trackPath)] =
        DateTime.now().add(const Duration(seconds: 30));
  }

  /// Ends active write suppression for [trackPath] after a short [cooldown] so
  /// delayed OS watcher events from atomic file replacement are also ignored.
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

  AppDatabase get _db => ref.read(appDatabaseProvider);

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
        lastScanSummary: () => summary,
      );
      if (summary.missingPaths.isNotEmpty) {
        await ref
            .read(playbackControllerProvider)
            .handleDeletedTracks(summary.missingPaths);
      }
      return summary;
    } catch (_) {
      state = state.copyWith(isScanning: false);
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
  /// (Android Scoped Storage via MediaStore, Desktop/iOS direct delete with
  /// active file-handle release), and ONLY removes confirmed deleted files
  /// from SQLite, all playlists/Favorites, UI state, and `QueueManager`.
  Future<FileDeletionResult> deleteTrackFilesFromDevice(
    List<String> trackPaths,
  ) async {
    if (trackPaths.isEmpty) return const FileDeletionResult();

    // Strictly require Android All Files Access before deleting files.
    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return const FileDeletionResult(cancelled: true);
    }

    // Capture prior playback state before releasing OS file handle (Windows).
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

      final normDeleted = deletedPaths
          .map(
            (x) => Platform.isWindows
                ? p.normalize(x).toLowerCase()
                : p.normalize(x),
          )
          .toSet();
      state = state.copyWith(
        tracks: state.tracks.where((t) {
          final nt = Platform.isWindows
              ? p.normalize(t.path).toLowerCase()
              : p.normalize(t.path);
          return !normDeleted.contains(nt);
        }).toList(),
        playlists: refreshedPlaylists,
      );
      await ref.read(playbackControllerProvider).handleDeletedTracks(
            deletedPaths,
            wasPlayingOverride: wasPlaying,
          );
    }
    return result;
  }

  /// Applies user-edited metadata and artwork immediately in SQLite and all
  /// active UI providers (`isMetadataUserEdited: true`), then either writes
  /// directly to the audio file on disk (when not currently playing) or
  /// enqueues a persistent deferred write via [PendingTagWriteService] (when
  /// currently playing) so playback and the queue are never interrupted.
  Future<({bool success, bool deferred, String? error})> saveTrackMetadata({
    required Track track,
    required MetadataPatch patch,
  }) async {
    // Strictly require Android All Files Access BEFORE applying edits or
    // enqueueing deferred writes for currently playing tracks.
    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return (
        success: false,
        deferred: false,
        error: 'All Files Access permission is required to edit metadata.',
      );
    }

    String? nextArtworkPath = track.artworkPath;
    bool nextHasArt = track.hasEmbeddedArt;
    String? persistedCoverFile = patch.coverFilePath;
    String? newlyCopiedCoverPath;

    if (patch.updateCover) {
      if (patch.removeCover) {
        nextArtworkPath = null;
        nextHasArt = false;
        persistedCoverFile = null;
      } else if (patch.coverFilePath != null &&
          File(patch.coverFilePath!).existsSync()) {
        try {
          final cacheDir = await _db.getArtworkCacheDirectory();
          await Directory(cacheDir).create(recursive: true);
          final ext = p.extension(patch.coverFilePath!).toLowerCase();
          final safeExt = (ext == '.png' || ext == '.webp') ? ext : '.jpg';
          final dest = File(
            p.join(
              cacheDir,
              'edited_${DateTime.now().millisecondsSinceEpoch}_${track.path.hashCode.abs()}$safeExt',
            ),
          );
          await File(patch.coverFilePath!).copy(dest.path);
          nextArtworkPath = dest.path;
          persistedCoverFile = dest.path;
          newlyCopiedCoverPath = dest.path;
          nextHasArt = true;
        } catch (_) {
          nextArtworkPath = patch.coverFilePath;
          nextHasArt = true;
        }
      }
    }

    final effectivePatch = MetadataPatch(
      title: patch.title,
      artists: patch.artists,
      album: patch.album,
      albumArtists: patch.albumArtists,
      genres: patch.genres,
      year: patch.year,
      updateTrackNumber: patch.updateTrackNumber,
      trackNumber: patch.trackNumber,
      updateDiscNumber: patch.updateDiscNumber,
      discNumber: patch.discNumber,
      updateCover: patch.updateCover,
      removeCover: patch.removeCover,
      coverFilePath: persistedCoverFile,
      coverMime: patch.coverMime,
      updateEmbeddedLyrics: patch.updateEmbeddedLyrics,
      embeddedLyrics: patch.embeddedLyrics,
    );

    final activePath = ref.read(playbackStateProvider).currentTrackPath;
    final isCurrentlyPlaying =
        activePath != null && _pathsEqual(activePath, track.path);
    final isSupported = EmbeddedMetadataWriter.isSupportedPath(track.path);

    int? syncedMtimeMs;
    int? syncedFileSize;

    // 1. Write to disk FIRST (when supported and not playing) so a failed
    // write on a read-only/locked file never desyncs SQLite or deletes old
    // cached cover art.
    if (isSupported && !isCurrentlyPlaying) {
      markPathUpdating(track.path);
      try {
        await EmbeddedMetadataWriter.writeAsync(
          File(track.path),
          effectivePatch,
        );
        try {
          final stat = await File(track.path).stat();
          syncedMtimeMs = stat.modified.millisecondsSinceEpoch;
          syncedFileSize = stat.size;
        } catch (_) {}
      } catch (e) {
        if (newlyCopiedCoverPath != null) {
          try {
            final f = File(newlyCopiedCoverPath);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
        return (
          success: false,
          deferred: false,
          error: 'Could not write file tags: $e',
        );
      } finally {
        unmarkPathUpdating(track.path);
      }
    }

    // 2. Evict and clean up old cover cache only after disk write succeeds
    // (or when deferred / library-only).
    if (patch.updateCover) {
      MetadataScanner.evictArtworkCache(
        trackPath: track.path,
        artworkPath: track.artworkPath,
      );
      evictAmbientColorCache(track.albumKey);
      if (patch.removeCover) {
        final oldArtPath = track.artworkPath;
        if (oldArtPath != null && oldArtPath.isNotEmpty) {
          final usedByOtherTrack = state.tracks.any(
            (t) =>
                !_pathsEqual(t.path, track.path) &&
                t.artworkPath == oldArtPath,
          );
          if (!usedByOtherTrack) {
            try {
              final f = File(oldArtPath);
              if (await f.exists()) await f.delete();
            } catch (_) {}
          }
        }
      }
    }

    final updatedTrack = track.copyWith(
      title: patch.title ?? track.title,
      artists: (patch.artists != null && patch.artists!.isNotEmpty)
          ? patch.artists!
          : track.artists,
      album: patch.album ?? track.album,
      albumArtists:
          (patch.albumArtists != null && patch.albumArtists!.isNotEmpty)
              ? patch.albumArtists!
              : ((patch.artists != null && patch.artists!.isNotEmpty)
                  ? patch.artists!
                  : track.albumArtists),
      genre: patch.genres != null ? patch.genres!.join('; ') : track.genre,
      year: patch.year ?? track.year,
      trackNumber: patch.updateTrackNumber
          ? () => patch.trackNumber
          : () => track.trackNumber,
      discNumber: patch.updateDiscNumber
          ? (patch.discNumber ?? 0)
          : track.discNumber,
      hasEmbeddedArt: nextHasArt,
      artworkPath: () => nextArtworkPath,
      fileMtimeMs: syncedMtimeMs != null
          ? () => syncedMtimeMs
          : () => track.fileMtimeMs,
      fileSize: syncedFileSize != null
          ? () => syncedFileSize
          : () => track.fileSize,
      isMetadataUserEdited: true,
    );

    // 3. Persist in SQLite & refresh all reactive UI providers.
    if (patch.updateCover) {
      evictAmbientColorCache(updatedTrack.albumKey);
    }
    await _db.upsertTracks([updatedTrack]);
    applyUpdatedTrack(updatedTrack);

    if (!isSupported) {
      return (
        success: true,
        deferred: false,
        error:
            'Updated in library (direct tag writing is not supported for ${p.extension(track.path)} files).',
      );
    }

    if (isCurrentlyPlaying) {
      await PendingTagWriteService.enqueue(_db, track.path, effectivePatch);
      return (success: true, deferred: true, error: null);
    }

    return (success: true, deferred: false, error: null);
  }

  void applyUpdatedTrack(Track updated) {
    final next = state.tracks
        .map((t) => t.path == updated.path ? updated : t)
        .toList();
    state = state.copyWith(tracks: next);
  }

  /// Persists [imageBytes] as the custom cover for [artistName] in app support
  /// storage + SQLite `artist_metadata` and refreshes artist views live.
  Future<String> applyCustomArtistCover(
    String artistName,
    Uint8List imageBytes,
  ) async {
    final savedPath = await ArtistCoverService.applyCustomArtistCover(
      _db,
      artistName,
      imageBytes,
    );
    final key = ArtistCoverService.normalizeKey(artistName);
    final nextCovers = Map<String, String>.of(state.artistCovers)
      ..[key] = savedPath;
    state = state.copyWith(artistCovers: nextCovers);
    return savedPath;
  }

  /// Deletes any custom cover for [artistName] and reverts to automatic album /
  /// monogram resolution immediately.
  Future<void> removeCustomArtistCover(String artistName) async {
    await ArtistCoverService.removeCustomArtistCover(_db, artistName);
    final key = ArtistCoverService.normalizeKey(artistName);
    final nextCovers = Map<String, String>.of(state.artistCovers)..remove(key);
    state = state.copyWith(artistCovers: nextCovers);
  }

  /// Applies unified album-level metadata (`Album Name`, `Album Artist(s)`,
  /// `Year Released`, and target cover) across every track in [album] while
  /// preserving each track's individual `Title`, `Track #`, `Disc #`,
  /// `Artist(s)`, `Genre(s)`, and `Lyrics`.
  ///
  /// Currently playing/loaded tracks are updated immediately in SQLite/UI and
  /// routed through [PendingTagWriteService]; all other supported tracks are
  /// written directly to disk.
  Future<
    ({
      bool success,
      int updatedCount,
      int deferredCount,
      int failedCount,
      String? newAlbumKey,
      String? error,
    })
  >
  saveAlbumMetadata({
    required AlbumGroup album,
    required String albumName,
    required List<String> albumArtists,
    required String year,
    required bool removeCover,
    String? coverFilePath,
    Uint8List? coverBytes,
    String? coverMime,
  }) async {
    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return (
        success: false,
        updatedCount: 0,
        deferredCount: 0,
        failedCount: 0,
        newAlbumKey: null,
        error: 'All Files Access permission is required to edit metadata.',
      );
    }

    final cleanAlbum =
        albumName.trim().isNotEmpty ? albumName.trim() : album.albumName;
    final cleanAlbumArtists = albumArtists
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList(growable: false);
    final resolvedAlbumArtists = cleanAlbumArtists.isNotEmpty
        ? cleanAlbumArtists
        : const ['Unknown Artist'];
    final cleanYear = year.trim();

    // Persist unified target cover into the artwork cache once so all tracks
    // share the same cached file path.
    String? unifiedCoverPath;
    bool nextHasArt = false;
    final bool hasNewCoverSource = !removeCover &&
        ((coverFilePath != null && File(coverFilePath).existsSync()) ||
            (coverBytes != null && coverBytes.isNotEmpty));

    if (hasNewCoverSource) {
      try {
        final cacheDir = await _db.getArtworkCacheDirectory();
        await Directory(cacheDir).create(recursive: true);
        final ext = coverFilePath != null
            ? p.extension(coverFilePath).toLowerCase()
            : (coverMime == 'image/png'
                ? '.png'
                : (coverMime == 'image/webp' ? '.webp' : '.jpg'));
        final safeExt = (ext == '.png' || ext == '.webp') ? ext : '.jpg';
        final dest = File(
          p.join(
            cacheDir,
            'album_${DateTime.now().millisecondsSinceEpoch}_${cleanAlbum.hashCode.abs()}$safeExt',
          ),
        );
        if (coverFilePath != null && File(coverFilePath).existsSync()) {
          await File(coverFilePath).copy(dest.path);
        } else if (coverBytes != null) {
          await dest.writeAsBytes(coverBytes, flush: true);
        }
        unifiedCoverPath = dest.path;
        nextHasArt = true;
      } catch (_) {
        unifiedCoverPath = coverFilePath;
        nextHasArt = unifiedCoverPath != null;
      }
    }

    final shouldUpdateCover = removeCover || hasNewCoverSource;
    final activePath = ref.read(playbackStateProvider).currentTrackPath;

    final patch = MetadataPatch(
      album: cleanAlbum,
      albumArtists: resolvedAlbumArtists,
      year: cleanYear,
      updateCover: shouldUpdateCover,
      removeCover: removeCover,
      coverFilePath: unifiedCoverPath,
      coverMime: coverMime,
    );

    var deferredCount = 0;
    var failedCount = 0;
    final committedTracks = <Track>[];
    final committedByPath = <String, Track>{};
    final oldArtworkPaths = <String>{};

    // 1. Write supported non-playing tracks to disk FIRST (via Isolate.run)
    // and defer currently playing tracks, so failed writes never desync SQLite.
    for (final t in album.tracks) {
      final candidate = t.copyWith(
        album: cleanAlbum,
        albumArtists: resolvedAlbumArtists,
        year: cleanYear,
        hasEmbeddedArt: shouldUpdateCover ? nextHasArt : t.hasEmbeddedArt,
        artworkPath: shouldUpdateCover
            ? () => unifiedCoverPath
            : () => t.artworkPath,
        isMetadataUserEdited: true,
      );

      if (!EmbeddedMetadataWriter.isSupportedPath(t.path)) {
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(candidate);
        committedByPath[t.path] = candidate;
        continue;
      }

      final isPlaying =
          activePath != null && _pathsEqual(activePath, t.path);
      if (isPlaying) {
        await PendingTagWriteService.enqueue(_db, t.path, patch);
        deferredCount++;
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(candidate);
        committedByPath[t.path] = candidate;
        continue;
      }

      markPathUpdating(t.path);
      try {
        await EmbeddedMetadataWriter.writeAsync(File(t.path), patch);
        var synced = candidate;
        try {
          final stat = await File(t.path).stat();
          synced = candidate.copyWith(
            fileMtimeMs: () => stat.modified.millisecondsSinceEpoch,
            fileSize: () => stat.size,
          );
        } catch (_) {}
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(synced);
        committedByPath[t.path] = synced;
      } catch (_) {
        failedCount++;
      } finally {
        unmarkPathUpdating(t.path);
      }
    }

    // 2. Persist only succeeded/deferred tracks in SQLite & refresh UI state.
    if (committedTracks.isNotEmpty) {
      evictAmbientColorCache(album.albumKey);
      for (final t in committedTracks) {
        MetadataScanner.evictArtworkCache(
          trackPath: t.path,
          artworkPath: t.artworkPath,
        );
      }
      final newAlbumKey = committedTracks.first.albumKey;
      evictAmbientColorCache(newAlbumKey);

      await _db.upsertTracks(committedTracks);
      final nextStateTracks = state.tracks
          .map((t) => committedByPath[t.path] ?? t)
          .toList(growable: false);
      state = state.copyWith(tracks: nextStateTracks);

      // 3. Delete old cached cover files no longer referenced by ANY remaining track.
      if (shouldUpdateCover) {
        for (final oldPath in oldArtworkPaths) {
          if (oldPath == unifiedCoverPath) continue;
          final stillUsed = nextStateTracks.any((t) => t.artworkPath == oldPath);
          if (!stillUsed) {
            try {
              final f = File(oldPath);
              if (await f.exists()) await f.delete();
            } catch (_) {}
          }
        }
      }
    } else if (unifiedCoverPath != null && hasNewCoverSource) {
      try {
        final f = File(unifiedCoverPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }

    final newAlbumKey = committedTracks.isNotEmpty
        ? committedTracks.first.albumKey
        : album.albumKey;

    return (
      success: failedCount == 0,
      updatedCount: committedTracks.length,
      deferredCount: deferredCount,
      failedCount: failedCount,
      newAlbumKey: newAlbumKey,
      error: failedCount > 0
          ? 'Could not write tags for $failedCount track(s).'
          : null,
    );
  }

  Future<void> toggleFavorite(String trackPath) async {
    await _db.toggleFavorite(trackPath);
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  Future<void> createPlaylist(
    String name, {
    List<String> initialTrackPaths = const [],
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'pl_${DateTime.now().microsecondsSinceEpoch}';
    final seen = <String>{};
    final deduped = <String>[];
    for (final path in initialTrackPaths) {
      if (seen.add(path)) deduped.add(path);
    }
    await _db.upsertPlaylist(
      Playlist(
        id: id,
        name: trimmed,
        trackPaths: deduped,
        addedTrackPaths: List<String>.of(deduped),
      ),
    );
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  /// Appends non-duplicate [trackPaths] to custom playlist [playlistId],
  /// preserving existing `trackPaths` (custom order) and `addedTrackPaths`
  /// (insertion order). Ignores smart playlists and returns exact counts.
  Future<({int addedCount, int duplicateCount})> addTracksToPlaylist(
    String playlistId,
    List<String> trackPaths,
  ) async {
    if (trackPaths.isEmpty || SmartPlaylistIds.isSmart(playlistId)) {
      return (addedCount: 0, duplicateCount: 0);
    }
    final existing = await _db.getPlaylist(playlistId);
    if (existing == null) {
      return (addedCount: 0, duplicateCount: 0);
    }

    final existingSet = existing.trackPaths.toSet();
    final nextPaths = List<String>.of(existing.trackPaths);
    final nextAdded = List<String>.of(existing.addedTrackPaths);
    var addedCount = 0;
    var duplicateCount = 0;

    for (final path in trackPaths) {
      if (existingSet.contains(path)) {
        duplicateCount++;
      } else {
        existingSet.add(path);
        nextPaths.add(path);
        if (!nextAdded.contains(path)) {
          nextAdded.add(path);
        }
        addedCount++;
      }
    }

    if (addedCount > 0) {
      await _db.upsertPlaylist(
        existing.copyWith(
          trackPaths: nextPaths,
          addedTrackPaths: nextAdded,
        ),
      );
      final playlists = await _db.getAllPlaylists();
      state = state.copyWith(playlists: playlists);
    }
    return (addedCount: addedCount, duplicateCount: duplicateCount);
  }

  Future<void> deletePlaylist(String id) async {
    await _db.deletePlaylist(id);
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  /// Persists a new manual track order for [playlistId] (supports both
  /// `SmartPlaylistIds.favorites` and custom playlists).
  Future<void> reorderPlaylistTracks(
    String playlistId,
    List<String> newOrder,
  ) async {
    if (SmartPlaylistIds.isSmart(playlistId) &&
        playlistId != SmartPlaylistIds.favorites) {
      return;
    }
    final existing = await _db.getPlaylist(playlistId) ??
        (playlistId == SmartPlaylistIds.favorites
            ? const Playlist(id: SmartPlaylistIds.favorites, name: 'Favorites')
            : null);
    if (existing == null) return;

    final deduped = <String>[];
    final seen = <String>{};
    for (final path in newOrder) {
      if (seen.add(path)) deduped.add(path);
    }
    final nextAdded = List<String>.of(existing.addedTrackPaths)
      ..removeWhere((path) => !seen.contains(path));
    for (final path in deduped) {
      if (!nextAdded.contains(path)) nextAdded.add(path);
    }

    await _db.upsertPlaylist(
      existing.copyWith(
        trackPaths: deduped,
        addedTrackPaths: nextAdded,
      ),
    );
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  /// Removes one or more [trackPaths] from [playlistId] (supports both
  /// `SmartPlaylistIds.favorites` and custom playlists).
  Future<void> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackPaths,
  ) async {
    if (trackPaths.isEmpty) return;
    if (SmartPlaylistIds.isSmart(playlistId) &&
        playlistId != SmartPlaylistIds.favorites) {
      return;
    }
    final existing = await _db.getPlaylist(playlistId);
    if (existing == null) return;

    final toRemove = trackPaths.toSet();
    final nextPaths =
        existing.trackPaths.where((p) => !toRemove.contains(p)).toList();
    final nextAdded =
        existing.addedTrackPaths.where((p) => !toRemove.contains(p)).toList();
    if (nextPaths.length == existing.trackPaths.length &&
        nextAdded.length == existing.addedTrackPaths.length) {
      return;
    }

    await _db.upsertPlaylist(
      existing.copyWith(
        trackPaths: nextPaths,
        addedTrackPaths: nextAdded,
      ),
    );
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  /// Saves edits to a custom playlist (name, optional custom cover, and track
  /// membership) or updates `Favorites` track membership, preserving exact
  /// order of retained tracks and appending newly added tracks at the end.
  Future<void> savePlaylistEdits({
    required String playlistId,
    String? name,
    String? Function()? coverPath,
    required List<String> orderedTrackPaths,
  }) async {
    if (SmartPlaylistIds.isSmart(playlistId) &&
        playlistId != SmartPlaylistIds.favorites) {
      return;
    }
    final existing = await _db.getPlaylist(playlistId) ??
        (playlistId == SmartPlaylistIds.favorites
            ? const Playlist(id: SmartPlaylistIds.favorites, name: 'Favorites')
            : null);
    if (existing == null) return;

    final deduped = <String>[];
    final seen = <String>{};
    for (final path in orderedTrackPaths) {
      if (seen.add(path)) deduped.add(path);
    }
    final nextAdded = List<String>.of(existing.addedTrackPaths)
      ..removeWhere((p) => !seen.contains(p));
    for (final path in deduped) {
      if (!nextAdded.contains(path)) nextAdded.add(path);
    }

    final trimmedName = name?.trim();
    final updated = existing.copyWith(
      name: (playlistId == SmartPlaylistIds.favorites ||
              trimmedName == null ||
              trimmedName.isEmpty)
          ? existing.name
          : trimmedName,
      coverPath: coverPath ?? () => existing.coverPath,
      trackPaths: deduped,
      addedTrackPaths: nextAdded,
    );
    await _db.upsertPlaylist(updated);
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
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

/// Multi-select state for tracks across Mobile & Desktop.
class TrackSelectionState {
  final Set<String> selectedPaths;
  final String? anchorPath;

  const TrackSelectionState({
    this.selectedPaths = const {},
    this.anchorPath,
  });

  bool get isActive => selectedPaths.isNotEmpty;
  int get count => selectedPaths.length;
  bool isSelected(String path) => selectedPaths.contains(path);

  /// Returns selected paths ordered by [visibleOrder] (falling back to
  /// insertion order for any path not in [visibleOrder]).
  List<String> orderedPaths(List<String> visibleOrder) {
    final ordered = <String>[];
    for (final p in visibleOrder) {
      if (selectedPaths.contains(p)) ordered.add(p);
    }
    for (final p in selectedPaths) {
      if (!ordered.contains(p)) ordered.add(p);
    }
    return ordered;
  }
}

class TrackSelectionNotifier extends Notifier<TrackSelectionState> {
  @override
  TrackSelectionState build() => const TrackSelectionState();

  void toggle(String path) {
    final next = Set<String>.of(state.selectedPaths);
    String? nextAnchor = state.anchorPath;
    if (next.contains(path)) {
      next.remove(path);
      if (next.isEmpty) {
        state = const TrackSelectionState();
        return;
      }
      if (nextAnchor == path) {
        nextAnchor = next.last;
      }
    } else {
      next.add(path);
      nextAnchor = path;
    }
    state = TrackSelectionState(selectedPaths: next, anchorPath: nextAnchor);
  }

  void selectRange(String targetPath, List<String> visibleOrder) {
    final targetIdx = visibleOrder.indexOf(targetPath);
    if (targetIdx < 0) {
      toggle(targetPath);
      return;
    }
    final anchor = state.anchorPath ??
        (state.selectedPaths.isNotEmpty ? state.selectedPaths.last : null);
    final anchorIdx = anchor != null ? visibleOrder.indexOf(anchor) : -1;
    if (anchorIdx < 0) {
      final next = Set<String>.of(state.selectedPaths)..add(targetPath);
      state = TrackSelectionState(selectedPaths: next, anchorPath: targetPath);
      return;
    }

    final start = anchorIdx < targetIdx ? anchorIdx : targetIdx;
    final end = anchorIdx < targetIdx ? targetIdx : anchorIdx;
    final next = Set<String>.of(state.selectedPaths);
    for (var i = start; i <= end; i++) {
      next.add(visibleOrder[i]);
    }
    state = TrackSelectionState(selectedPaths: next, anchorPath: anchor);
  }

  void selectAll(List<String> visibleOrder) {
    if (visibleOrder.isEmpty) return;
    state = TrackSelectionState(
      selectedPaths: visibleOrder.toSet(),
      anchorPath: state.anchorPath ?? visibleOrder.first,
    );
  }

  void clear() {
    if (!state.isActive) return;
    state = const TrackSelectionState();
  }
}

final trackSelectionProvider =
    NotifierProvider<TrackSelectionNotifier, TrackSelectionState>(
      TrackSelectionNotifier.new,
    );
