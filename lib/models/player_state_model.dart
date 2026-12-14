/// Repeat modes matching `PlayerState.repeat_mode` in `python/core/models.py`.
enum AuraRepeatMode {
  off('off'),
  all('all'),
  one('one');

  final String storageKey;
  const AuraRepeatMode(this.storageKey);

  AuraRepeatMode get next {
    switch (this) {
      case AuraRepeatMode.off:
        return AuraRepeatMode.all;
      case AuraRepeatMode.all:
        return AuraRepeatMode.one;
      case AuraRepeatMode.one:
        return AuraRepeatMode.off;
    }
  }

  static AuraRepeatMode fromStorage(String? raw) {
    for (final mode in AuraRepeatMode.values) {
      if (mode.storageKey == raw) return mode;
    }
    return AuraRepeatMode.off;
  }
}

/// Persisted playback session state restored across app launches.
class SavedPlayerState {
  final String? currentTrackPath;
  final double positionSeconds;
  final List<String> queue;
  final List<String> originalQueue;
  final int queueIndex;
  final AuraRepeatMode repeatMode;
  final bool shuffle;
  final double volume;
  final String audioOutputDevice;

  const SavedPlayerState({
    this.currentTrackPath,
    this.positionSeconds = 0.0,
    this.queue = const [],
    this.originalQueue = const [],
    this.queueIndex = -1,
    this.repeatMode = AuraRepeatMode.off,
    this.shuffle = false,
    this.volume = 0.7,
    this.audioOutputDevice = 'auto',
  });

  SavedPlayerState copyWith({
    String? Function()? currentTrackPath,
    double? positionSeconds,
    List<String>? queue,
    List<String>? originalQueue,
    int? queueIndex,
    AuraRepeatMode? repeatMode,
    bool? shuffle,
    double? volume,
    String? audioOutputDevice,
  }) {
    return SavedPlayerState(
      currentTrackPath: currentTrackPath != null
          ? currentTrackPath()
          : this.currentTrackPath,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      queue: queue ?? this.queue,
      originalQueue: originalQueue ?? this.originalQueue,
      queueIndex: queueIndex ?? this.queueIndex,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffle: shuffle ?? this.shuffle,
      volume: volume ?? this.volume,
      audioOutputDevice: audioOutputDevice ?? this.audioOutputDevice,
    );
  }
}

/// Default separators from `python/core/models.py`.
const List<String> kDefaultArtistSeparators = [
  ',',
  '&',
  '/',
  'feat.',
  ';',
];

/// Default genre separators (`;` and `,` enabled by default; `/` and `&`
/// included as toggleable presets).
const List<String> kDefaultGenreSeparators = [
  ';',
  ',',
  '/',
  '&',
];

const List<String> kDefaultDisabledGenreSeparators = [
  '/',
  '&',
];

/// Sort fields supported by the Albums library tab.
enum AlbumSortField {
  title,
  artist,
  releaseDate,
  duration;

  static AlbumSortField fromName(String? raw) {
    return switch (raw) {
      'artist' => AlbumSortField.artist,
      'releaseDate' => AlbumSortField.releaseDate,
      'duration' => AlbumSortField.duration,
      _ => AlbumSortField.title,
    };
  }
}

/// View modes supported by the Albums library tab.
enum AlbumViewMode {
  grid,
  list;

  static AlbumViewMode fromName(String? raw) {
    return raw == 'list' ? AlbumViewMode.list : AlbumViewMode.grid;
  }
}

/// Sort fields supported by the Artists library tab.
enum ArtistSortField {
  name,
  trackCount,
  duration;

  static ArtistSortField fromName(String? raw) {
    return switch (raw) {
      'trackCount' => ArtistSortField.trackCount,
      'duration' => ArtistSortField.duration,
      _ => ArtistSortField.name,
    };
  }
}

/// View modes supported by the Artists library tab.
enum ArtistViewMode {
  grid,
  list;

  static ArtistViewMode fromName(String? raw) {
    return raw == 'list' ? ArtistViewMode.list : ArtistViewMode.grid;
  }
}

/// Sort fields supported by the Genres library tab.
enum GenreSortField {
  name,
  trackCount,
  duration;

  static GenreSortField fromName(String? raw) {
    return switch (raw) {
      'trackCount' => GenreSortField.trackCount,
      'duration' => GenreSortField.duration,
      _ => GenreSortField.name,
    };
  }
}

/// View modes supported by the Genres library tab.
enum GenreViewMode {
  grid,
  list;

  static GenreViewMode fromName(String? raw) {
    return raw == 'list' ? GenreViewMode.list : GenreViewMode.grid;
  }
}

/// Sort fields supported by the Custom Playlists section.
enum PlaylistSortField {
  name,
  recentlyCreated,
  trackCount;

  static PlaylistSortField fromName(String? raw) {
    return switch (raw) {
      'recentlyCreated' => PlaylistSortField.recentlyCreated,
      'trackCount' => PlaylistSortField.trackCount,
      _ => PlaylistSortField.name,
    };
  }
}

/// Sort fields supported inside a Playlist Detail view (Favorites & Custom).
enum PlaylistDetailSortField {
  custom,
  title,
  artist,
  album,
  genre,
  duration;

  static PlaylistDetailSortField fromName(String? raw) {
    return switch (raw) {
      'title' => PlaylistDetailSortField.title,
      'artist' => PlaylistDetailSortField.artist,
      'album' => PlaylistDetailSortField.album,
      'genre' => PlaylistDetailSortField.genre,
      'duration' => PlaylistDetailSortField.duration,
      _ => PlaylistDetailSortField.custom,
    };
  }
}

/// Persisted sort preference for an individual playlist detail screen.
class PlaylistDetailSortConfig {
  final PlaylistDetailSortField field;
  final bool ascending;

  const PlaylistDetailSortConfig({
    this.field = PlaylistDetailSortField.custom,
    this.ascending = true,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistDetailSortConfig &&
          field == other.field &&
          ascending == other.ascending;

  @override
  int get hashCode => Object.hash(field, ascending);
}

/// Default, minimum, and maximum widths for the Desktop side panel.
const double kDefaultSidePanelWidth = 320.0;
const double kMinSidePanelWidth = 280.0;
const double kMaxSidePanelWidth = 480.0;

/// User-configurable application settings.
class AppSettings {
  final List<String> musicFolders;
  final List<String> artistSeparators;
  final List<String> disabledSeparators;
  final bool multiGenreEnabled;
  final List<String> genreSeparators;
  final List<String> disabledGenreSeparators;
  final String theme;
  final AlbumViewMode albumViewMode;
  final AlbumSortField albumSortField;
  final bool albumSortAscending;
  final double albumReleaseDateColWidth;
  final double albumDurationColWidth;
  final ArtistViewMode artistViewMode;
  final ArtistSortField artistSortField;
  final bool artistSortAscending;
  final double artistTrackCountColWidth;
  final double artistDurationColWidth;
  final GenreViewMode genreViewMode;
  final GenreSortField genreSortField;
  final bool genreSortAscending;
  final double genreTrackCountColWidth;
  final double genreDurationColWidth;
  final PlaylistSortField playlistSortField;
  final bool playlistSortAscending;
  final Map<String, PlaylistDetailSortConfig> playlistDetailSorts;
  final double sidePanelWidth;
  final bool exclusiveAudioMode;

  const AppSettings({
    this.musicFolders = const [],
    this.artistSeparators = kDefaultArtistSeparators,
    this.disabledSeparators = const [],
    this.multiGenreEnabled = true,
    this.genreSeparators = kDefaultGenreSeparators,
    this.disabledGenreSeparators = kDefaultDisabledGenreSeparators,
    this.theme = 'dark',
    this.albumViewMode = AlbumViewMode.grid,
    this.albumSortField = AlbumSortField.title,
    this.albumSortAscending = true,
    this.albumReleaseDateColWidth = 130.0,
    this.albumDurationColWidth = 96.0,
    this.artistViewMode = ArtistViewMode.grid,
    this.artistSortField = ArtistSortField.name,
    this.artistSortAscending = true,
    this.artistTrackCountColWidth = 120.0,
    this.artistDurationColWidth = 96.0,
    this.genreViewMode = GenreViewMode.grid,
    this.genreSortField = GenreSortField.name,
    this.genreSortAscending = true,
    this.genreTrackCountColWidth = 120.0,
    this.genreDurationColWidth = 96.0,
    this.playlistSortField = PlaylistSortField.name,
    this.playlistSortAscending = true,
    this.playlistDetailSorts = const {},
    this.sidePanelWidth = kDefaultSidePanelWidth,
    this.exclusiveAudioMode = false,
  });

  /// Returns all configured separators minus disabled ones, preserving order.
  List<String> get activeSeparators => artistSeparators
      .where((sep) => !disabledSeparators.contains(sep))
      .toList();

  /// Returns active genre separators (empty when [multiGenreEnabled] is false).
  List<String> get activeGenreSeparators => multiGenreEnabled
      ? genreSeparators
          .where((sep) => !disabledGenreSeparators.contains(sep))
          .toList()
      : const [];

  AppSettings copyWith({
    List<String>? musicFolders,
    List<String>? artistSeparators,
    List<String>? disabledSeparators,
    bool? multiGenreEnabled,
    List<String>? genreSeparators,
    List<String>? disabledGenreSeparators,
    String? theme,
    AlbumViewMode? albumViewMode,
    AlbumSortField? albumSortField,
    bool? albumSortAscending,
    double? albumReleaseDateColWidth,
    double? albumDurationColWidth,
    ArtistViewMode? artistViewMode,
    ArtistSortField? artistSortField,
    bool? artistSortAscending,
    double? artistTrackCountColWidth,
    double? artistDurationColWidth,
    GenreViewMode? genreViewMode,
    GenreSortField? genreSortField,
    bool? genreSortAscending,
    double? genreTrackCountColWidth,
    double? genreDurationColWidth,
    PlaylistSortField? playlistSortField,
    bool? playlistSortAscending,
    Map<String, PlaylistDetailSortConfig>? playlistDetailSorts,
    double? sidePanelWidth,
    bool? exclusiveAudioMode,
  }) {
    return AppSettings(
      musicFolders: musicFolders ?? this.musicFolders,
      artistSeparators: artistSeparators ?? this.artistSeparators,
      disabledSeparators: disabledSeparators ?? this.disabledSeparators,
      multiGenreEnabled: multiGenreEnabled ?? this.multiGenreEnabled,
      genreSeparators: genreSeparators ?? this.genreSeparators,
      disabledGenreSeparators:
          disabledGenreSeparators ?? this.disabledGenreSeparators,
      theme: theme ?? this.theme,
      albumViewMode: albumViewMode ?? this.albumViewMode,
      albumSortField: albumSortField ?? this.albumSortField,
      albumSortAscending: albumSortAscending ?? this.albumSortAscending,
      albumReleaseDateColWidth:
          albumReleaseDateColWidth ?? this.albumReleaseDateColWidth,
      albumDurationColWidth:
          albumDurationColWidth ?? this.albumDurationColWidth,
      artistViewMode: artistViewMode ?? this.artistViewMode,
      artistSortField: artistSortField ?? this.artistSortField,
      artistSortAscending: artistSortAscending ?? this.artistSortAscending,
      artistTrackCountColWidth:
          artistTrackCountColWidth ?? this.artistTrackCountColWidth,
      artistDurationColWidth:
          artistDurationColWidth ?? this.artistDurationColWidth,
      genreViewMode: genreViewMode ?? this.genreViewMode,
      genreSortField: genreSortField ?? this.genreSortField,
      genreSortAscending: genreSortAscending ?? this.genreSortAscending,
      genreTrackCountColWidth:
          genreTrackCountColWidth ?? this.genreTrackCountColWidth,
      genreDurationColWidth:
          genreDurationColWidth ?? this.genreDurationColWidth,
      playlistSortField: playlistSortField ?? this.playlistSortField,
      playlistSortAscending:
          playlistSortAscending ?? this.playlistSortAscending,
      playlistDetailSorts: playlistDetailSorts ?? this.playlistDetailSorts,
      sidePanelWidth: sidePanelWidth ?? this.sidePanelWidth,
      exclusiveAudioMode: exclusiveAudioMode ?? this.exclusiveAudioMode,
    );
  }
}
