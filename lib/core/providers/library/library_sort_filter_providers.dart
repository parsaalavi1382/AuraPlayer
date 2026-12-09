import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/library_groups.dart';
import '../../../models/player_state_model.dart';
import 'library_tracks_provider.dart';

/// Reactive sort field and direction for the Tracks tab.
final trackSortFieldProvider = Provider<TrackSortField>((ref) {
  return ref.watch(libraryProvider.select((s) => s.sortField));
});

final trackSortAscendingProvider = Provider<bool>((ref) {
  return ref.watch(libraryProvider.select((s) => s.sortAscending));
});

/// Track column sorting actions on [LibraryNotifier].
extension LibraryTrackSortActions on LibraryNotifier {
  void toggleSort(TrackSortField field) {
    final s = currentState;
    if (field == TrackSortField.title) {
      // Exact 1:1 port of python/ui/models/tracks_table_model.py `cycle_sort(COL_TITLE)`:
      // Title Asc -> Title Desc -> Artist Asc -> Artist Desc -> Title Asc
      if (s.sortField == TrackSortField.title) {
        if (s.sortAscending) {
          updateLibraryState(s.copyWith(sortAscending: false));
        } else {
          updateLibraryState(
            s.copyWith(
              sortField: TrackSortField.artist,
              sortAscending: true,
            ),
          );
        }
      } else if (s.sortField == TrackSortField.artist) {
        if (s.sortAscending) {
          updateLibraryState(s.copyWith(sortAscending: false));
        } else {
          updateLibraryState(
            s.copyWith(
              sortField: TrackSortField.title,
              sortAscending: true,
            ),
          );
        }
      } else {
        updateLibraryState(
          s.copyWith(
            sortField: TrackSortField.title,
            sortAscending: true,
          ),
        );
      }
      return;
    }

    if (s.sortField == field) {
      updateLibraryState(s.copyWith(sortAscending: !s.sortAscending));
    } else {
      updateLibraryState(s.copyWith(sortField: field, sortAscending: true));
    }
  }

  void setSort(TrackSortField field, bool ascending) {
    updateLibraryState(
      currentState.copyWith(sortField: field, sortAscending: ascending),
    );
  }
}

/// Case-insensitive string comparator shared by library sort routines.
int compareLibraryStrings(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

/// Extracts the first 4-digit year from [raw], or returns `-1` if absent.
int parseLibraryReleaseYear(String raw) {
  final match = RegExp(r'\d{4}').firstMatch(raw);
  return match != null ? (int.tryParse(match.group(0)!) ?? -1) : -1;
}

/// Sorts [albums] in-place by [sortField] and [sortAscending].
void sortAlbumGroups(
  List<AlbumGroup> albums, {
  required AlbumSortField sortField,
  required bool sortAscending,
}) {
  albums.sort((a, b) {
    final cmp = switch (sortField) {
      AlbumSortField.title => compareLibraryStrings(a.albumName, b.albumName),
      AlbumSortField.artist => compareLibraryStrings(
          a.albumArtists.join(', '),
          b.albumArtists.join(', '),
        ),
      AlbumSortField.releaseDate => () {
          final ya = parseLibraryReleaseYear(a.year);
          final yb = parseLibraryReleaseYear(b.year);
          if (ya < 0 && yb < 0) {
            return compareLibraryStrings(a.albumName, b.albumName);
          }
          if (ya < 0) return 1;
          if (yb < 0) return -1;
          final c = ya.compareTo(yb);
          return c != 0 ? c : compareLibraryStrings(a.albumName, b.albumName);
        }(),
      AlbumSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareLibraryStrings(a.albumName, b.albumName);
    return sortAscending ? cmp : -cmp;
  });
}

/// Sorts [artists] in-place by [sortField] and [sortAscending].
void sortArtistGroups(
  List<ArtistGroup> artists, {
  required ArtistSortField sortField,
  required bool sortAscending,
}) {
  artists.sort((a, b) {
    final cmp = switch (sortField) {
      ArtistSortField.name => compareLibraryStrings(a.name, b.name),
      ArtistSortField.trackCount => a.trackCount.compareTo(b.trackCount),
      ArtistSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareLibraryStrings(a.name, b.name);
    return sortAscending ? cmp : -cmp;
  });
}

/// Sorts [genres] in-place by [sortField] and [sortAscending].
void sortGenreGroups(
  List<GenreGroup> genres, {
  required GenreSortField sortField,
  required bool sortAscending,
}) {
  genres.sort((a, b) {
    final cmp = switch (sortField) {
      GenreSortField.name => compareLibraryStrings(a.name, b.name),
      GenreSortField.trackCount => a.trackCount.compareTo(b.trackCount),
      GenreSortField.duration => a.totalDuration.compareTo(b.totalDuration),
    };
    if (cmp == 0) return compareLibraryStrings(a.name, b.name);
    return sortAscending ? cmp : -cmp;
  });
}
