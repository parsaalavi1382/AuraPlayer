part of 'app_database.dart';

/// Tracks and Playlists CRUD operations for [AppDatabase].
mixin _AppDatabaseTracksDao on _AppDatabaseBase {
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
    final removeNorm = trackPaths.map(normalizePathKey).toSet();
    final playlists = await getAllPlaylists();
    final modified = <Playlist>[];
    for (final pl in playlists) {
      final nextPaths = pl.trackPaths
          .where((path) => !removeNorm.contains(normalizePathKey(path)))
          .toList();
      final nextAdded = pl.addedTrackPaths
          .where((path) => !removeNorm.contains(normalizePathKey(path)))
          .toList();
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
}
