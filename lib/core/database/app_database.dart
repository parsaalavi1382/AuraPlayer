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
import '../utils/path_utils.dart';

part 'app_database_settings.dart';
part 'app_database_tracks.dart';

abstract class _AppDatabaseBase {
  Database get _database;
  Future<String?> _getKv(String key);
  Future<void> _setKv(String key, String value);
}

/// Platform-safe SQLite storage layer for AuraPlayer.
///
/// Uses `sqflite_common_ffi` on Desktop (`Windows`, `macOS`, `Linux`) and
/// native `sqflite` on Mobile (`Android`, `iOS`).
/// Completely decoupled from Flutter UI widgets.
class AppDatabase extends _AppDatabaseBase
    with _AppDatabaseTracksDao, _AppDatabaseSettingsDao {
  static const int _schemaVersion = 3;
  static const String _dbFileName = 'auraplayer.db';
  static const String _settingsKey = 'app_settings';
  static const String _playerStateKey = 'player_state';
  static const String _lyricsSourcePrefsKey = 'lyrics_source_prefs';

  static const Set<String> _validLyricsSources = {
    'ttml',
    'json',
    'lrc',
    'txt',
    'embedded',
  };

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

  @override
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

  // ---------------------------------------------------------------------------
  // Pending Tag Writes
  // ---------------------------------------------------------------------------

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

  // ---------------------------------------------------------------------------
  // Key-Value Store & Lifecycle
  // ---------------------------------------------------------------------------

  @override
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

  @override
  Future<void> _setKv(String key, String value) async {
    await _database.insert(
      'kv_store',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    await db?.close();
  }
}
