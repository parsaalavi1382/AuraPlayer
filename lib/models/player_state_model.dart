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

/// User-configurable application settings.
class AppSettings {
  final List<String> musicFolders;
  final List<String> artistSeparators;
  final List<String> disabledSeparators;
  final String theme;

  const AppSettings({
    this.musicFolders = const [],
    this.artistSeparators = kDefaultArtistSeparators,
    this.disabledSeparators = const [],
    this.theme = 'dark',
  });

  /// Returns all configured separators minus disabled ones, preserving order.
  List<String> get activeSeparators => artistSeparators
      .where((sep) => !disabledSeparators.contains(sep))
      .toList();

  AppSettings copyWith({
    List<String>? musicFolders,
    List<String>? artistSeparators,
    List<String>? disabledSeparators,
    String? theme,
  }) {
    return AppSettings(
      musicFolders: musicFolders ?? this.musicFolders,
      artistSeparators: artistSeparators ?? this.artistSeparators,
      disabledSeparators: disabledSeparators ?? this.disabledSeparators,
      theme: theme ?? this.theme,
    );
  }
}
