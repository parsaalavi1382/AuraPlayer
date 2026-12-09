import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/library_groups.dart';
import '../../../models/playlist.dart';
import 'library_sort_filter_providers.dart';
import 'library_tracks_provider.dart';

/// Derived album groupings (`album::primaryArtist`), sorted by persistent
/// Albums tab sort field & direction.
final albumGroupsProvider = Provider<List<AlbumGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.albumSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.albumSortAscending));
  final albums = buildAlbumGroups(tracks);
  sortAlbumGroups(
    albums,
    sortField: sortField,
    sortAscending: sortAscending,
  );
  return albums;
});

/// Derived artist groupings across all collaborating artists, sorted by
/// persistent Artists tab sort field & direction.
final artistGroupsProvider = Provider<List<ArtistGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final activeSeparators =
      ref.watch(libraryProvider.select((s) => s.settings.activeSeparators));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.artistSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.artistSortAscending));
  final artists = buildArtistGroups(
    tracks,
    activeSeparators: activeSeparators,
  );
  sortArtistGroups(
    artists,
    sortField: sortField,
    sortAscending: sortAscending,
  );
  return artists;
});

/// Derived genre groupings, sorted by persistent Genres tab sort field & direction.
final genreGroupsProvider = Provider<List<GenreGroup>>((ref) {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final sortField =
      ref.watch(libraryProvider.select((s) => s.settings.genreSortField));
  final sortAscending =
      ref.watch(libraryProvider.select((s) => s.settings.genreSortAscending));
  final genres = buildGenreGroups(tracks);
  sortGenreGroups(
    genres,
    sortField: sortField,
    sortAscending: sortAscending,
  );
  return genres;
});

/// Derived playlists list from [libraryProvider].
final playlistsProvider = Provider<List<Playlist>>((ref) {
  return ref.watch(libraryProvider.select((s) => s.playlists));
});
