import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/library_groups.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import 'library_sort_filter_providers.dart';
import 'library_tracks_provider.dart';

/// Cache key for memoized detail-page track sorting.
typedef DetailTrackSortKey = ({
  String entityKey,
  TrackSortField sortField,
  bool sortAscending,
});

/// Cached sorted tracks + pre-extracted paths list for a detail view.
typedef SortedTracksResult = ({List<Track> tracks, List<String> paths});

List<Track> _sortTracksForDetail(
  List<Track> tracks,
  TrackSortField sortField,
  bool sortAscending,
) {
  final sorted = List<Track>.of(tracks);
  sorted.sort((a, b) {
    final cmp = switch (sortField) {
      TrackSortField.title => compareLibraryStrings(a.title, b.title),
      TrackSortField.artist => compareLibraryStrings(
        a.artistsDisplay,
        b.artistsDisplay,
      ),
      TrackSortField.album => compareLibraryStrings(a.album, b.album),
      TrackSortField.genre => compareLibraryStrings(a.genre, b.genre),
      TrackSortField.duration => a.duration.compareTo(b.duration),
    };
    if (cmp == 0) return compareLibraryStrings(a.title, b.title);
    return sortAscending ? cmp : -cmp;
  });
  return sorted;
}

/// Derived album groupings (`album::primaryArtist`), sorted by persistent
/// Albums tab sort field & direction.
final albumGroupsProvider = Provider<List<AlbumGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField = ref.watch(
    libraryProvider.select((s) => s.settings.albumSortField),
  );
  final sortAscending = ref.watch(
    libraryProvider.select((s) => s.settings.albumSortAscending),
  );
  final albums = buildAlbumGroups(tracks);
  sortAlbumGroups(albums, sortField: sortField, sortAscending: sortAscending);
  return albums;
});

/// Derived artist groupings across all collaborating artists, sorted by
/// persistent Artists tab sort field & direction.
final artistGroupsProvider = Provider<List<ArtistGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final artistCovers = ref.watch(libraryProvider.select((s) => s.artistCovers));
  final activeSeparators = ref.watch(
    libraryProvider.select((s) => s.settings.activeSeparators),
  );
  final sortField = ref.watch(
    libraryProvider.select((s) => s.settings.artistSortField),
  );
  final sortAscending = ref.watch(
    libraryProvider.select((s) => s.settings.artistSortAscending),
  );
  final artists = buildArtistGroups(
    tracks,
    activeSeparators: activeSeparators,
    artistCovers: artistCovers,
  );
  sortArtistGroups(artists, sortField: sortField, sortAscending: sortAscending);
  return artists;
});

/// Derived genre groupings, sorted by persistent Genres tab sort field & direction.
final genreGroupsProvider = Provider<List<GenreGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField = ref.watch(
    libraryProvider.select((s) => s.settings.genreSortField),
  );
  final sortAscending = ref.watch(
    libraryProvider.select((s) => s.settings.genreSortAscending),
  );
  final multiGenreEnabled = ref.watch(
    libraryProvider.select((s) => s.settings.multiGenreEnabled),
  );
  final activeGenreSeparators = ref.watch(
    libraryProvider.select((s) => s.settings.activeGenreSeparators),
  );
  final genres = buildGenreGroups(
    tracks,
    multiGenreEnabled: multiGenreEnabled,
    activeSeparators: activeGenreSeparators,
  );
  sortGenreGroups(genres, sortField: sortField, sortAscending: sortAscending);
  return genres;
});

/// Derived playlists list from [libraryProvider].
final playlistsProvider = Provider<List<Playlist>>((ref) {
  return ref.watch(libraryProvider.select((s) => s.playlists));
});

/// Memoized lookup for a single [AlbumGroup] by `albumKey`.
final albumGroupByKeyProvider = Provider.family<AlbumGroup?, String>((
  ref,
  albumKey,
) {
  final albums = ref.watch(albumGroupsProvider);
  for (final candidate in albums) {
    if (candidate.albumKey == albumKey) return candidate;
  }
  return null;
});

/// Memoized lookup for a single [ArtistGroup] by normalized artist name.
final artistGroupByKeyProvider = Provider.family<ArtistGroup?, String>((
  ref,
  targetKey,
) {
  final artists = ref.watch(artistGroupsProvider);
  for (final candidate in artists) {
    if (candidate.name.trim().toLowerCase() == targetKey) return candidate;
  }
  return null;
});

/// Memoized primary and "Appears on" album shelves for `ArtistDetailView`.
final artistDetailAlbumsProvider =
    Provider.family<
      ({List<AlbumGroup> primary, List<AlbumGroup> appearsOn}),
      String
    >((ref, targetKey) {
      final artist = ref.watch(artistGroupByKeyProvider(targetKey));
      if (artist == null) {
        return (primary: const <AlbumGroup>[], appearsOn: const <AlbumGroup>[]);
      }
      final allAlbums = ref.watch(albumGroupsProvider);
      final activeSeparators = ref.watch(
        libraryProvider.select((s) => s.settings.activeSeparators),
      );
      final primaryAlbums = <AlbumGroup>[];
      final appearsOnAlbums = <AlbumGroup>[];

      for (final album in allAlbums) {
        final normAlbumName = album.albumName.trim().toLowerCase();
        if (normAlbumName.isEmpty || normAlbumName == 'unknown album') continue;

        final isPrimary = album.tracks.any(
          (t) =>
              t.albumArtists.isNotEmpty &&
              resolveTrackAlbumArtists(
                t,
                activeSeparators,
              ).any((a) => a.trim().toLowerCase() == targetKey),
        );
        if (isPrimary) {
          primaryAlbums.add(album);
        } else if (album.tracks.any(
          (t) =>
              t.artists.isNotEmpty &&
              resolveTrackArtists(
                t,
                activeSeparators,
              ).any((a) => a.trim().toLowerCase() == targetKey),
        )) {
          appearsOnAlbums.add(album);
        }
      }
      return (primary: primaryAlbums, appearsOn: appearsOnAlbums);
    });

/// First album (in default library/date-added order, matching strictly on
/// `albumArtists` regardless of position) that has valid cover artwork.
/// Returns `null` when the artist has no own albums with cover art (never
/// matches `track.artists` or standalone `Unknown Album` track artwork).
final artistRepresentativeAlbumProvider = Provider.family<AlbumGroup?, String>((
  ref,
  targetKey,
) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final activeSeparators = ref.watch(
    libraryProvider.select((s) => s.settings.activeSeparators),
  );
  final albums = buildAlbumGroups(tracks);
  final primaryWithArt = <(AlbumGroup, int)>[];

  int earliestMtime(AlbumGroup album) {
    var minMtime = 1 << 62;
    for (final t in album.tracks) {
      final m = t.fileMtimeMs;
      if (m != null && m < minMtime) minMtime = m;
    }
    return minMtime;
  }

  for (final album in albums) {
    final normAlbumName = album.albumName.trim().toLowerCase();
    if (normAlbumName.isEmpty || normAlbumName == 'unknown album') continue;
    if (!album.hasArt) continue;

    final isPrimary = album.tracks.any(
      (t) =>
          t.albumArtists.isNotEmpty &&
          resolveTrackAlbumArtists(
            t,
            activeSeparators,
          ).any((a) => a.trim().toLowerCase() == targetKey),
    );
    if (isPrimary) {
      primaryWithArt.add((album, earliestMtime(album)));
    }
  }

  if (primaryWithArt.isEmpty) return null;
  primaryWithArt.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    if (c != 0) return c;
    return a.$1.albumKey.compareTo(b.$1.albumKey);
  });
  return primaryWithArt.first.$1;
});

/// Memoized sorted tracks + paths for `ArtistDetailView`.
final sortedArtistTracksProvider =
    Provider.family<SortedTracksResult, DetailTrackSortKey>((ref, key) {
      final artist = ref.watch(artistGroupByKeyProvider(key.entityKey));
      if (artist == null) {
        return (tracks: const <Track>[], paths: const <String>[]);
      }
      final sorted = _sortTracksForDetail(
        artist.tracks,
        key.sortField,
        key.sortAscending,
      );
      final paths = sorted.map((t) => t.path).toList(growable: false);
      return (tracks: sorted, paths: paths);
    });

/// Memoized lookup for a single [GenreGroup] by normalized genre name.
final genreGroupByKeyProvider = Provider.family<GenreGroup?, String>((
  ref,
  targetKey,
) {
  final genres = ref.watch(genreGroupsProvider);
  for (final candidate in genres) {
    if (candidate.name.trim().toLowerCase() == targetKey) return candidate;
  }
  return null;
});

/// Memoized sorted tracks + paths for `GenreDetailView`.
final sortedGenreTracksProvider =
    Provider.family<SortedTracksResult, DetailTrackSortKey>((ref, key) {
      final genre = ref.watch(genreGroupByKeyProvider(key.entityKey));
      if (genre == null) {
        return (tracks: const <Track>[], paths: const <String>[]);
      }
      final sorted = _sortTracksForDetail(
        genre.tracks,
        key.sortField,
        key.sortAscending,
      );
      final paths = sorted.map((t) => t.path).toList(growable: false);
      return (tracks: sorted, paths: paths);
    });
