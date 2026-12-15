import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart' show AudioProcessingState;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path/path.dart' as p;

import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../database/app_database.dart';
import '../permissions/folder_picker_service.dart';
import '../utils/path_utils.dart';
import 'aura_audio_handler.dart';
import 'os_media_controls.dart';


part 'queue_manager.dart';
part 'missing_track_recovery.dart';
part 'session_persistence.dart';
part 'player_backend_bridge.dart';
part 'desktop_media_kit_bridge.dart';
part 'mobile_just_audio_bridge.dart';
part 'audio_output_routing.dart';
/// Threshold in seconds for smart rewind (`SMART_PREV_THRESHOLD_SECONDS` in
/// `python/core/playback_engine.py`): pressing Previous past 3s restarts the
/// current track; pressing before 3s jumps to the previous track.
const double kSmartPrevThresholdSeconds = 3.0;

/// Lightweight audio output device descriptor exposed to UI widgets.
class AudioOutputDeviceInfo {
  final String name;
  final String description;

  const AudioOutputDeviceInfo({
    required this.name,
    required this.description,
  });
}

/// Intent behind the most recent active-track change so UI cover transitions
/// animate in the true logical direction even on wrap-around (Repeat All).
enum TrackTransitionDirection { none, forward, backward }

/// Immutable snapshot of live playback state exposed to state consumers.
class PlaybackSnapshot {
  final String? currentTrackPath;
  final bool isPlaying;
  final double positionSeconds;
  final double durationSeconds;
  final List<String> queue;
  final int queueIndex;
  final AuraRepeatMode repeatMode;
  final bool shuffle;
  final double volume;
  final bool isMuted;
  final String audioOutputDevice;
  final List<AudioOutputDeviceInfo> availableAudioDevices;
  final String? errorMessage;
  final int errorId;
  final Set<String> unplayablePaths;
  final TrackTransitionDirection transitionDirection;
  final int transitionId;

  const PlaybackSnapshot({
    this.currentTrackPath,
    this.isPlaying = false,
    this.positionSeconds = 0.0,
    this.durationSeconds = 0.0,
    this.queue = const [],
    this.queueIndex = -1,
    this.repeatMode = AuraRepeatMode.off,
    this.shuffle = false,
    this.volume = 0.7,
    this.isMuted = false,
    this.audioOutputDevice = 'auto',
    this.availableAudioDevices = const [],
    this.errorMessage,
    this.errorId = 0,
    this.unplayablePaths = const {},
    this.transitionDirection = TrackTransitionDirection.none,
    this.transitionId = 0,
  });

  /// Returns `true` if [path] was recently confirmed corrupted or unplayable.
  bool isTrackUnplayable(String path) =>
      unplayablePaths.contains(normalizePathKey(path));

  PlaybackSnapshot copyWith({
    String? Function()? currentTrackPath,
    bool? isPlaying,
    double? positionSeconds,
    double? durationSeconds,
    List<String>? queue,
    int? queueIndex,
    AuraRepeatMode? repeatMode,
    bool? shuffle,
    double? volume,
    bool? isMuted,
    String? audioOutputDevice,
    List<AudioOutputDeviceInfo>? availableAudioDevices,
    String? Function()? errorMessage,
    int? errorId,
    Set<String>? unplayablePaths,
    TrackTransitionDirection? transitionDirection,
    int? transitionId,
  }) {
    return PlaybackSnapshot(
      currentTrackPath: currentTrackPath != null
          ? currentTrackPath()
          : this.currentTrackPath,
      isPlaying: isPlaying ?? this.isPlaying,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      queue: queue ?? this.queue,
      queueIndex: queueIndex ?? this.queueIndex,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffle: shuffle ?? this.shuffle,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      audioOutputDevice: audioOutputDevice ?? this.audioOutputDevice,
      availableAudioDevices:
          availableAudioDevices ?? this.availableAudioDevices,
      errorMessage:
          errorMessage != null ? errorMessage() : this.errorMessage,
      errorId: errorId ?? this.errorId,
      unplayablePaths: unplayablePaths ?? this.unplayablePaths,
      transitionDirection: transitionDirection ?? this.transitionDirection,
      transitionId: transitionId ?? this.transitionId,
    );
  }
}

/// Platform-safe, UI-independent audio playback & queue controller.
///
/// Ports `PlaybackEngine` (`python/core/playback_engine.py`) onto `just_audio`
/// gapless playlists, `audio_service`, and Windows `smtc_windows`.
class PlaybackController {
  late final AppDatabase _database;

  late final Track? Function(String path) _trackLookup;

  late final void Function(Track updatedTrack)? _onTrackStatsUpdated;

  late final bool _enableNativeAudio;

  AudioPlayer? _player;

  mk.Player? _mkPlayer;

  final OsMediaControls _osMediaControls;

  late final AuraAudioHandler? _audioHandler;

  final StreamController<PlaybackSnapshot> _stateController =
      StreamController<PlaybackSnapshot>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  Timer? _persistTimer;

  PlaybackSnapshot _snapshot = const PlaybackSnapshot();

  List<String> _originalQueue = <String>[];

  double _preMuteVolume = 0.7;

  String? _lastIncrementedPath;

  bool _isLoadingQueue = false;

  bool _isSyncingWindow = false;

  bool _windowSyncPending = false;

  int _windowSyncToken = 0;

  bool _initialized = false;

  int _playRequestId = 0;

  int? _mkPreQueuedIndex;

  String? _mkPreQueuedUri;

  DateTime? _lastPrevTapAt;

  bool _disposed = false;

  static const int _maxConsecutivePlaybackErrors = 3;

  bool _isRecoveringMissing = false;

  bool _isHandlingPlaybackError = false;

  int _consecutivePlaybackErrors = 0;

  bool _isDucked = false;

  bool _pausedByTransientInterruption = false;

  double? _preDuckVolume;

  bool get isDucked => _isDucked;

  Future<bool> Function(String path)? _fileExistsOverride;

  Future<void> Function(String trackPath, {required bool autoPlay})?
      _onBackendReloadForTest;

  Future<void> Function()? _onBackendStopForTest;

  PlaybackController({
    required AppDatabase database,
    required Track? Function(String path) trackLookup,
    void Function(Track updatedTrack)? onTrackStatsUpdated,
    void Function(String trackPath)? onMissingTrack,
    OsMediaControls? osMediaControls,
    AuraAudioHandler? audioHandler,
    bool enableNativeAudio = true,
    Future<bool> Function(String path)? fileExistsOverride,
    Future<void> Function(String trackPath, {required bool autoPlay})?
        onBackendReloadForTest,
    Future<void> Function()? onBackendStopForTest,
  }) : _osMediaControls = osMediaControls ?? createOsMediaControls() {
    _initFields(
      database: database,
      trackLookup: trackLookup,
      onTrackStatsUpdated: onTrackStatsUpdated,
      onMissingTrack: onMissingTrack,
      audioHandler: audioHandler,
      enableNativeAudio: enableNativeAudio,
      fileExistsOverride: fileExistsOverride,
      onBackendReloadForTest: onBackendReloadForTest,
      onBackendStopForTest: onBackendStopForTest,
    );
  }

  late final void Function(String trackPath)? _onMissingTrack;

  void _initFields({
    required AppDatabase database,
    required Track? Function(String path) trackLookup,
    required void Function(Track updatedTrack)? onTrackStatsUpdated,
    required void Function(String trackPath)? onMissingTrack,
    required AuraAudioHandler? audioHandler,
    required bool enableNativeAudio,
    Future<bool> Function(String path)? fileExistsOverride,
    Future<void> Function(String trackPath, {required bool autoPlay})?
        onBackendReloadForTest,
    Future<void> Function()? onBackendStopForTest,
  }) {
    _onMissingTrack = onMissingTrack;
    _database = database;
    _trackLookup = trackLookup;
    _onTrackStatsUpdated = onTrackStatsUpdated;
    _audioHandler = audioHandler;
    _enableNativeAudio = enableNativeAudio;
    _fileExistsOverride = fileExistsOverride;
    _onBackendReloadForTest = onBackendReloadForTest;
    _onBackendStopForTest = onBackendStopForTest;
  }

  Future<bool> _checkFileExists(String path) async {
    if (_fileExistsOverride != null) {
      return _fileExistsOverride!(path);
    }
    if (!_enableNativeAudio) return true;
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  PlaybackSnapshot get state => _snapshot;

  Stream<PlaybackSnapshot> get stream => _stateController.stream;

  static bool get _isDesktopPlatform =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Direct access to the underlying player's live position for smooth
  /// 60/120fps lyrics interpolation.
  Duration get livePlayerPosition =>
      _mkPlayer?.state.position ??
      _player?.position ??
      Duration(milliseconds: (_snapshot.positionSeconds * 1000).round());

  bool get isNativePlaying =>
      _mkPlayer?.state.playing ?? _player?.playing ?? _snapshot.isPlaying;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _audioHandler?.attachController(this);

    final saved = await _database.loadPlayerState();
    final savedSettings = await _database.loadSettings();
    if (_disposed || _snapshot.queue.isNotEmpty) return;
    _originalQueue = List<String>.of(saved.originalQueue);
    _preMuteVolume = saved.volume > 0 ? saved.volume : 0.7;

    _updateSnapshot(
      _snapshot.copyWith(
        currentTrackPath: () => saved.currentTrackPath,
        positionSeconds: saved.positionSeconds,
        queue: List<String>.of(saved.queue),
        queueIndex: saved.queueIndex,
        repeatMode: saved.repeatMode,
        shuffle: saved.shuffle,
        volume: saved.volume,
        isMuted: saved.volume == 0.0,
        audioOutputDevice: saved.audioOutputDevice,
      ),
    );

    if (!_enableNativeAudio) {
      await _restoreSavedSession(saved);
      return;
    }

    try {
      if (_isDesktopPlatform) {
        await _initDesktopMediaKit(
          saved,
          exclusiveAudioMode: savedSettings.exclusiveAudioMode,
        );
      } else {
        await _initMobileJustAudio(saved);
      }
      await _restoreSavedSession(saved);
      _persistTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) {
          if (_snapshot.isPlaying) {
            unawaited(_persistSession());
          }
        },
      );
    } catch (e) {
      _updateSnapshot(
        _snapshot.copyWith(errorMessage: () => 'Audio init error: $e'),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Transport & Queue Controls
  // ---------------------------------------------------------------------------

  /// Replaces the queue with deduplicated [trackPaths] and begins playback.
  Future<void> playAll(
    List<String> trackPaths, {
    bool shuffle = false,
    String? startTrackPath,
  }) async {
    if (startTrackPath != null && !await _checkFileExists(startTrackPath)) {
      await _recoverFromMissingPaths(
        [startTrackPath],
        wasPlayingOverride: true,
      );
      return;
    }

    final seen = <String>{};
    final deduped = <String>[];
    for (final path in trackPaths) {
      final track = _trackLookup(path);
      if (track != null && track.fileMissing) continue;
      if (seen.add(path)) {
        deduped.add(path);
      }
    }
    if (deduped.isEmpty) return;

    _originalQueue = List<String>.of(deduped);

    List<String> activeQueue;
    int startIndex;
    if (shuffle) {
      final pool = List<String>.of(deduped);
      final rng = Random();
      if (startTrackPath != null && pool.remove(startTrackPath)) {
        pool.shuffle(rng);
        activeQueue = [startTrackPath, ...pool];
        startIndex = 0;
      } else {
        pool.shuffle(rng);
        activeQueue = pool;
        startIndex = 0;
      }
    } else {
      activeQueue = List<String>.of(deduped);
      startIndex = startTrackPath != null
          ? max(0, activeQueue.indexOf(startTrackPath))
          : 0;
    }

    final initialPath = activeQueue[startIndex];
    final initialTrack = _trackLookup(initialPath);
    _consecutivePlaybackErrors = 0;
    final initialKey = normalizePathKey(initialPath);
    final updatedUnplayable = _snapshot.unplayablePaths.contains(initialKey)
        ? Set<String>.unmodifiable(
            Set<String>.of(_snapshot.unplayablePaths)..remove(initialKey),
          )
        : _snapshot.unplayablePaths;
    _updateSnapshot(
      _snapshot.copyWith(
        queue: activeQueue,
        queueIndex: startIndex,
        currentTrackPath: () => initialPath,
        shuffle: shuffle,
        positionSeconds: 0.0,
        durationSeconds: initialTrack?.duration ?? 0.0,
        errorMessage: () => null,
        unplayablePaths: updatedUnplayable,
      ),
    );

    if (_enableNativeAudio) {
      unawaited(FolderPickerService.requestNotificationPermission());
    }

    // Broadcast queue & mediaItem BEFORE starting playback so the Android
    // foreground notification displays title, artist, and album art immediately.
    _syncAudioHandlerQueue(activeQueue);
    _audioHandler?.syncMediaItem(initialTrack);
    await _osMediaControls.updateTrack(initialTrack);

    await _loadPlayerQueue(
      activeQueue,
      initialIndex: startIndex,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
    _syncAudioHandler();
    await _persistSession();
  }

  Future<void> play() async {
    final activePath = _snapshot.currentTrackPath;
    if (activePath != null && !await _checkFileExists(activePath)) {
      await _recoverFromMissingPaths(
        [activePath],
        wasPlayingOverride: true,
      );
      return;
    }
    if (_enableNativeAudio) {
      unawaited(FolderPickerService.requestNotificationPermission());
    }
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      if (_snapshot.queue.isEmpty) return;
      final current = _snapshot.currentTrackPath != null
          ? _trackLookup(_snapshot.currentTrackPath!)
          : null;
      if (current != null) {
        _audioHandler?.syncMediaItem(current);
      }
      unawaited(mkPlayer.play());
      _syncAudioHandler();
      return;
    }
    final player = _player;
    if (player == null) {
      if (_snapshot.queue.isNotEmpty) {
        _updateSnapshot(_snapshot.copyWith(isPlaying: true));
      }
      return;
    }
    if (_snapshot.queue.isEmpty) return;
    final current = _snapshot.currentTrackPath != null
        ? _trackLookup(_snapshot.currentTrackPath!)
        : null;
    if (current != null) {
      _audioHandler?.syncMediaItem(current);
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero, index: 0);
    }
    _pausedByTransientInterruption = false;
    unawaited(AudioSession.instance.then((s) => s.setActive(true)));
    unawaited(player.play());
    _syncAudioHandler();
  }

  Future<void> pause({bool fromTransientInterruption = false}) async {
    if (!fromTransientInterruption) {
      _pausedByTransientInterruption = false;
    }
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      await mkPlayer.pause();
    } else if (_player != null) {
      await _player!.pause();
    } else {
      _updateSnapshot(_snapshot.copyWith(isPlaying: false));
    }
    await _persistSession();
  }

  /// Handles OS audio focus interruptions from `audio_session`:
  /// - `duck`: lowers player volume smoothly (35%) without ever pausing, and
  ///   restores full volume when the notification ends.
  /// - `pause`: pauses for transient interruptions (e.g. phone calls) and
  ///   auto-resumes only if this interruption caused the pause.
  /// - `unknown`: pauses for permanent focus loss (e.g. another media app) and
  ///   never auto-resumes.
  Future<void> handleAudioInterruption(AudioInterruptionEvent event) async {
    if (_disposed) return;
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          if (!_isDucked) {
            _preDuckVolume = _snapshot.volume;
            _isDucked = true;
          }
          final ducked =
              ((_preDuckVolume ?? _snapshot.volume) * 0.35).clamp(0.0, 1.0);
          unawaited(_player?.setVolume(ducked));
        case AudioInterruptionType.pause:
          if (_snapshot.isPlaying) {
            _pausedByTransientInterruption = true;
            await pause(fromTransientInterruption: true);
          }
        case AudioInterruptionType.unknown:
          _pausedByTransientInterruption = false;
          if (_snapshot.isPlaying) {
            await pause();
          }
      }
    } else {
      switch (event.type) {
        case AudioInterruptionType.duck:
          final restored =
              (_preDuckVolume ?? _snapshot.volume).clamp(0.0, 1.0);
          _isDucked = false;
          _preDuckVolume = null;
          unawaited(_player?.setVolume(restored));
        case AudioInterruptionType.pause:
          if (_pausedByTransientInterruption) {
            _pausedByTransientInterruption = false;
            await play();
          }
        case AudioInterruptionType.unknown:
          _pausedByTransientInterruption = false;
      }
    }
  }

  Future<void> togglePlayPause() async {
    if (_snapshot.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stop() async {
    _playRequestId++;
    _windowSyncToken++;
    _windowSyncPending = false;
    _mkPreQueuedIndex = null;
    _mkPreQueuedUri = null;
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      await mkPlayer.stop();
    } else {
      await _player?.stop();
    }
    _lastIncrementedPath = null;
    _updateSnapshot(
      _snapshot.copyWith(isPlaying: false, positionSeconds: 0.0),
    );
    await _osMediaControls.updatePlaybackStatus(
      isPlaying: false,
      isStopped: true,
    );
    _syncAudioHandler();
  }

  Future<void> seek(double seconds) async {
    final clamped =
        seconds.clamp(0.0, max(0.0, _snapshot.durationSeconds)).toDouble();
    _updateSnapshot(_snapshot.copyWith(positionSeconds: clamped));
    final targetDur = Duration(milliseconds: (clamped * 1000).round());
    if (_mkPlayer != null) {
      await _mkPlayer!.seek(targetDur);
    } else if (_player != null) {
      await _player!.seek(targetDur);
    }
    _syncAudioHandler();
    await _persistSession();
  }

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 1.0).toDouble();
    if (v > 0.0) {
      _preMuteVolume = v;
    }
    _updateSnapshot(
      _snapshot.copyWith(volume: v, isMuted: v == 0.0),
    );
    // Apply volume immediately without waiting for DB persistence.
    if (_isDucked) {
      _preDuckVolume = v;
    }
    final appliedMobileVolume = _isDucked ? (v * 0.35).clamp(0.0, 1.0) : v;
    if (_mkPlayer != null) {
      unawaited(_mkPlayer!.setVolume(v * 100.0));
    } else {
      unawaited(_player?.setVolume(appliedMobileVolume));
    }
    unawaited(_persistSession());
  }

  static const MethodChannel _mobileAudioChannel = MethodChannel(
    'com.auraplayer/audio_output',
  );

  Future<void> toggleMute() async {
    if (_snapshot.isMuted || _snapshot.volume == 0.0) {
      await setVolume(_preMuteVolume > 0.0 ? _preMuteVolume : 0.7);
    } else {
      _preMuteVolume = _snapshot.volume;
      await setVolume(0.0);
    }
  }

  /// Clears the unplayable marker for a single track (e.g. on manual retry).
  void clearUnplayablePath(String path) {
    final key = normalizePathKey(path);
    if (!_snapshot.unplayablePaths.contains(key)) return;
    final next = Set<String>.of(_snapshot.unplayablePaths)..remove(key);
    _updateSnapshot(
      _snapshot.copyWith(unplayablePaths: Set<String>.unmodifiable(next)),
    );
  }

  /// Clears all unplayable markers (e.g. after a library rescan).
  void clearAllUnplayablePaths() {
    if (_snapshot.unplayablePaths.isEmpty) return;
    _updateSnapshot(_snapshot.copyWith(unplayablePaths: const {}));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _persistTimer?.cancel();
    try {
      await _persistSession();
    } catch (_) {}
    _disposed = true;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await _mkPlayer?.dispose();
    await _player?.dispose();
    await _osMediaControls.dispose();
    await _stateController.close();
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  int? _computeNextIndex(int fromIndex) {
    final len = _snapshot.queue.length;
    if (len == 0) return null;
    if (_snapshot.repeatMode == AuraRepeatMode.one) return fromIndex;
    final next = fromIndex + 1;
    if (next < len) return next;
    if (_snapshot.repeatMode == AuraRepeatMode.all) return 0;
    return null;
  }

  int? _computePrevIndex(int currentIndex) {
    final len = _snapshot.queue.length;
    if (len == 0) return null;
    if (currentIndex <= 0) {
      return _snapshot.repeatMode == AuraRepeatMode.all ? len - 1 : null;
    }
    return currentIndex - 1;
  }

  Future<void> _applyRepeatModeToPlayer(AuraRepeatMode mode) async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      await mkPlayer.setPlaylistMode(mk.PlaylistMode.none);
      await _syncDesktopNextSlot();
      return;
    }
    final player = _player;
    if (player == null) return;
    final loop = switch (mode) {
      AuraRepeatMode.off => LoopMode.off,
      AuraRepeatMode.all => LoopMode.all,
      AuraRepeatMode.one => LoopMode.one,
    };
    await player.setLoopMode(loop);
  }

  Future<void> _recordPlayStats(String path) async {
    final updated = await _database.incrementPlayStats(path);
    if (updated != null) {
      _onTrackStatsUpdated?.call(updated);
    }
  }

  String _normPath(String path) {
    final n = p.normalize(path);
    return Platform.isWindows ? n.toLowerCase() : n;
  }

  void _syncAudioHandlerQueue(List<String> paths) {
    final handler = _audioHandler;
    if (handler == null) return;
    final resolvedTracks = <Track>[];
    for (final path in paths) {
      final track = _trackLookup(path);
      if (track != null) resolvedTracks.add(track);
    }
    handler.syncQueue(resolvedTracks);
  }

  void _syncAudioHandler({AudioProcessingState? processingStateOverride}) {
    final handler = _audioHandler;
    if (handler == null) return;

    final AudioProcessingState mappedState;
    if (processingStateOverride != null) {
      mappedState = processingStateOverride;
    } else if (_player != null) {
      mappedState = switch (_player!.processingState) {
        ProcessingState.idle => _snapshot.queue.isNotEmpty
            ? AudioProcessingState.ready
            : AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      };
    } else {
      mappedState = _snapshot.queue.isNotEmpty
          ? AudioProcessingState.ready
          : AudioProcessingState.idle;
    }

    handler.syncPlaybackState(
      isPlaying: _snapshot.isPlaying,
      position: livePlayerPosition,
      bufferedPosition: _player?.bufferedPosition ?? Duration.zero,
      hasQueue: _snapshot.queue.isNotEmpty,
      queueIndex: _snapshot.queueIndex,
      processingState: mappedState,
      repeatMode: _snapshot.repeatMode,
      shuffleEnabled: _snapshot.shuffle,
    );
  }

  void _updateSnapshot(PlaybackSnapshot next) {
    _snapshot = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }
}
