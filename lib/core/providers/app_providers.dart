import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../models/library_groups.dart';
import '../../models/lyric_line.dart';
import '../../models/player_state_model.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../artist_splitter.dart';
import '../audio/aura_audio_handler.dart';
import '../audio/playback_controller.dart';
import '../database/app_database.dart';
import '../lyrics/lrc_parser.dart';
import '../metadata/metadata_scanner.dart';
import '../permissions/folder_picker_service.dart';

export '../audio/playback_controller.dart';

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
  Timer? _watchDebounceTimer;
  Timer? _resumeDebounceTimer;
  DateTime? _lastResumeSyncAt;
  bool _pendingResync = false;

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
    if (!FileSystemEntity.isWatchSupported) return;

    for (final rawFolder in folders) {
      final dir = Directory(p.normalize(rawFolder));
      if (!dir.existsSync()) continue;
      try {
        final sub = dir.watch(recursive: true).listen(
          _handleWatchEvent,
          onError: (Object _) {},
        );
        _watchSubscriptions.add(sub);
      } catch (_) {}
    }
  }

  void _handleWatchEvent(FileSystemEvent event) {
    if (event is FileSystemDeleteEvent || event is FileSystemMoveEvent) {
      final matches = state.tracks
          .where((t) => _pathsEqual(t.path, event.path))
          .toList();
      if (matches.isNotEmpty) {
        for (final m in matches) {
          unawaited(_db.deleteTrack(m.path));
        }
        state = state.copyWith(
          tracks: state.tracks
              .where((t) => !_pathsEqual(t.path, event.path))
              .toList(),
        );
        unawaited(
          ref.read(playbackControllerProvider).handleDeletedTracks(
                matches.map((m) => m.path).toList(),
              ),
        );
      }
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

    state = state.copyWith(
      tracks: tracks,
      playlists: playlists,
      settings: settings,
      isInitialized: true,
    );

    // Load cached tracks, albums, artists, genres, and artwork immediately from
    // SQLite with zero blocking re-scan on startup. Run a silent, non-blocking
    // background delta-check for added/modified/removed files.
    if (settings.musicFolders.isNotEmpty) {
      _setupDirectoryWatchers(settings.musicFolders);
      unawaited(_silentBackgroundDeltaCheck(settings.musicFolders));
    }
  }

  /// Called when the app returns to foreground (`AppLifecycleState.resumed`).
  /// Re-attaches directory watchers and runs a debounced delta-sync on Mobile
  /// with a 3-second cooldown and runtime storage permission verification.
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

  /// Lightweight background delta-check on startup: checks mtime/size/path
  /// diffs without showing the scanning UI or re-reading unchanged tracks.
  Future<void> _silentBackgroundDeltaCheck(List<String> folders) async {
    if (state.isScanning || folders.isEmpty) return;
    try {
      final artworkCacheDir = await _db.getArtworkCacheDirectory();
      final summary = await MetadataScanner.scanFolders(
        database: _db,
        folders: folders,
        activeSeparators: state.settings.activeSeparators,
        artworkCacheDir: artworkCacheDir,
      );
      if (summary.added > 0 ||
          summary.updated > 0 ||
          summary.missingPaths.isNotEmpty) {
        final refreshedTracks = await _db.getAllTracks();
        state = state.copyWith(
          tracks: refreshedTracks,
          lastScanSummary: () => summary,
        );
        if (summary.missingPaths.isNotEmpty) {
          unawaited(
            ref
                .read(playbackControllerProvider)
                .handleDeletedTracks(summary.missingPaths),
          );
        }
      }
    } catch (_) {}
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

      final refreshedTracks = await _db.getAllTracks();
      state = state.copyWith(
        tracks: refreshedTracks,
        isScanning: false,
        lastScanSummary: () => summary,
      );
      if (summary.missingPaths.isNotEmpty) {
        unawaited(
          ref
              .read(playbackControllerProvider)
              .handleDeletedTracks(summary.missingPaths),
        );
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
    state = state.copyWith(
      tracks: state.tracks.where((t) => t.path != trackPath).toList(),
    );
  }

  /// Permanently deletes [trackPaths] from disk, removes them from SQLite and
  /// the library UI, and notifies [PlaybackController.handleDeletedTracks].
  Future<int> deleteTrackFilesFromDevice(List<String> trackPaths) async {
    if (trackPaths.isEmpty) return 0;
    var deletedCount = 0;
    final deletedPaths = <String>[];

    for (final path in trackPaths) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
        deletedCount++;
        deletedPaths.add(path);
      } catch (_) {
        // Still remove from DB/library if file is already gone.
        if (!File(path).existsSync()) {
          deletedCount++;
          deletedPaths.add(path);
        }
      }
      await _db.deleteTrack(path);
    }

    if (deletedPaths.isNotEmpty) {
      final normDeleted = deletedPaths
          .map((x) => Platform.isWindows ? p.normalize(x).toLowerCase() : p.normalize(x))
          .toSet();
      state = state.copyWith(
        tracks: state.tracks.where((t) {
          final nt = Platform.isWindows
              ? p.normalize(t.path).toLowerCase()
              : p.normalize(t.path);
          return !normDeleted.contains(nt);
        }).toList(),
      );
      await ref.read(playbackControllerProvider).handleDeletedTracks(deletedPaths);
    }
    return deletedCount;
  }

  void applyUpdatedTrack(Track updated) {
    final next = state.tracks
        .map((t) => t.path == updated.path ? updated : t)
        .toList();
    state = state.copyWith(tracks: next);
  }

  Future<void> toggleFavorite(String trackPath) async {
    await _db.toggleFavorite(trackPath);
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  Future<void> createPlaylist(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'pl_${DateTime.now().microsecondsSinceEpoch}';
    await _db.upsertPlaylist(Playlist(id: id, name: trimmed));
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  Future<void> deletePlaylist(String id) async {
    await _db.deletePlaylist(id);
    final playlists = await _db.getAllPlaylists();
    state = state.copyWith(playlists: playlists);
  }

  Future<void> setTheme(String themeKey) async {
    final updated = state.settings.copyWith(theme: themeKey);
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
  }

  /// Saves staged artist separator changes, re-splits artists, and triggers
  /// a full metadata rescan when folders are configured.
  Future<ScanSummary?> applyArtistSeparators({
    required List<String> separators,
    required List<String> disabled,
  }) async {
    final cleanList = separators.where((s) => s.trim().isNotEmpty).toList();
    if (cleanList.isEmpty) return null;
    final cleanDisabled = disabled.where(cleanList.contains).toList();
    final updated = state.settings.copyWith(
      artistSeparators: cleanList,
      disabledSeparators: cleanDisabled,
    );
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
    await _reparseArtistsAfterSeparatorChange(rescanFromDisk: false);
    if (state.settings.musicFolders.isNotEmpty) {
      return fullRescanAllFolders();
    }
    return null;
  }

  Future<void> toggleArtistSeparator(String separator) async {
    final disabled = List<String>.of(state.settings.disabledSeparators);
    final wasDisabled = disabled.contains(separator);
    if (wasDisabled) {
      disabled.remove(separator);
    } else {
      disabled.add(separator);
    }
    final updated = state.settings.copyWith(disabledSeparators: disabled);
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
    await _reparseArtistsAfterSeparatorChange(
      rescanFromDisk: !wasDisabled,
    );
  }

  Future<void> addArtistSeparator(String separator) async {
    if (separator.trim().isEmpty ||
        state.settings.artistSeparators.contains(separator)) {
      return;
    }
    final updated = state.settings.copyWith(
      artistSeparators: [...state.settings.artistSeparators, separator],
    );
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
    await _reparseArtistsAfterSeparatorChange(rescanFromDisk: false);
  }

  Future<void> removeArtistSeparator(String separator) async {
    if (state.settings.artistSeparators.length <= 1) return;
    final nextList = state.settings.artistSeparators
        .where((s) => s != separator)
        .toList();
    if (nextList.isEmpty) return;
    final nextDisabled = state.settings.disabledSeparators
        .where((s) => s != separator)
        .toList();
    final updated = state.settings.copyWith(
      artistSeparators: nextList,
      disabledSeparators: nextDisabled,
    );
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
    await _reparseArtistsAfterSeparatorChange(rescanFromDisk: true);
  }

  Future<void> _reparseArtistsAfterSeparatorChange({
    required bool rescanFromDisk,
  }) async {
    final active = state.settings.activeSeparators;
    final changed = <Track>[];
    final nextTracks = <Track>[];
    for (final track in state.tracks) {
      final resplit = splitArtists(track.artists, active);
      if (resplit.join('\u0000') != track.artists.join('\u0000')) {
        final updatedTrack = track.copyWith(artists: resplit);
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

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void toggleSort(TrackSortField field) {
    if (field == TrackSortField.title) {
      // Exact 1:1 port of python/ui/models/tracks_table_model.py `cycle_sort(COL_TITLE)`:
      // Title Asc -> Title Desc -> Artist Asc -> Artist Desc -> Title Asc
      if (state.sortField == TrackSortField.title) {
        if (state.sortAscending) {
          state = state.copyWith(sortAscending: false);
        } else {
          state = state.copyWith(
            sortField: TrackSortField.artist,
            sortAscending: true,
          );
        }
      } else if (state.sortField == TrackSortField.artist) {
        if (state.sortAscending) {
          state = state.copyWith(sortAscending: false);
        } else {
          state = state.copyWith(
            sortField: TrackSortField.title,
            sortAscending: true,
          );
        }
      } else {
        state = state.copyWith(
          sortField: TrackSortField.title,
          sortAscending: true,
        );
      }
      return;
    }

    if (state.sortField == field) {
      state = state.copyWith(sortAscending: !state.sortAscending);
    } else {
      state = state.copyWith(sortField: field, sortAscending: true);
    }
  }

  void setSort(TrackSortField field, bool ascending) {
    state = state.copyWith(sortField: field, sortAscending: ascending);
  }

  Future<void> setAlbumViewMode(AlbumViewMode mode) async {
    if (state.settings.albumViewMode == mode) return;
    final next = state.settings.copyWith(albumViewMode: mode);
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> toggleAlbumViewMode() {
    final nextMode = state.settings.albumViewMode == AlbumViewMode.grid
        ? AlbumViewMode.list
        : AlbumViewMode.grid;
    return setAlbumViewMode(nextMode);
  }

  Future<void> setAlbumSort(AlbumSortField field, bool ascending) async {
    if (state.settings.albumSortField == field &&
        state.settings.albumSortAscending == ascending) {
      return;
    }
    final next = state.settings.copyWith(
      albumSortField: field,
      albumSortAscending: ascending,
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  /// Desktop Albums List table column sort:
  /// - Title/Artist column cycles 4-way (`Title ↑` -> `Title ↓` -> `Artist ↑` -> `Artist ↓`)
  /// - Release Date / Duration toggle ascending/descending.
  Future<void> toggleAlbumColumnSort(AlbumSortField field) {
    final curField = state.settings.albumSortField;
    final curAsc = state.settings.albumSortAscending;
    if (field == AlbumSortField.title) {
      if (curField == AlbumSortField.title) {
        if (curAsc) {
          return setAlbumSort(AlbumSortField.title, false);
        }
        return setAlbumSort(AlbumSortField.artist, true);
      } else if (curField == AlbumSortField.artist) {
        if (curAsc) {
          return setAlbumSort(AlbumSortField.artist, false);
        }
        return setAlbumSort(AlbumSortField.title, true);
      }
      return setAlbumSort(AlbumSortField.title, true);
    }
    if (curField == field) {
      return setAlbumSort(field, !curAsc);
    }
    return setAlbumSort(field, true);
  }

  Future<void> setAlbumColumnWidths(
    double releaseDateWidth,
    double durationWidth,
  ) async {
    final next = state.settings.copyWith(
      albumReleaseDateColWidth: releaseDateWidth.clamp(88.0, 240.0),
      albumDurationColWidth: durationWidth.clamp(64.0, 180.0),
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> setArtistViewMode(ArtistViewMode mode) async {
    if (state.settings.artistViewMode == mode) return;
    final next = state.settings.copyWith(artistViewMode: mode);
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> toggleArtistViewMode() {
    final nextMode = state.settings.artistViewMode == ArtistViewMode.grid
        ? ArtistViewMode.list
        : ArtistViewMode.grid;
    return setArtistViewMode(nextMode);
  }

  Future<void> setArtistSort(ArtistSortField field, bool ascending) async {
    if (state.settings.artistSortField == field &&
        state.settings.artistSortAscending == ascending) {
      return;
    }
    final next = state.settings.copyWith(
      artistSortField: field,
      artistSortAscending: ascending,
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> toggleArtistColumnSort(ArtistSortField field) {
    final curField = state.settings.artistSortField;
    final curAsc = state.settings.artistSortAscending;
    if (curField == field) {
      return setArtistSort(field, !curAsc);
    }
    return setArtistSort(field, true);
  }

  Future<void> setArtistColumnWidths(
    double trackCountWidth,
    double durationWidth,
  ) async {
    final next = state.settings.copyWith(
      artistTrackCountColWidth: trackCountWidth.clamp(88.0, 240.0),
      artistDurationColWidth: durationWidth.clamp(64.0, 180.0),
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> setGenreViewMode(GenreViewMode mode) async {
    if (state.settings.genreViewMode == mode) return;
    final next = state.settings.copyWith(genreViewMode: mode);
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> toggleGenreViewMode() {
    final nextMode = state.settings.genreViewMode == GenreViewMode.grid
        ? GenreViewMode.list
        : GenreViewMode.grid;
    return setGenreViewMode(nextMode);
  }

  Future<void> setGenreSort(GenreSortField field, bool ascending) async {
    if (state.settings.genreSortField == field &&
        state.settings.genreSortAscending == ascending) {
      return;
    }
    final next = state.settings.copyWith(
      genreSortField: field,
      genreSortAscending: ascending,
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }

  Future<void> toggleGenreColumnSort(GenreSortField field) {
    final curField = state.settings.genreSortField;
    final curAsc = state.settings.genreSortAscending;
    if (curField == field) {
      return setGenreSort(field, !curAsc);
    }
    return setGenreSort(field, true);
  }

  Future<void> setGenreColumnWidths(
    double trackCountWidth,
    double durationWidth,
  ) async {
    final next = state.settings.copyWith(
      genreTrackCountColWidth: trackCountWidth.clamp(88.0, 240.0),
      genreDurationColWidth: durationWidth.clamp(64.0, 180.0),
    );
    state = state.copyWith(settings: next);
    await _db.saveSettings(next);
  }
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

/// Filtered and sorted track list matching search query and column sort state.
final filteredTracksProvider = Provider<List<Track>>((ref) {
  final lib = ref.watch(libraryProvider);
  final query = lib.searchQuery.trim().toLowerCase();

  var list = query.isEmpty
      ? List<Track>.of(lib.tracks)
      : lib.tracks.where((t) {
          return t.title.toLowerCase().contains(query) ||
              t.album.toLowerCase().contains(query) ||
              t.genre.toLowerCase().contains(query) ||
              t.artists.any((a) => a.toLowerCase().contains(query));
        }).toList();

  int compareStrings(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  list.sort((a, b) {
    final cmp = switch (lib.sortField) {
      TrackSortField.title => compareStrings(a.title, b.title),
      TrackSortField.artist =>
        compareStrings(a.artistsDisplay, b.artistsDisplay),
      TrackSortField.album => compareStrings(a.album, b.album),
      TrackSortField.genre => compareStrings(a.genre, b.genre),
      TrackSortField.duration => a.duration.compareTo(b.duration),
    };
    return lib.sortAscending ? cmp : -cmp;
  });

  return list;
});

/// Derived album groupings (`album::primaryArtist`), sorted by persistent
/// Albums tab sort field & direction.
final albumGroupsProvider = Provider<List<AlbumGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.albumSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.albumSortAscending));
  final albums = buildAlbumGroups(tracks);

  int compareStrings(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  int parseYear(String raw) {
    final match = RegExp(r'\d{4}').firstMatch(raw);
    return match != null ? (int.tryParse(match.group(0)!) ?? -1) : -1;
  }

  albums.sort((a, b) {
    final cmp = switch (sortField) {
      AlbumSortField.title => compareStrings(a.albumName, b.albumName),
      AlbumSortField.artist => compareStrings(
          a.albumArtists.join(', '),
          b.albumArtists.join(', '),
        ),
      AlbumSortField.releaseDate => () {
          final ya = parseYear(a.year);
          final yb = parseYear(b.year);
          if (ya < 0 && yb < 0) return compareStrings(a.albumName, b.albumName);
          if (ya < 0) return 1;
          if (yb < 0) return -1;
          final c = ya.compareTo(yb);
          return c != 0 ? c : compareStrings(a.albumName, b.albumName);
        }(),
      AlbumSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareStrings(a.albumName, b.albumName);
    return sortAscending ? cmp : -cmp;
  });

  return albums;
});

/// Derived artist groupings across all collaborating artists, sorted by
/// persistent Artists tab sort field & direction.
final artistGroupsProvider = Provider<List<ArtistGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final activeSeparators =
      ref.watch(libraryProvider.select((s) => s.settings.activeSeparators));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.artistSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.artistSortAscending));
  final artists = buildArtistGroups(
    tracks,
    activeSeparators: activeSeparators,
  );

  int compareStrings(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  artists.sort((a, b) {
    final cmp = switch (sortField) {
      ArtistSortField.name => compareStrings(a.name, b.name),
      ArtistSortField.trackCount => a.trackCount.compareTo(b.trackCount),
      ArtistSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareStrings(a.name, b.name);
    return sortAscending ? cmp : -cmp;
  });

  return artists;
});

/// Derived genre groupings, sorted by persistent Genres tab sort field & direction.
final genreGroupsProvider = Provider<List<GenreGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.genreSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.genreSortAscending));
  final genres = buildGenreGroups(tracks);

  int compareStrings(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  genres.sort((a, b) {
    final cmp = switch (sortField) {
      GenreSortField.name => compareStrings(a.name, b.name),
      GenreSortField.trackCount => a.trackCount.compareTo(b.trackCount),
      GenreSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareStrings(a.name, b.name);
    return sortAscending ? cmp : -cmp;
  });

  return genres;
});

/// Singleton [PlaybackController] wired to [AppDatabase] and [LibraryNotifier].
final playbackControllerProvider = Provider<PlaybackController>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final audioHandler = ref.watch(auraAudioHandlerProvider);
  final enableNative = ref.watch(enableNativeAudioProvider);

  final controller = PlaybackController(
    database: db,
    trackLookup: (path) => ref.read(libraryProvider).trackByPath(path),
    onTrackStatsUpdated: (updated) {
      ref.read(libraryProvider.notifier).applyUpdatedTrack(updated);
    },
    onMissingTrack: (path) {
      ref.read(libraryProvider.notifier).removeTrackFromLibrary(path);
    },
    audioHandler: audioHandler,
    enableNativeAudio: enableNative,
  );

  unawaited(controller.initialize());
  ref.onDispose(controller.dispose);
  return controller;
});

/// Reactive [PlaybackSnapshot] stream exposed to UI widgets.
class PlaybackStateNotifier extends Notifier<PlaybackSnapshot> {
  @override
  PlaybackSnapshot build() {
    final controller = ref.watch(playbackControllerProvider);
    final sub = controller.stream.listen((next) {
      state = next;
    });
    ref.onDispose(sub.cancel);
    return controller.state;
  }
}

final playbackStateProvider =
    NotifierProvider<PlaybackStateNotifier, PlaybackSnapshot>(
  PlaybackStateNotifier.new,
);

/// Currently active [Track] resolved from `playbackStateProvider` + `libraryProvider`.
final currentTrackProvider = Provider<Track?>((ref) {
  final currentPath =
      ref.watch(playbackStateProvider.select((s) => s.currentTrackPath));
  if (currentPath == null) return null;
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  for (final t in tracks) {
    if (t.path == currentPath) return t;
  }
  return null;
});

/// Automatically loads `.lrc` / `.txt` / embedded lyrics for the active track.
final currentLyricsProvider = FutureProvider<ParsedLyrics>((ref) async {
  final path =
      ref.watch(playbackStateProvider.select((s) => s.currentTrackPath));
  if (path == null || path.isEmpty) {
    return const ParsedLyrics();
  }
  return loadLyricsForTrack(path);
});
