import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show DatabaseFactory, databaseFactoryFfi, sqfliteFfiInit;

import '../../models/player_state_model.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// Platform-safe SQLite storage layer for AuraPlayer.
///
/// Uses `sqflite_common_ffi` on Desktop (`Windows`, `macOS`, `Linux`) and
/// native `sqflite` on Mobile (`Android`, `iOS`).
/// Completely decoupled from Flutter UI widgets.
class AppDatabase {
  static const int _schemaVersion = 3;
  static const String _dbFileName = 'auraplayer.db';
  static const String _settingsKey = 'app_settings';
  static const String _playerStateKey = 'player_state';
  static const String _lyricsSourcePrefsKey = 'lyrics_source_prefs';

  static bool _ffiInitialized = false;

  Database? _db;
  String? _appSupportDirPath;

  /// Initializes platform-specific SQLite bindings once per process.
  static void ensurePlatformDatabaseInitialized() {
    if (_ffiInitialized) return;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    _ffiInitialized = true;
  }

  /// Opens the database (at [overridePath] when supplied for tests, or inside
  /// the platform's writable app support / databases directory).
  Future<void> open({
    String? overridePath,
    DatabaseFactory? customFactory,
  }) async {
    if (_db != null) return;
    if (customFactory != null) {
      databaseFactory = customFactory;
      _ffiInitialized = true;
    } else {
      ensurePlatformDatabaseInitialized();
    }

    String dbPath;
    if (overridePath != null) {
      dbPath = overridePath;
      _appSupportDirPath = Directory.systemTemp.path;
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final supportDir = await getApplicationSupportDirectory();
      await supportDir.create(recursive: true);
      _appSupportDirPath = supportDir.path;
      dbPath = p.join(supportDir.path, _dbFileName);
    } else {
      final databasesDir = await getDatabasesPath();
      final supportDir = await getApplicationSupportDirectory();
      await supportDir.create(recursive: true);
      _appSupportDirPath = supportDir.path;
      dbPath = p.join(databasesDir, _dbFileName);
    }

    _db = await openDatabase(
      dbPath,
      version: _schemaVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tracks (
            path TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artists_json TEXT NOT NULL,
            album TEXT NOT NULL,
            album_artists_json TEXT NOT NULL,
            year TEXT NOT NULL DEFAULT '',
            genre TEXT NOT NULL DEFAULT '',
            duration REAL NOT NULL DEFAULT 0.0,
            disc_number INTEGER NOT NULL DEFAULT 0,
            track_number INTEGER,
            has_embedded_art INTEGER NOT NULL DEFAULT 0,
            artwork_path TEXT,
            source_folder TEXT NOT NULL DEFAULT '',
            file_missing INTEGER NOT NULL DEFAULT 0,
            lyrics_source TEXT,
            last_played TEXT,
            play_count INTEGER NOT NULL DEFAULT 0,
            file_mtime_ms INTEGER,
            file_size INTEGER,
            is_metadata_user_edited INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_tracks_album ON tracks(album)',
        );
        await db.execute(
          'CREATE INDEX idx_tracks_source_folder ON tracks(source_folder)',
        );

        await db.execute('''
          CREATE TABLE playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            cover_path TEXT,
            track_paths_json TEXT NOT NULL,
            added_track_paths_json TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE kv_store (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE pending_tag_writes (
            track_path TEXT PRIMARY KEY,
            payload_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE artist_metadata (
            artist_key TEXT PRIMARY KEY,
            cover_path TEXT,
            updated_at INTEGER NOT NULL
          )
        ''');

        // Seed built-in Favorites playlist matching legacy `library_cache.json`.
        await db.insert(
          'playlists',
          const Playlist(
            id: SmartPlaylistIds.favorites,
            name: 'Favorites',
          ).toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          try {
            await db.execute(
              'ALTER TABLE tracks ADD COLUMN is_metadata_user_edited INTEGER NOT NULL DEFAULT 0',
            );
          } catch (_) {}
          await db.execute('''
            CREATE TABLE IF NOT EXISTS pending_tag_writes (
              track_path TEXT PRIMARY KEY,
              payload_json TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS artist_metadata (
              artist_key TEXT PRIMARY KEY,
              cover_path TEXT,
              updated_at INTEGER NOT NULL
            )
          ''');
        }
      },
    );
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('AppDatabase.open() must be awaited before use.');
    }
    return db;
  }

  /// Directory where extracted album artwork thumbnails are cached on disk.
  Future<String> getArtworkCacheDirectory() async {
    final baseDir =
        _appSupportDirPath ?? (await getApplicationSupportDirectory()).path;
    final dir = Directory(p.join(baseDir, 'artwork_cache'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// Persistent directory for user-selected custom artist cover images.
  Future<String> getArtistCoversDirectory() async {
    final baseDir =
        _appSupportDirPath ?? (await getApplicationSupportDirectory()).path;
    final dir = Directory(p.join(baseDir, 'artist_covers'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  // ---------------------------------------------------------------------------
  // Artist Metadata (Custom Covers)
  // ---------------------------------------------------------------------------

  Future<Map<String, String>> getAllArtistCovers() async {
    final rows = await _database.query('artist_metadata');
    final map = <String, String>{};
    for (final row in rows) {
      final key = (row['artist_key'] as String?)?.trim().toLowerCase() ?? '';
      final cover = (row['cover_path'] as String?)?.trim() ?? '';
      if (key.isNotEmpty && cover.isNotEmpty) {
        map[key] = cover;
      }
    }
    return map;
  }

  Future<String?> getArtistCover(String artistKey) async {
    final norm = artistKey.trim().toLowerCase();
    if (norm.isEmpty) return null;
    final rows = await _database.query(
      'artist_metadata',
      columns: ['cover_path'],
      where: 'artist_key = ?',
      whereArgs: [norm],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final path = (rows.first['cover_path'] as String?)?.trim();
    return (path != null && path.isNotEmpty) ? path : null;
  }

  Future<void> upsertArtistCover(String artistKey, String coverPath) async {
    final norm = artistKey.trim().toLowerCase();
    if (norm.isEmpty) return;
    await _database.insert(
      'artist_metadata',
      {
        'artist_key': norm,
        'cover_path': coverPath,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteArtistCover(String artistKey) async {
    final norm = artistKey.trim().toLowerCase();
    if (norm.isEmpty) return;
    await _database.delete(
      'artist_metadata',
      where: 'artist_key = ?',
      whereArgs: [norm],
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    await db?.close();
  }

  // ---------------------------------------------------------------------------
  // Tracks CRUD
  // ---------------------------------------------------------------------------

  Future<List<Track>> getAllTracks() async {
    final rows = await _database.query(
      'tracks',
      orderBy: 'LOWER(title) ASC',
    );
    return rows.map(Track.fromDbMap).toList();
  }

  Future<Track?> getTrack(String path) async {
    final rows = await _database.query(
      'tracks',
      where: 'path = ?',
      whereArgs: [path],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Track.fromDbMap(rows.first);
  }

  Future<void> upsertTracks(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    await _database.transaction((txn) async {
      final batch = txn.batch();
      for (final track in tracks) {
        batch.insert(
          'tracks',
          track.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> updateTrack(Track track) async {
    await _database.insert(
      'tracks',
      track.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTrack(String path) async {
    final norm = p.normalize(path);
    if (Platform.isWindows) {
      await _database.delete(
        'tracks',
        where: 'LOWER(path) = LOWER(?)',
        whereArgs: [norm],
      );
    } else {
      await _database.delete('tracks', where: 'path = ?', whereArgs: [norm]);
    }
  }

  Future<int> deleteTracksByFolder(String folderPath) async {
    final norm = p.normalize(folderPath);
    if (Platform.isWindows) {
      return _database.delete(
        'tracks',
        where: 'LOWER(source_folder) = LOWER(?)',
        whereArgs: [norm],
      );
    }
    return _database.delete(
      'tracks',
      where: 'source_folder = ?',
      whereArgs: [norm],
    );
  }

  Future<void> setTrackMissingFlags({
    required Set<String> missingPaths,
    required Set<String> presentPaths,
  }) async {
    if (missingPaths.isEmpty && presentPaths.isEmpty) return;
    await _database.transaction((txn) async {
      final batch = txn.batch();
      for (final path in missingPaths) {
        batch.update(
          'tracks',
          {'file_missing': 1},
          where: 'path = ?',
          whereArgs: [path],
        );
      }
      for (final path in presentPaths) {
        batch.update(
          'tracks',
          {'file_missing': 0},
          where: 'path = ?',
          whereArgs: [path],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Track?> incrementPlayStats(String path) async {
    final existing = await getTrack(path);
    if (existing == null) return null;
    final updated = existing.copyWith(
      playCount: existing.playCount + 1,
      lastPlayed: () => DateTime.now(),
    );
    await updateTrack(updated);
    return updated;
  }

  // ---------------------------------------------------------------------------
  // Playlists CRUD
  // ---------------------------------------------------------------------------

  Future<List<Playlist>> getAllPlaylists() async {
    final rows = await _database.query('playlists');
    return rows.map(Playlist.fromDbMap).toList();
  }

  Future<Playlist?> getPlaylist(String id) async {
    final rows = await _database.query(
      'playlists',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Playlist.fromDbMap(rows.first);
  }

  Future<void> upsertPlaylist(Playlist playlist) async {
    await _database.insert(
      'playlists',
      playlist.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deletePlaylist(String id) async {
    if (SmartPlaylistIds.isSmart(id)) return;
    await _database.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  /// Removes [trackPaths] from every stored playlist (both custom playlists
  /// and `SmartPlaylistIds.favorites`) in a single atomic transaction.
  Future<void> removeTracksFromAllPlaylists(List<String> trackPaths) async {
    if (trackPaths.isEmpty) return;
    final removeNorm = trackPaths
        .map(
          (path) => Platform.isWindows
              ? p.normalize(path).toLowerCase()
              : p.normalize(path),
        )
        .toSet();
    final playlists = await getAllPlaylists();
    final modified = <Playlist>[];
    for (final pl in playlists) {
      final nextPaths = pl.trackPaths.where((path) {
        final norm = Platform.isWindows
            ? p.normalize(path).toLowerCase()
            : p.normalize(path);
        return !removeNorm.contains(norm);
      }).toList();
      final nextAdded = pl.addedTrackPaths.where((path) {
        final norm = Platform.isWindows
            ? p.normalize(path).toLowerCase()
            : p.normalize(path);
        return !removeNorm.contains(norm);
      }).toList();
      if (nextPaths.length != pl.trackPaths.length ||
          nextAdded.length != pl.addedTrackPaths.length) {
        modified.add(
          pl.copyWith(trackPaths: nextPaths, addedTrackPaths: nextAdded),
        );
      }
    }
    if (modified.isEmpty) return;
    await _database.transaction((txn) async {
      final batch = txn.batch();
      for (final pl in modified) {
        batch.insert(
          'playlists',
          pl.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<bool> toggleFavorite(String trackPath) async {
    final current = await getPlaylist(SmartPlaylistIds.favorites) ??
        const Playlist(id: SmartPlaylistIds.favorites, name: 'Favorites');
    final paths = List<String>.of(current.trackPaths);
    final added = List<String>.of(current.addedTrackPaths);

    final bool nowFavorited;
    if (paths.contains(trackPath)) {
      paths.remove(trackPath);
      added.remove(trackPath);
      nowFavorited = false;
    } else {
      paths.add(trackPath);
      if (!added.contains(trackPath)) {
        added.add(trackPath);
      }
      nowFavorited = true;
    }

    await upsertPlaylist(
      current.copyWith(trackPaths: paths, addedTrackPaths: added),
    );
    return nowFavorited;
  }

  // ---------------------------------------------------------------------------
  // Settings & Persisted PlayerState
  // ---------------------------------------------------------------------------

  Future<AppSettings> loadSettings() async {
    final raw = await _getKv(_settingsKey);
    if (raw == null) return const AppSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppSettings(
        musicFolders: (map['music_folders'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        artistSeparators: (map['artist_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultArtistSeparators,
        disabledSeparators: (map['disabled_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        multiGenreEnabled: (map['multi_genre_enabled'] as bool?) ?? true,
        genreSeparators: (map['genre_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultGenreSeparators,
        disabledGenreSeparators: (map['disabled_genre_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultDisabledGenreSeparators,
        theme: (map['theme'] as String?) ?? 'dark',
        albumViewMode: AlbumViewMode.fromName(map['album_view_mode'] as String?),
        albumSortField:
            AlbumSortField.fromName(map['album_sort_field'] as String?),
        albumSortAscending: (map['album_sort_ascending'] as bool?) ?? true,
        albumReleaseDateColWidth:
            ((map['album_release_date_col_width'] as num?)?.toDouble() ?? 130.0)
                .clamp(88.0, 240.0),
        albumDurationColWidth:
            ((map['album_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        artistViewMode:
            ArtistViewMode.fromName(map['artist_view_mode'] as String?),
        artistSortField:
            ArtistSortField.fromName(map['artist_sort_field'] as String?),
        artistSortAscending: (map['artist_sort_ascending'] as bool?) ?? true,
        artistTrackCountColWidth:
            ((map['artist_track_count_col_width'] as num?)?.toDouble() ?? 120.0)
                .clamp(88.0, 240.0),
        artistDurationColWidth:
            ((map['artist_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        genreViewMode:
            GenreViewMode.fromName(map['genre_view_mode'] as String?),
        genreSortField:
            GenreSortField.fromName(map['genre_sort_field'] as String?),
        genreSortAscending: (map['genre_sort_ascending'] as bool?) ?? true,
        genreTrackCountColWidth:
            ((map['genre_track_count_col_width'] as num?)?.toDouble() ?? 120.0)
                .clamp(88.0, 240.0),
        genreDurationColWidth:
            ((map['genre_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        playlistSortField: PlaylistSortField.fromName(
          map['playlist_sort_field'] as String?,
        ),
        playlistSortAscending:
            (map['playlist_sort_ascending'] as bool?) ?? true,
        playlistDetailSorts: _parsePlaylistDetailSorts(
          map['playlist_detail_sorts'],
        ),
        sidePanelWidth: ((map['side_panel_width'] as num?)?.toDouble() ??
                kDefaultSidePanelWidth)
            .clamp(kMinSidePanelWidth, kMaxSidePanelWidth),
        exclusiveAudioMode: (map['exclusive_audio_mode'] as bool?) ?? false,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _setKv(
      _settingsKey,
      jsonEncode({
        'music_folders': settings.musicFolders,
        'artist_separators': settings.artistSeparators,
        'disabled_separators': settings.disabledSeparators,
        'multi_genre_enabled': settings.multiGenreEnabled,
        'genre_separators': settings.genreSeparators,
        'disabled_genre_separators': settings.disabledGenreSeparators,
        'theme': settings.theme,
        'album_view_mode': settings.albumViewMode.name,
        'album_sort_field': settings.albumSortField.name,
        'album_sort_ascending': settings.albumSortAscending,
        'album_release_date_col_width': settings.albumReleaseDateColWidth,
        'album_duration_col_width': settings.albumDurationColWidth,
        'artist_view_mode': settings.artistViewMode.name,
        'artist_sort_field': settings.artistSortField.name,
        'artist_sort_ascending': settings.artistSortAscending,
        'artist_track_count_col_width': settings.artistTrackCountColWidth,
        'artist_duration_col_width': settings.artistDurationColWidth,
        'genre_view_mode': settings.genreViewMode.name,
        'genre_sort_field': settings.genreSortField.name,
        'genre_sort_ascending': settings.genreSortAscending,
        'genre_track_count_col_width': settings.genreTrackCountColWidth,
        'genre_duration_col_width': settings.genreDurationColWidth,
        'playlist_sort_field': settings.playlistSortField.name,
        'playlist_sort_ascending': settings.playlistSortAscending,
        'playlist_detail_sorts': {
          for (final entry in settings.playlistDetailSorts.entries)
            entry.key: {
              'field': entry.value.field.name,
              'ascending': entry.value.ascending,
            },
        },
        'side_panel_width': settings.sidePanelWidth,
        'exclusive_audio_mode': settings.exclusiveAudioMode,
      }),
    );
  }

  Map<String, PlaylistDetailSortConfig> _parsePlaylistDetailSorts(Object? raw) {
    if (raw is! Map) return const {};
    final parsed = <String, PlaylistDetailSortConfig>{};
    for (final entry in raw.entries) {
      final key = entry.key?.toString();
      final val = entry.value;
      if (key == null || key.isEmpty || val is! Map) continue;
      parsed[key] = PlaylistDetailSortConfig(
        field: PlaylistDetailSortField.fromName(val['field'] as String?),
        ascending: (val['ascending'] as bool?) ?? true,
      );
    }
    return Map<String, PlaylistDetailSortConfig>.unmodifiable(parsed);
  }

  Future<SavedPlayerState> loadPlayerState() async {
    final raw = await _getKv(_playerStateKey);
    if (raw == null) return const SavedPlayerState();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final queue =
          (map['queue'] as List?)?.map((e) => e.toString()).toList() ??
              const [];
      final originalQueue = (map['original_queue'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          queue;
      return SavedPlayerState(
        currentTrackPath: map['current_track_path'] as String?,
        positionSeconds: (map['position_seconds'] as num?)?.toDouble() ?? 0.0,
        queue: queue,
        originalQueue: originalQueue,
        queueIndex: (map['queue_index'] as num?)?.toInt() ?? -1,
        repeatMode: AuraRepeatMode.fromStorage(map['repeat_mode'] as String?),
        shuffle: (map['shuffle'] as bool?) ?? false,
        volume: (map['volume'] as num?)?.toDouble() ?? 0.7,
        audioOutputDevice:
            (map['audio_output_device'] as String?) ?? 'auto',
      );
    } catch (_) {
      return const SavedPlayerState();
    }
  }

  Future<void> savePlayerState(SavedPlayerState state) async {
    await _setKv(
      _playerStateKey,
      jsonEncode({
        'current_track_path': state.currentTrackPath,
        'position_seconds': state.positionSeconds,
        'queue': state.queue,
        'original_queue': state.originalQueue,
        'queue_index': state.queueIndex,
        'repeat_mode': state.repeatMode.storageKey,
        'shuffle': state.shuffle,
        'volume': state.volume,
        'audio_output_device': state.audioOutputDevice,
      }),
    );
  }

  static const Set<String> _validLyricsSources = {
    'ttml',
    'json',
    'lrc',
    'txt',
    'embedded',
  };

  String _normLyricsPrefPath(String trackPath) {
    final normalized = p.normalize(trackPath);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  /// Returns `'auto'` or an explicit preferred lyrics source (`'ttml'`,
  /// `'json'`, `'lrc'`, `'txt'`, `'embedded'`) for [trackPath].
  Future<String> getTrackLyricsSourcePreference(String trackPath) async {
    if (trackPath.isEmpty) return 'auto';
    final raw = await _getKv(_lyricsSourcePrefsKey);
    if (raw == null || raw.isEmpty) return 'auto';
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final val = map[_normLyricsPrefPath(trackPath)] as String?;
      if (val != null && _validLyricsSources.contains(val)) {
        return val;
      }
    } catch (_) {}
    return 'auto';
  }

  /// Persists the preferred lyrics display source for [trackPath]. Passing
  /// `'auto'` clears any per-track override so default priority order applies.
  Future<void> setTrackLyricsSourcePreference(
    String trackPath,
    String source,
  ) async {
    if (trackPath.isEmpty) return;
    final key = _normLyricsPrefPath(trackPath);
    Map<String, dynamic> map = <String, dynamic>{};
    final raw = await _getKv(_lyricsSourcePrefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    if (source == 'auto' || !_validLyricsSources.contains(source)) {
      map.remove(key);
    } else {
      map[key] = source;
    }
    await _setKv(_lyricsSourcePrefsKey, jsonEncode(map));
  }

  Future<void> upsertPendingTagWrite(
    String trackPath,
    Map<String, dynamic> payload,
  ) async {
    await _database.insert(
      'pending_tag_writes',
      {
        'track_path': trackPath,
        'payload_json': jsonEncode(payload),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getPendingTagWrite(String trackPath) async {
    final rows = await _database.query(
      'pending_tag_writes',
      columns: ['payload_json'],
      where: 'track_path = ?',
      whereArgs: [trackPath],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(
        jsonDecode(rows.first['payload_json'] as String) as Map,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Map<String, dynamic>>> getAllPendingTagWrites() async {
    final rows = await _database.query(
      'pending_tag_writes',
      orderBy: 'updated_at ASC',
    );
    final result = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final trackPath = row['track_path'] as String?;
      final raw = row['payload_json'] as String?;
      if (trackPath == null || raw == null) continue;
      try {
        result[trackPath] = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return result;
  }

  Future<void> deletePendingTagWrite(String trackPath) async {
    await _database.delete(
      'pending_tag_writes',
      where: 'track_path = ?',
      whereArgs: [trackPath],
    );
  }

  Future<String?> _getKv(String key) async {
    final rows = await _database.query(
      'kv_store',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> _setKv(String key, String value) async {
    await _database.insert(
      'kv_store',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
