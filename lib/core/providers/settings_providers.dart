import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/player_state_model.dart';
import '../metadata/metadata_scanner.dart';
import 'library_providers.dart';

/// Persisted user application settings (theme, folders, separators, tab views & widths).
final appSettingsProvider = Provider<AppSettings>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings));
});

/// Configured music folders.
final musicFoldersProvider = Provider<List<String>>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.musicFolders));
});

/// Persistent view modes for Albums, Artists, and Genres tabs.
final albumViewModeProvider = Provider<AlbumViewMode>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.albumViewMode));
});

final artistViewModeProvider = Provider<ArtistViewMode>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.artistViewMode));
});

final genreViewModeProvider = Provider<GenreViewMode>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.genreViewMode));
});

/// Persisted Desktop side panel width (default `320.0`, clamped `280.0..480.0`).
final sidePanelWidthProvider = Provider<double>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.sidePanelWidth));
});

/// Persisted Desktop Exclusive / Bit-Perfect audio output mode (default `false`).
final exclusiveAudioModeProvider = Provider<bool>((ref) {
  return ref.watch(libraryProvider.select((s) => s.settings.exclusiveAudioMode));
});

/// Persisted preference mutations on [LibraryNotifier] (theme, artist
/// separators, tab view modes, sort fields, and desktop column widths).
extension LibrarySettingsPreferences on LibraryNotifier {
  Future<void> setTheme(String themeKey) {
    final updated = currentState.settings.copyWith(theme: themeKey);
    return persistSettings(updated);
  }

  /// Saves staged artist separator changes, re-splits artists, and triggers
  /// a full metadata rescan when folders are configured.
  Future<ScanSummary?> applyArtistSeparators({
    required List<String> separators,
    required List<String> disabled,
  }) async {
    final cleanList = separators.where((s) => s.trim().isNotEmpty).toList();
    if (cleanList.isEmpty) return null;
    final cleanDisabled = disabled.where(cleanList.contains).toList();
    final updated = currentState.settings.copyWith(
      artistSeparators: cleanList,
      disabledSeparators: cleanDisabled,
    );
    await persistSettings(updated);
    await reparseArtistsAfterSeparatorChange(rescanFromDisk: false);
    if (currentState.settings.musicFolders.isNotEmpty) {
      return fullRescanAllFolders();
    }
    return null;
  }

  /// Toggles multi-genre splitting and immediately refreshes derived genre groups.
  Future<void> setMultiGenreEnabled(bool enabled) {
    final updated = currentState.settings.copyWith(multiGenreEnabled: enabled);
    return persistSettings(updated);
  }

  /// Saves staged genre separator changes and immediately refreshes derived
  /// genre groups and track genre chips.
  Future<void> applyGenreSeparators({
    required List<String> separators,
    required List<String> disabled,
  }) async {
    final cleanList = separators.where((s) => s.trim().isNotEmpty).toList();
    if (cleanList.isEmpty) return;
    final cleanDisabled = disabled.where(cleanList.contains).toList();
    final updated = currentState.settings.copyWith(
      genreSeparators: cleanList,
      disabledGenreSeparators: cleanDisabled,
    );
    await persistSettings(updated);
  }

  Future<void> toggleArtistSeparator(String separator) async {
    final disabled = List<String>.of(currentState.settings.disabledSeparators);
    final wasDisabled = disabled.contains(separator);
    if (wasDisabled) {
      disabled.remove(separator);
    } else {
      disabled.add(separator);
    }
    final updated =
        currentState.settings.copyWith(disabledSeparators: disabled);
    await persistSettings(updated);
    await reparseArtistsAfterSeparatorChange(
      rescanFromDisk: !wasDisabled,
    );
  }

  Future<void> addArtistSeparator(String separator) async {
    if (separator.trim().isEmpty ||
        currentState.settings.artistSeparators.contains(separator)) {
      return;
    }
    final updated = currentState.settings.copyWith(
      artistSeparators: [
        ...currentState.settings.artistSeparators,
        separator,
      ],
    );
    await persistSettings(updated);
    await reparseArtistsAfterSeparatorChange(rescanFromDisk: false);
  }

  Future<void> removeArtistSeparator(String separator) async {
    if (currentState.settings.artistSeparators.length <= 1) return;
    final nextList = currentState.settings.artistSeparators
        .where((s) => s != separator)
        .toList();
    if (nextList.isEmpty) return;
    final nextDisabled = currentState.settings.disabledSeparators
        .where((s) => s != separator)
        .toList();
    final updated = currentState.settings.copyWith(
      artistSeparators: nextList,
      disabledSeparators: nextDisabled,
    );
    await persistSettings(updated);
    await reparseArtistsAfterSeparatorChange(rescanFromDisk: true);
  }

  Future<void> setAlbumViewMode(AlbumViewMode mode) async {
    if (currentState.settings.albumViewMode == mode) return;
    await persistSettings(currentState.settings.copyWith(albumViewMode: mode));
  }

  Future<void> toggleAlbumViewMode() {
    final nextMode = currentState.settings.albumViewMode == AlbumViewMode.grid
        ? AlbumViewMode.list
        : AlbumViewMode.grid;
    return setAlbumViewMode(nextMode);
  }

  Future<void> setAlbumSort(AlbumSortField field, bool ascending) async {
    if (currentState.settings.albumSortField == field &&
        currentState.settings.albumSortAscending == ascending) {
      return;
    }
    await persistSettings(
      currentState.settings.copyWith(
        albumSortField: field,
        albumSortAscending: ascending,
      ),
    );
  }

  /// Desktop Albums List table column sort:
  /// - Title/Artist column cycles 4-way (`Album Name ↑` -> `Album Name ↓` -> `Artist ↑` -> `Artist ↓`)
  /// - Release Date / Duration toggle ascending/descending.
  Future<void> toggleAlbumColumnSort(AlbumSortField field) {
    final curField = currentState.settings.albumSortField;
    final curAsc = currentState.settings.albumSortAscending;
    if (field == AlbumSortField.title) {
      if (curField == AlbumSortField.title) {
        if (curAsc) {
          return setAlbumSort(AlbumSortField.title, false);
        }
        return setAlbumSort(AlbumSortField.artist, true);
      } else if (curField == AlbumSortField.artist) {
        if (curAsc) {
          return setAlbumSort(AlbumSortField.artist, false);
        }
        return setAlbumSort(AlbumSortField.title, true);
      }
      return setAlbumSort(AlbumSortField.title, true);
    }
    if (curField == field) {
      return setAlbumSort(field, !curAsc);
    }
    return setAlbumSort(field, true);
  }

  Future<void> setAlbumColumnWidths(
    double releaseDateWidth,
    double durationWidth,
  ) {
    return persistSettings(
      currentState.settings.copyWith(
        albumReleaseDateColWidth: releaseDateWidth.clamp(88.0, 240.0),
        albumDurationColWidth: durationWidth.clamp(64.0, 180.0),
      ),
    );
  }

  Future<void> setArtistViewMode(ArtistViewMode mode) async {
    if (currentState.settings.artistViewMode == mode) return;
    await persistSettings(currentState.settings.copyWith(artistViewMode: mode));
  }

  Future<void> toggleArtistViewMode() {
    final nextMode = currentState.settings.artistViewMode == ArtistViewMode.grid
        ? ArtistViewMode.list
        : ArtistViewMode.grid;
    return setArtistViewMode(nextMode);
  }

  Future<void> setArtistSort(ArtistSortField field, bool ascending) async {
    if (currentState.settings.artistSortField == field &&
        currentState.settings.artistSortAscending == ascending) {
      return;
    }
    await persistSettings(
      currentState.settings.copyWith(
        artistSortField: field,
        artistSortAscending: ascending,
      ),
    );
  }

  Future<void> toggleArtistColumnSort(ArtistSortField field) {
    final curField = currentState.settings.artistSortField;
    final curAsc = currentState.settings.artistSortAscending;
    if (curField == field) {
      return setArtistSort(field, !curAsc);
    }
    return setArtistSort(field, true);
  }

  Future<void> setArtistColumnWidths(
    double trackCountWidth,
    double durationWidth,
  ) {
    return persistSettings(
      currentState.settings.copyWith(
        artistTrackCountColWidth: trackCountWidth.clamp(88.0, 240.0),
        artistDurationColWidth: durationWidth.clamp(64.0, 180.0),
      ),
    );
  }

  Future<void> setGenreViewMode(GenreViewMode mode) async {
    if (currentState.settings.genreViewMode == mode) return;
    await persistSettings(currentState.settings.copyWith(genreViewMode: mode));
  }

  Future<void> toggleGenreViewMode() {
    final nextMode = currentState.settings.genreViewMode == GenreViewMode.grid
        ? GenreViewMode.list
        : GenreViewMode.grid;
    return setGenreViewMode(nextMode);
  }

  Future<void> setGenreSort(GenreSortField field, bool ascending) async {
    if (currentState.settings.genreSortField == field &&
        currentState.settings.genreSortAscending == ascending) {
      return;
    }
    await persistSettings(
      currentState.settings.copyWith(
        genreSortField: field,
        genreSortAscending: ascending,
      ),
    );
  }

  Future<void> toggleGenreColumnSort(GenreSortField field) {
    final curField = currentState.settings.genreSortField;
    final curAsc = currentState.settings.genreSortAscending;
    if (curField == field) {
      return setGenreSort(field, !curAsc);
    }
    return setGenreSort(field, true);
  }

  Future<void> setGenreColumnWidths(
    double trackCountWidth,
    double durationWidth,
  ) {
    return persistSettings(
      currentState.settings.copyWith(
        genreTrackCountColWidth: trackCountWidth.clamp(88.0, 240.0),
        genreDurationColWidth: durationWidth.clamp(64.0, 180.0),
      ),
    );
  }

  Future<void> setPlaylistSort(PlaylistSortField field, bool ascending) async {
    if (currentState.settings.playlistSortField == field &&
        currentState.settings.playlistSortAscending == ascending) {
      return;
    }
    await persistSettings(
      currentState.settings.copyWith(
        playlistSortField: field,
        playlistSortAscending: ascending,
      ),
    );
  }

  Future<void> setPlaylistDetailSort(
    String playlistId,
    PlaylistDetailSortField field,
    bool ascending,
  ) async {
    final nextConfig = PlaylistDetailSortConfig(
      field: field,
      ascending: ascending,
    );
    final current = currentState.settings.playlistDetailSorts[playlistId] ??
        const PlaylistDetailSortConfig();
    if (current == nextConfig) return;
    final updatedMap = Map<String, PlaylistDetailSortConfig>.of(
      currentState.settings.playlistDetailSorts,
    )..[playlistId] = nextConfig;
    await persistSettings(
      currentState.settings.copyWith(
        playlistDetailSorts: Map.unmodifiable(updatedMap),
      ),
    );
  }

  Future<void> setSidePanelWidth(double width) {
    final clamped = width.clamp(kMinSidePanelWidth, kMaxSidePanelWidth);
    if ((currentState.settings.sidePanelWidth - clamped).abs() < 0.5) {
      return Future<void>.value();
    }
    return persistSettings(
      currentState.settings.copyWith(sidePanelWidth: clamped),
    );
  }

  Future<void> setExclusiveAudioMode(bool enabled) async {
    if (currentState.settings.exclusiveAudioMode == enabled) return;
    await persistSettings(
      currentState.settings.copyWith(exclusiveAudioMode: enabled),
    );
  }
}
