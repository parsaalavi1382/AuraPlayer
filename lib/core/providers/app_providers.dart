import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../models/library_groups.dart';
import '../../models/lyric_line.dart';
import '../../models/player_state_model.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../audio/aura_audio_handler.dart';
import '../audio/playback_controller.dart';
import '../database/app_database.dart';
import '../lrc_parser.dart';
import '../metadata/metadata_scanner.dart';
import '../permissions/folder_picker_service.dart';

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
  @override
  LibraryState build() {
    Future.microtask(_loadInitialData);
    return const LibraryState();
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
      unawaited(_silentBackgroundDeltaCheck(settings.musicFolders));
    }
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
    }
    return scanFolders([normalized]);
  }

  /// Scans [folders] and refreshes the in-memory track list.
  Future<ScanSummary?> scanFolders(List<String> folders) async {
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
      return summary;
    } catch (_) {
      state = state.copyWith(isScanning: false);
      return null;
    }
  }

  Future<void> rescanAllFolders() async {
    if (state.settings.musicFolders.isEmpty) return;
    await scanFolders(state.settings.musicFolders);
  }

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
  }

  Future<void> removeTrackFromLibrary(String trackPath) async {
    await _db.deleteTrack(trackPath);
    state = state.copyWith(
      tracks: state.tracks.where((t) => t.path != trackPath).toList(),
    );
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

  Future<void> toggleArtistSeparator(String separator) async {
    final disabled = List<String>.of(state.settings.disabledSeparators);
    if (disabled.contains(separator)) {
      disabled.remove(separator);
    } else {
      disabled.add(separator);
    }
    final updated = state.settings.copyWith(disabledSeparators: disabled);
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
  }

  Future<void> addArtistSeparator(String separator) async {
    final trimmed = separator.trim();
    if (trimmed.isEmpty ||
        state.settings.artistSeparators.contains(trimmed)) {
      return;
    }
    final updated = state.settings.copyWith(
      artistSeparators: [...state.settings.artistSeparators, trimmed],
    );
    state = state.copyWith(settings: updated);
    await _db.saveSettings(updated);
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
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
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

/// Derived album groupings (`album::primaryArtist`).
final albumGroupsProvider = Provider<List<AlbumGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  return buildAlbumGroups(tracks);
});

/// Derived artist groupings across all collaborating artists.
final artistGroupsProvider = Provider<List<ArtistGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  return buildArtistGroups(tracks);
});

/// Derived genre groupings.
final genreGroupsProvider = Provider<List<GenreGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  return buildGenreGroups(tracks);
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
