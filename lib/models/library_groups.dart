import '../core/artist_splitter.dart';
import 'player_state_model.dart';
import 'track.dart';

final Expando<double> _albumDurationCache = Expando<double>();
final Expando<double> _artistDurationCache = Expando<double>();
final Expando<double> _genreDurationCache = Expando<double>();
final Expando<List<Track>> _genreCollageCache = Expando<List<Track>>();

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

  double get totalDuration => _albumDurationCache[this] ??=
      tracks.fold<double>(0.0, (sum, track) => sum + track.duration);

  bool get hasArt => tracks.any(
        (t) =>
            (t.artworkPath != null && t.artworkPath!.isNotEmpty) ||
            t.hasEmbeddedArt,
      );

  /// Returns the first cached artwork path across sibling tracks in this album.
  String? get representativeArtworkPath {
    for (final track in tracks) {
      if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
        return track.artworkPath;
      }
    }
    return null;
  }

  /// First track that has cached or embedded art (used for lazy byte
  /// extraction fallback).
  Track? get representativeArtworkTrack {
    for (final track in tracks) {
      if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
        return track;
      }
    }
    for (final track in tracks) {
      if (track.hasEmbeddedArt) return track;
    }
    return tracks.isNotEmpty ? tracks.first : null;
  }

  List<String> get genres {
    final seen = <String>{};
    final result = <String>[];
    for (final t in tracks) {
      for (final g in splitGenres(t.genre, userEdited: t.isMetadataUserEdited)) {
        if (seen.add(g.toLowerCase())) {
          result.add(g);
        }
      }
    }
    return result;
  }

  bool get hasUserEditedMetadata =>
      tracks.any((t) => t.isMetadataUserEdited);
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

  /// Optional user-selected custom artist cover path persisted in SQLite
  /// `artist_metadata` (takes Priority 1 over own album covers and monogram).
  final String? customCoverPath;

  const ArtistGroup({
    required this.name,
    required this.tracks,
    this.collageArtworkTracks = const [],
    this.customCoverPath,
  });

  int get trackCount => tracks.length;

  double get totalDuration => _artistDurationCache[this] ??=
      tracks.fold<double>(0.0, (sum, track) => sum + track.duration);

  bool get hasCustomCover =>
      customCoverPath != null && customCoverPath!.isNotEmpty;

  String? get representativeArtworkPath {
    if (hasCustomCover) return customCoverPath;
    for (final track in collageArtworkTracks) {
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

  double get totalDuration => _genreDurationCache[this] ??=
      tracks.fold<double>(0.0, (sum, track) => sum + track.duration);

  /// Up to 4 representative artwork tracks from distinct albums in this genre
  /// that have valid cover artwork, ordered by each album's earliest library
  /// addition timestamp (`min(track.fileMtimeMs)` ascending).
  List<Track> get collageArtworkTracks =>
      _genreCollageCache[this] ??= _computeCollageArtworkTracks();

  List<Track> _computeCollageArtworkTracks() {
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

/// Single-source-of-truth artist resolver for [track].
/// Strictly splits only on `;` when `track.isMetadataUserEdited` is `true` or
/// when a raw entry contains `;`; otherwise uses [activeSeparators].
List<String> resolveTrackArtists(
  Track track,
  List<String> activeSeparators,
) {
  return splitArtists(
    track.artists,
    activeSeparators,
    userEdited: track.isMetadataUserEdited,
  );
}

/// Single-source-of-truth album-artist resolver for [track].
List<String> resolveTrackAlbumArtists(
  Track track,
  List<String> activeSeparators,
) {
  return splitArtists(
    track.albumArtists,
    activeSeparators,
    userEdited: track.isMetadataUserEdited,
  );
}

/// Single-source-of-truth genre resolver for [track].
List<String> resolveTrackGenres(
  Track track, {
  bool normalizeTitleCase = false,
  bool multiGenreEnabled = true,
  List<String>? activeSeparators,
}) {
  return splitGenres(
    track.genre,
    normalizeTitleCase: normalizeTitleCase,
    userEdited: track.isMetadataUserEdited,
    multiGenreEnabled: multiGenreEnabled,
    activeSeparators: activeSeparators,
  );
}

/// Computes sorted `ArtistGroup` entries across all contributing artists.
///
/// Indexes individual artist names parsed via `splitArtists` from **both**
/// `track.artists` and `track.albumArtists` (ignoring empty and
/// `'Unknown Artist'` placeholders), deduplicating each artist's track list by
/// `track.path`.
///
/// Each artist's `collageArtworkTracks` is derived strictly from distinct
/// albums where that artist is credited in `albumArtist` (split using
/// [activeSeparators]), excluding coverless albums and ordered by each album's
/// earliest-added track (`min(track.fileMtimeMs)` ascending).
List<ArtistGroup> buildArtistGroups(
  List<Track> tracks, {
  List<String> activeSeparators = kDefaultArtistSeparators,
  Map<String, String> artistCovers = const {},
}) {
  final grouped = <String, List<Track>>{};
  final seenPathsByArtist = <String, Set<String>>{};
  final canonicalNames = <String, String>{};

  void addTrackForArtist(String rawName, Track track) {
    final trimmed = rawName.trim();
    final key = trimmed.toLowerCase();
    if (key.isEmpty || key == 'unknown artist') return;
    canonicalNames.putIfAbsent(key, () => trimmed);
    final seen = seenPathsByArtist.putIfAbsent(key, () => <String>{});
    if (seen.add(track.path)) {
      grouped.putIfAbsent(key, () => <Track>[]).add(track);
    }
  }

  // Pre-group all library tracks by albumKey and index track.artists.
  final tracksByAlbum = <String, List<Track>>{};
  for (final track in tracks) {
    tracksByAlbum.putIfAbsent(track.albumKey, () => <Track>[]).add(track);
    if (track.artists.isNotEmpty) {
      for (final artist in resolveTrackArtists(track, activeSeparators)) {
        addTrackForArtist(artist, track);
      }
    }
  }

  // Index album tracks & eligible cover-bearing albums strictly by normalized
  // albumArtist (never track.artists), excluding standalone Unknown Album
  // tracks and coverless albums.
  final primaryAlbumsByArtist = <String, List<(String, int, Track)>>{};
  for (final entry in tracksByAlbum.entries) {
    final albumTracks = entry.value;
    final normAlbumName = albumTracks.first.album.trim().toLowerCase();
    final isRealAlbum =
        normAlbumName.isNotEmpty && normAlbumName != 'unknown album';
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
        final split = resolveTrackAlbumArtists(t, activeSeparators);
        for (final aa in split) {
          final trimmed = aa.trim();
          final norm = trimmed.toLowerCase();
          if (norm.isNotEmpty && norm != 'unknown artist') {
            canonicalNames.putIfAbsent(norm, () => trimmed);
            albumArtistKeys.add(norm);
          }
        }
      }
    }

    // Union every track belonging to this album into each albumArtist's tracks.
    for (final aaKey in albumArtistKeys) {
      final seen = seenPathsByArtist.putIfAbsent(aaKey, () => <String>{});
      final list = grouped.putIfAbsent(aaKey, () => <Track>[]);
      for (final t in albumTracks) {
        if (seen.add(t.path)) {
          list.add(t);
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

    // Exclude standalone Unknown Album tracks & coverless albums.
    if (!isRealAlbum || repArt == null) continue;

    for (final aaKey in albumArtistKeys) {
      primaryAlbumsByArtist
          .putIfAbsent(aaKey, () => <(String, int, Track)>[])
          .add((entry.key, earliestAdded, repArt));
    }
  }

  for (final list in primaryAlbumsByArtist.values) {
    list.sort((a, b) {
      final cmp = a.$2.compareTo(b.$2);
      if (cmp != 0) return cmp;
      return a.$1.compareTo(b.$1);
    });
  }

  final artists = grouped.entries.map((e) {
    final eligible = primaryAlbumsByArtist[e.key] ?? const [];
    return ArtistGroup(
      name: canonicalNames[e.key]!,
      tracks: e.value,
      collageArtworkTracks: eligible.take(4).map((x) => x.$3).toList(),
      customCoverPath: artistCovers[e.key],
    );
  }).toList();

  artists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return artists;
}

/// Normalizes a single genre token to Title Case to match `GenreGroup.name`.
String normalizeGenreName(String input) {
  return input
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// Splits a raw genre string into trimmed, deduplicated genre names
/// (case-insensitive deduplication, preserving first-seen order).
///
/// Semicolon / User-Edited & Settings Standard:
/// - If [multiGenreEnabled] is `false`, returns the raw genre string as a
///   single unsplit item (if non-empty).
/// - If [userEdited] is `true` OR [rawGenre] contains `;`, **only** splits on
///   `;` (preserving names like `"Rap/Hip Hop"` or `"R&B, Soul"`).
/// - Otherwise splits using [activeSeparators] (defaults to `['; ', ',']`).
///
/// Set [normalizeTitleCase] to `true` to match canonical `GenreGroup.name`
/// values produced by [buildGenreGroups].
List<String> splitGenres(
  String rawGenre, {
  bool normalizeTitleCase = false,
  bool userEdited = false,
  bool multiGenreEnabled = true,
  List<String>? activeSeparators,
}) {
  final trimmedRaw = rawGenre.trim();
  if (trimmedRaw.isEmpty) return const [];

  if (!multiGenreEnabled) {
    return [normalizeTitleCase ? normalizeGenreName(trimmedRaw) : trimmedRaw];
  }

  final bool semicolonOnly = userEdited || trimmedRaw.contains(';');
  final List<String> parts;
  if (semicolonOnly) {
    parts = trimmedRaw.split(';');
  } else {
    final seps = (activeSeparators ?? const [';', ','])
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (seps.isEmpty) {
      parts = [trimmedRaw];
    } else {
      final pattern = RegExp(seps.map(RegExp.escape).join('|'));
      parts = trimmedRaw.split(pattern);
    }
  }

  final seen = <String>{};
  final result = <String>[];
  for (final raw in parts) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      result.add(normalizeTitleCase ? normalizeGenreName(trimmed) : trimmed);
    }
  }
  return result;
}

/// Computes sorted `GenreGroup` entries with Title-Case normalization.
List<GenreGroup> buildGenreGroups(
  List<Track> tracks, {
  bool multiGenreEnabled = true,
  List<String>? activeSeparators,
}) {
  final grouped = <String, List<Track>>{};

  for (final track in tracks) {
    final parts = resolveTrackGenres(
      track,
      normalizeTitleCase: true,
      multiGenreEnabled: multiGenreEnabled,
      activeSeparators: activeSeparators,
    );
    if (parts.isEmpty) {
      grouped.putIfAbsent('Unknown Genre', () => <Track>[]).add(track);
    } else {
      for (final normalized in parts) {
        grouped.putIfAbsent(normalized, () => <Track>[]).add(track);
      }
    }
  }

  final genres = grouped.entries
      .map((e) => GenreGroup(name: e.key, tracks: e.value))
      .toList();
  genres.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return genres;
}
