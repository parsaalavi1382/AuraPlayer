import '../core/artist_splitter.dart';
import 'player_state_model.dart';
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

  /// Up to 4 representative artwork tracks from distinct albums where this
  /// artist is credited in `albumArtist` (excluding coverless albums), ordered
  /// by earliest library addition timestamp (`fileMtimeMs` ascending).
  final List<Track> collageArtworkTracks;

  const ArtistGroup({
    required this.name,
    required this.tracks,
    this.collageArtworkTracks = const [],
  });

  int get trackCount => tracks.length;

  double get totalDuration =>
      tracks.fold(0.0, (sum, track) => sum + track.duration);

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

  double get totalDuration =>
      tracks.fold(0.0, (sum, track) => sum + track.duration);

  /// Up to 4 representative artwork tracks from distinct albums in this genre
  /// that have valid cover artwork, ordered by each album's earliest library
  /// addition timestamp (`min(track.fileMtimeMs)` ascending).
  List<Track> get collageArtworkTracks {
    // Group all tracks in this genre by distinct album name (case-insensitive).
    final byAlbum = <String, List<Track>>{};
    for (final t in tracks) {
      final normAlbum = t.album.trim().toLowerCase();
      final key = normAlbum.isNotEmpty ? normAlbum : t.path.toLowerCase();
      byAlbum.putIfAbsent(key, () => <Track>[]).add(t);
    }

    final eligible = <(String, int, Track)>[];
    for (final entry in byAlbum.entries) {
      Track? repArt;
      int earliestAdded = 1 << 62;
      for (final t in entry.value) {
        final m = t.fileMtimeMs;
        if (m != null && m < earliestAdded) {
          earliestAdded = m;
        }
        if (repArt == null &&
            t.artworkPath != null &&
            t.artworkPath!.isNotEmpty) {
          repArt = t;
        }
      }
      if (repArt == null) {
        for (final t in entry.value) {
          if (t.hasEmbeddedArt) {
            repArt = t;
            break;
          }
        }
      }
      // Exclude albums without valid cover artwork.
      if (repArt != null) {
        eligible.add((entry.key, earliestAdded, repArt));
      }
    }

    eligible.sort((a, b) {
      final cmp = a.$2.compareTo(b.$2);
      if (cmp != 0) return cmp;
      return a.$1.compareTo(b.$1);
    });

    return eligible.take(4).map((e) => e.$3).toList();
  }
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
///
/// Each artist's `collageArtworkTracks` is derived strictly from distinct
/// albums where that artist is credited in `albumArtist` (split using
/// [activeSeparators]), excluding coverless albums and ordered by each album's
/// earliest-added track (`min(track.fileMtimeMs)` ascending).
List<ArtistGroup> buildArtistGroups(
  List<Track> tracks, {
  List<String> activeSeparators = kDefaultArtistSeparators,
}) {
  final grouped = <String, List<Track>>{};
  final canonicalNames = <String, String>{};

  // Pre-group all library tracks by albumKey to compute each album's
  // albumArtists, earliest library addition timestamp, and representative art.
  final tracksByAlbum = <String, List<Track>>{};
  for (final track in tracks) {
    tracksByAlbum.putIfAbsent(track.albumKey, () => <Track>[]).add(track);
    for (final artist in track.artists) {
      final key = artist.trim().toLowerCase();
      if (key.isEmpty) continue;
      canonicalNames.putIfAbsent(key, () => artist.trim());
      grouped.putIfAbsent(key, () => <Track>[]).add(track);
    }
  }

  // Index eligible cover-bearing albums by normalized albumArtist key.
  final albumsByAlbumArtist = <String, List<(String, int, Track)>>{};
  for (final entry in tracksByAlbum.entries) {
    final albumTracks = entry.value;
    Track? repArt;
    int earliestAdded = 1 << 62;
    final albumArtistKeys = <String>{};

    for (final t in albumTracks) {
      final m = t.fileMtimeMs;
      if (m != null && m < earliestAdded) {
        earliestAdded = m;
      }
      if (repArt == null &&
          t.artworkPath != null &&
          t.artworkPath!.isNotEmpty) {
        repArt = t;
      }
      if (t.albumArtists.isNotEmpty) {
        final split = splitArtists(t.albumArtists, activeSeparators);
        for (final aa in split) {
          final norm = aa.trim().toLowerCase();
          if (norm.isNotEmpty && norm != 'unknown artist') {
            albumArtistKeys.add(norm);
          }
        }
      }
    }

    if (repArt == null) {
      for (final t in albumTracks) {
        if (t.hasEmbeddedArt) {
          repArt = t;
          break;
        }
      }
    }

    // Exclude albums without valid cover artwork from collage count & layout.
    if (repArt == null) continue;

    for (final aaKey in albumArtistKeys) {
      albumsByAlbumArtist
          .putIfAbsent(aaKey, () => <(String, int, Track)>[])
          .add((entry.key, earliestAdded, repArt));
    }
  }

  for (final list in albumsByAlbumArtist.values) {
    list.sort((a, b) {
      final cmp = a.$2.compareTo(b.$2);
      if (cmp != 0) return cmp;
      return a.$1.compareTo(b.$1);
    });
  }

  final artists = grouped.entries.map((e) {
    final eligible = albumsByAlbumArtist[e.key] ?? const [];
    return ArtistGroup(
      name: canonicalNames[e.key]!,
      tracks: e.value,
      collageArtworkTracks: eligible.take(4).map((x) => x.$3).toList(),
    );
  }).toList();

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
