part of 'library_tracks_provider.dart';

/// Favorites and custom playlist CRUD mutations for [LibraryNotifier].
mixin _LibraryPlaylistMutations on _LibraryNotifierBase {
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
}
