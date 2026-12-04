import 'dart:convert';

/// Built-in Smart Playlist IDs matching `python/core/library_store.py`.
abstract final class SmartPlaylistIds {
  static const String favorites = 'smart_favorites';
  static const String recentlyAdded = 'smart_recently_added';
  static const String recentlyPlayed = 'smart_recently_played';
  static const String mostPlayed = 'smart_most_played';

  static bool isSmart(String id) => id.startsWith('smart_');
}

/// Ordered collection of track paths representing a user or smart playlist.
class Playlist {
  final String id;
  final String name;
  final String? coverPath;
  final List<String> trackPaths;

  /// Chronological order in which tracks were added (used for 4-cover collages).
  final List<String> addedTrackPaths;

  const Playlist({
    required this.id,
    required this.name,
    this.coverPath,
    this.trackPaths = const [],
    this.addedTrackPaths = const [],
  });

  bool get isSmart => SmartPlaylistIds.isSmart(id);

  Playlist copyWith({
    String? id,
    String? name,
    String? Function()? coverPath,
    List<String>? trackPaths,
    List<String>? addedTrackPaths,
  }) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      coverPath: coverPath != null ? coverPath() : this.coverPath,
      trackPaths: trackPaths ?? this.trackPaths,
      addedTrackPaths: addedTrackPaths ?? this.addedTrackPaths,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      'id': id,
      'name': name,
      'cover_path': coverPath,
      'track_paths_json': jsonEncode(trackPaths),
      'added_track_paths_json': jsonEncode(
        addedTrackPaths.isEmpty ? trackPaths : addedTrackPaths,
      ),
    };
  }

  factory Playlist.fromDbMap(Map<String, Object?> map) {
    List<String> decodePaths(Object? raw) {
      if (raw is String && raw.isNotEmpty) {
        try {
          final parsed = jsonDecode(raw);
          if (parsed is List) {
            return parsed.map((e) => e.toString()).toList();
          }
        } catch (_) {}
      }
      return const [];
    }

    final trackPaths = decodePaths(map['track_paths_json']);
    final addedPaths = decodePaths(map['added_track_paths_json']);

    return Playlist(
      id: (map['id'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'Untitled Playlist',
      coverPath: map['cover_path'] as String?,
      trackPaths: trackPaths,
      addedTrackPaths: addedPaths.isEmpty ? List.of(trackPaths) : addedPaths,
    );
  }
}
