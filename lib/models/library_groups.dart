import 'track.dart';

/// Derived grouping of tracks belonging to the same album (`album::primaryArtist`).
/// Mirrors `AlbumGroup` from `python/ui/models/library_group_models.py`.
class AlbumGroup {
  final String albumKey;
  final String albumName;
  final List<String> albumArtists;
  final String year;
  final List<Track> tracks;

  const AlbumGroup({
    required this.albumKey,
    required this.albumName,
    required this.albumArtists,
    required this.year,
    required this.tracks,
  });

  double get totalDuration =>
      tracks.fold(0.0, (sum, track) => sum + track.duration);

  bool get hasArt =>
      tracks.any((t) => t.artworkPath != null || t.hasEmbeddedArt);

  /// Returns the first cached artwork path across sibling tracks in this album.
  String? get representativeArtworkPath {
    for (final track in tracks) {
      if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
        return track.artworkPath;
      }
    }
    return null;
  }

  /// First track that has embedded art (used for lazy byte extraction fallback).
  Track? get representativeArtworkTrack {
    for (final track in tracks) {
      if (track.hasEmbeddedArt) return track;
    }
    return tracks.isNotEmpty ? tracks.first : null;
  }

  List<String> get genres {
    final seen = <String>{};
    final result = <String>[];
    for (final t in tracks) {
      if (t.genre.isNotEmpty) {
        for (final raw in t.genre.split(',')) {
          final trimmed = raw.trim();
          if (trimmed.isNotEmpty && seen.add(trimmed.toLowerCase())) {
            result.add(trimmed);
          }
        }
      }
    }
    return result;
  }
}

/// Derived grouping of tracks to which an artist contributed (primary or guest).
/// Mirrors `ArtistGroup` from `python/ui/models/library_group_models.py`.
class ArtistGroup {
  final String name;
  final List<Track> tracks;

  const ArtistGroup({
    required this.name,
    required this.tracks,
  });

  int get trackCount => tracks.length;

  String? get representativeArtworkPath {
    for (final track in tracks) {
      if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
        return track.artworkPath;
      }
    }
    return null;
  }
}

/// Derived genre entry with normalized Title-Case name and track count.
class GenreGroup {
  final String name;
  final List<Track> tracks;

  const GenreGroup({
    required this.name,
    required this.tracks,
  });

  int get trackCount => tracks.length;
}

/// Computes sorted `AlbumGroup` entries from a flat track list.
List<AlbumGroup> buildAlbumGroups(List<Track> tracks) {
  final grouped = <String, List<Track>>{};
  final metaSeed = <String, Track>{};

  for (final track in tracks) {
    final key = track.albumKey;
    grouped.putIfAbsent(key, () => <Track>[]).add(track);
    metaSeed.putIfAbsent(key, () => track);
  }

  final albums = grouped.entries.map((entry) {
    final seed = metaSeed[entry.key]!;
    final sortedTracks = List<Track>.of(entry.value)
      ..sort((a, b) {
        final discCmp = a.discNumber.compareTo(b.discNumber);
        if (discCmp != 0) return discCmp;
        final trackCmp = (a.trackNumber ?? 999).compareTo(b.trackNumber ?? 999);
        if (trackCmp != 0) return trackCmp;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });

    final nonEmptyYear = sortedTracks
        .map((t) => t.year)
        .firstWhere((y) => y.isNotEmpty, orElse: () => seed.year);

    return AlbumGroup(
      albumKey: entry.key,
      albumName: seed.album,
      albumArtists: seed.albumArtists,
      year: nonEmptyYear,
      tracks: sortedTracks,
    );
  }).toList();

  albums.sort(
    (a, b) => a.albumName.toLowerCase().compareTo(b.albumName.toLowerCase()),
  );
  return albums;
}

/// Computes sorted `ArtistGroup` entries across all contributing artists.
List<ArtistGroup> buildArtistGroups(List<Track> tracks) {
  final grouped = <String, List<Track>>{};
  final canonicalNames = <String, String>{};

  for (final track in tracks) {
    for (final artist in track.artists) {
      final key = artist.toLowerCase();
      canonicalNames.putIfAbsent(key, () => artist);
      grouped.putIfAbsent(key, () => <Track>[]).add(track);
    }
  }

  final artists = grouped.entries
      .map(
        (e) => ArtistGroup(
          name: canonicalNames[e.key]!,
          tracks: e.value,
        ),
      )
      .toList();

  artists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return artists;
}

/// Computes sorted `GenreGroup` entries with Title-Case normalization.
List<GenreGroup> buildGenreGroups(List<Track> tracks) {
  final grouped = <String, List<Track>>{};

  String toTitleCase(String input) {
    return input
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .join(' ');
  }

  for (final track in tracks) {
    if (track.genre.trim().isEmpty) {
      grouped.putIfAbsent('Unknown Genre', () => <Track>[]).add(track);
    } else {
      final parts = track.genre
          .split(',')
          .map((g) => g.trim())
          .where((g) => g.isNotEmpty);
      var added = false;
      for (final g in parts) {
        final normalized = toTitleCase(g);
        grouped.putIfAbsent(normalized, () => <Track>[]).add(track);
        added = true;
      }
      if (!added) {
        grouped.putIfAbsent('Unknown Genre', () => <Track>[]).add(track);
      }
    }
  }

  final genres = grouped.entries
      .map((e) => GenreGroup(name: e.key, tracks: e.value))
      .toList();
  genres.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return genres;
}
