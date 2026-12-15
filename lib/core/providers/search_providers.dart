import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/track.dart';
import 'library_providers.dart';

/// Reactive current library search query.
final searchQueryProvider = Provider<String>((ref) {
  return ref.watch(libraryProvider.select((s) => s.searchQuery));
});

/// Search query actions on [LibraryNotifier].
extension LibrarySearchActions on LibraryNotifier {
  void setSearchQuery(String query) {
    updateLibraryState(currentState.copyWith(searchQuery: query));
  }
}

/// Filtered and sorted track list matching search query and column sort state.
final filteredTracksProvider = Provider<List<Track>>((ref) {
  final (tracks, rawQuery, sortField, sortAscending) = ref.watch(
    libraryProvider.select(
      (s) => (s.tracks, s.searchQuery, s.sortField, s.sortAscending),
    ),
  );
  final query = rawQuery.trim().toLowerCase();

  final list = query.isEmpty
      ? List<Track>.of(tracks)
      : tracks.where((t) {
          return t.title.toLowerCase().contains(query) ||
              t.album.toLowerCase().contains(query) ||
              t.genre.toLowerCase().contains(query) ||
              t.artists.any((a) => a.toLowerCase().contains(query));
        }).toList();

  int compareStrings(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  list.sort((a, b) {
    final cmp = switch (sortField) {
      TrackSortField.title => compareStrings(a.title, b.title),
      TrackSortField.artist =>
        compareStrings(a.artistsDisplay, b.artistsDisplay),
      TrackSortField.album => compareStrings(a.album, b.album),
      TrackSortField.genre => compareStrings(a.genre, b.genre),
      TrackSortField.duration => a.duration.compareTo(b.duration),
    };
    if (cmp == 0) return compareStrings(a.title, b.title);
    return sortAscending ? cmp : -cmp;
  });

  return list;
});

