import 'dart:async';

import '../../models/track.dart';

/// Hardware / OS media transport button commands.
enum OsMediaCommand {
  play,
  pause,
  next,
  previous,
  stop,
}

/// Native platform abstraction for OS-level media transport controls.
///
/// AuraPlayer targets the 5 native platforms (Android, iOS, Windows, macOS,
/// and Linux) where `audio_service` (plus `audio_service_win` on Windows)
/// handles OS media sessions directly through `AuraAudioHandler`.
abstract class OsMediaControls {
  Stream<OsMediaCommand> get commands;

  Future<void> initialize();
  Future<void> updateTrack(Track? track);
  Future<void> updatePlaybackStatus({
    required bool isPlaying,
    bool isStopped = false,
  });
  Future<void> updateTimeline({
    required Duration position,
    required Duration duration,
  });
  Future<void> dispose();
}

/// Default no-op implementation used when `audio_service` (`AuraAudioHandler`)
/// owns OS media transport controls directly across all 5 native platforms.
class NoopOsMediaControls implements OsMediaControls {
  final StreamController<OsMediaCommand> _controller =
      StreamController<OsMediaCommand>.broadcast();

  @override
  Stream<OsMediaCommand> get commands => _controller.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> updateTrack(Track? track) async {}

  @override
  Future<void> updatePlaybackStatus({
    required bool isPlaying,
    bool isStopped = false,
  }) async {}

  @override
  Future<void> updateTimeline({
    required Duration position,
    required Duration duration,
  }) async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Creates the native [OsMediaControls] instance.
OsMediaControls createOsMediaControls() => NoopOsMediaControls();
