import 'dart:io';
import 'dart:ui' show Color;

import 'package:audio_service/audio_service.dart';
import 'package:path/path.dart' as p;

import '../../models/player_state_model.dart';
import '../../models/track.dart';
import 'playback_controller.dart';

/// Bridges OS media notifications and lock-screen / system controls
/// (`audio_service`) to [PlaybackController] across Android, iOS, Windows
/// (`audio_service_win`), macOS (Now Playing), and Linux (MPRIS).
class AuraAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  static const String kActionToggleShuffle = 'toggle_shuffle';
  static const String kActionCycleRepeat = 'cycle_repeat';

  PlaybackController? _controller;
  Color? _notificationColor;

  Color? get notificationColor => _notificationColor;

  void attachController(PlaybackController controller) {
    _controller = controller;
  }

  /// Tracks the active theme accent color (used at init for
  /// `AudioServiceConfig.notificationColor` and kept in sync on theme changes).
  void updateNotificationColor(Color color) {
    _notificationColor = color;
  }

  /// Builds the 5-button Android MediaStyle control list in exact order:
  /// `[0: Shuffle, 1: Previous, 2: Play/Pause, 3: Next, 4: Repeat]`.
  static List<MediaControl> buildControls({
    required bool isPlaying,
    required bool shuffleEnabled,
    required AuraRepeatMode repeatMode,
  }) {
    final repeatIcon = switch (repeatMode) {
      AuraRepeatMode.off => 'drawable/ic_repeat_off',
      AuraRepeatMode.all => 'drawable/ic_repeat_all',
      AuraRepeatMode.one => 'drawable/ic_repeat_one',
    };
    final repeatLabel = switch (repeatMode) {
      AuraRepeatMode.off => 'Repeat Off',
      AuraRepeatMode.all => 'Repeat All',
      AuraRepeatMode.one => 'Repeat One',
    };
    return [
      MediaControl.custom(
        androidIcon: shuffleEnabled
            ? 'drawable/ic_shuffle_on'
            : 'drawable/ic_shuffle_off',
        label: shuffleEnabled ? 'Shuffle On' : 'Shuffle Off',
        name: kActionToggleShuffle,
      ),
      MediaControl.skipToPrevious,
      if (isPlaying) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
      MediaControl.custom(
        androidIcon: repeatIcon,
        label: repeatLabel,
        name: kActionCycleRepeat,
      ),
    ];
  }

  /// Resolves a verified `file://` [Uri] for local album artwork so Android
  /// MediaStyle notifications, iOS/macOS Now Playing, Windows SMTC, and Linux
  /// MPRIS render cover art cleanly without throwing on relative/missing paths.
  static Uri? buildValidArtUri(String? artworkPath) {
    if (artworkPath == null || artworkPath.trim().isEmpty) return null;
    try {
      final file = File(artworkPath);
      final absPath = p.normalize(file.absolute.path);
      if (!File(absPath).existsSync()) return null;
      return Uri.file(absPath);
    } catch (_) {
      return null;
    }
  }

  static MediaItem trackToMediaItem(
    Track track, {
    Duration? durationOverride,
  }) {
    final resolvedDuration = (durationOverride != null &&
            durationOverride > Duration.zero)
        ? durationOverride
        : (track.duration > 0
            ? Duration(milliseconds: (track.duration * 1000).round())
            : null);

    return MediaItem(
      id: track.path,
      title: track.title,
      artist: track.artistsDisplay,
      album: track.album,
      duration: resolvedDuration,
      artUri: buildValidArtUri(track.artworkPath),
      displayTitle: track.title,
      displaySubtitle: track.artistsDisplay,
      displayDescription: track.album,
    );
  }

  void syncMediaItem(Track? track, {Duration? durationOverride}) {
    if (track == null) {
      mediaItem.add(null);
      return;
    }
    mediaItem.add(
      trackToMediaItem(track, durationOverride: durationOverride),
    );
  }

  void syncQueue(List<Track> tracks) {
    queue.add(tracks.map(trackToMediaItem).toList());
  }

  void syncPlaybackState({
    required bool isPlaying,
    required Duration position,
    required bool hasQueue,
    Duration bufferedPosition = Duration.zero,
    int? queueIndex,
    AudioProcessingState? processingState,
    AuraRepeatMode repeatMode = AuraRepeatMode.off,
    bool shuffleEnabled = false,
  }) {
    final resolvedProcessingState = processingState ??
        (hasQueue ? AudioProcessingState.ready : AudioProcessingState.idle);

    final mappedRepeat = switch (repeatMode) {
      AuraRepeatMode.off => AudioServiceRepeatMode.none,
      AuraRepeatMode.one => AudioServiceRepeatMode.one,
      AuraRepeatMode.all => AudioServiceRepeatMode.all,
    };

    playbackState.add(
      PlaybackState(
        controls: buildControls(
          isPlaying: isPlaying,
          shuffleEnabled: shuffleEnabled,
          repeatMode: repeatMode,
        ),
        systemActions: const {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.stop,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setShuffleMode,
          MediaAction.setRepeatMode,
        },
        androidCompactActionIndices: const [1, 2, 3],
        processingState: resolvedProcessingState,
        playing: isPlaying,
        updatePosition: position,
        bufferedPosition: bufferedPosition,
        speed: isPlaying ? 1.0 : 0.0,
        queueIndex: (queueIndex != null && queueIndex >= 0) ? queueIndex : null,
        repeatMode: mappedRepeat,
        shuffleMode: shuffleEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  @override
  Future<void> play() async => _controller?.play();

  @override
  Future<void> pause() async => _controller?.pause();

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case kActionToggleShuffle:
        await _controller?.toggleShuffle();
        return null;
      case kActionCycleRepeat:
        await _controller?.cycleRepeatMode();
        return null;
      default:
        return super.customAction(name, extras);
    }
  }

  @override
  Future<void> stop() async {
    await _controller?.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async =>
      _controller?.seek(position.inMilliseconds / 1000.0);

  @override
  Future<void> skipToNext() async => _controller?.nextTrack();

  @override
  Future<void> skipToPrevious() async => _controller?.previousTrack();

  @override
  Future<void> skipToQueueItem(int index) async =>
      _controller?.playQueueIndex(index);

  @override
  Future<void> fastForward() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    await ctrl.seek(ctrl.state.positionSeconds + 10.0);
  }

  @override
  Future<void> rewind() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    await ctrl.seek(ctrl.state.positionSeconds - 10.0);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mapped = switch (repeatMode) {
      AudioServiceRepeatMode.one => AuraRepeatMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group =>
        AuraRepeatMode.all,
      AudioServiceRepeatMode.none => AuraRepeatMode.off,
    };
    await _controller?.setRepeatMode(mapped);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enable = shuffleMode != AudioServiceShuffleMode.none;
    await _controller?.setShuffleEnabled(enable);
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!playbackState.value.playing) {
      await stop();
    }
  }

  /// Safely initializes `AudioService` across all 5 target platforms
  /// (Android, iOS, Windows via `audio_service_win`, macOS, and Linux MPRIS).
  static Future<AuraAudioHandler?> initIfSupported({
    Color? notificationColor,
  }) async {
    try {
      final handler = await AudioService.init(
        builder: AuraAudioHandler.new,
        config: AudioServiceConfig(
          androidNotificationChannelId:
              'io.github.parsaalavi1382.auraplayer.channel.audio',
          androidNotificationChannelName: 'AuraPlayer Playback',
          androidNotificationChannelDescription:
              'Music playback controls and active track information',
          androidNotificationIcon: 'drawable/ic_notification',
          notificationColor: notificationColor,
          androidNotificationClickStartsActivity: true,
          androidResumeOnClick: false,
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
      if (notificationColor != null) {
        handler.updateNotificationColor(notificationColor);
      }
      return handler;
    } catch (_) {
      return null;
    }
  }
}
