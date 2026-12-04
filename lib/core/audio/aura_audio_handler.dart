import 'dart:io';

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
  PlaybackController? _controller;

  void attachController(PlaybackController controller) {
    _controller = controller;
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
        controls: [
          MediaControl.skipToPrevious,
          if (isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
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
        },
        androidCompactActionIndices: const [0, 1, 2],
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
  static Future<AuraAudioHandler?> initIfSupported() async {
    try {
      return await AudioService.init(
        builder: AuraAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.example.auraplayer.channel.audio',
          androidNotificationChannelName: 'AuraPlayer Playback',
          androidNotificationChannelDescription:
              'Music playback controls and active track information',
          androidNotificationIcon: 'mipmap/ic_launcher',
          androidNotificationClickStartsActivity: true,
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
