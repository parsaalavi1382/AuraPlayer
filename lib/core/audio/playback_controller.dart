import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart' show AudioProcessingState;
import 'package:just_audio/just_audio.dart';

import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../database/app_database.dart';
import '../permissions/folder_picker_service.dart';
import 'aura_audio_handler.dart';
import 'os_media_controls.dart';

/// Threshold in seconds for smart rewind (`SMART_PREV_THRESHOLD_SECONDS` in
/// `python/core/playback_engine.py`): pressing Previous past 3s restarts the
/// current track; pressing before 3s jumps to the previous track.
const double kSmartPrevThresholdSeconds = 3.0;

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
  final String? errorMessage;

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
    this.errorMessage,
  });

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
    String? Function()? errorMessage,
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
      errorMessage:
          errorMessage != null ? errorMessage() : this.errorMessage,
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
  bool _disposed = false;

  PlaybackController({
    required AppDatabase database,
    required Track? Function(String path) trackLookup,
    void Function(Track updatedTrack)? onTrackStatsUpdated,
    OsMediaControls? osMediaControls,
    AuraAudioHandler? audioHandler,
    bool enableNativeAudio = true,
  })  : _osMediaControls = osMediaControls ?? createOsMediaControls() {
    _initFields(
      database: database,
      trackLookup: trackLookup,
      onTrackStatsUpdated: onTrackStatsUpdated,
      audioHandler: audioHandler,
      enableNativeAudio: enableNativeAudio,
    );
  }

  void _initFields({
    required AppDatabase database,
    required Track? Function(String path) trackLookup,
    required void Function(Track updatedTrack)? onTrackStatsUpdated,
    required AuraAudioHandler? audioHandler,
    required bool enableNativeAudio,
  }) {
    _database = database;
    _trackLookup = trackLookup;
    _onTrackStatsUpdated = onTrackStatsUpdated;
    _audioHandler = audioHandler;
    _enableNativeAudio = enableNativeAudio;
  }

  PlaybackSnapshot get state => _snapshot;
  Stream<PlaybackSnapshot> get stream => _stateController.stream;

  /// Direct access to the underlying player's live position for smooth
  /// 60/120fps lyrics interpolation.
  Duration get livePlayerPosition =>
      _player?.position ??
      Duration(milliseconds: (_snapshot.positionSeconds * 1000).round());

  bool get isNativePlaying => _player?.playing ?? _snapshot.isPlaying;

  Future<void> initialize() async {
    _audioHandler?.attachController(this);

    final saved = await _database.loadPlayerState();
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
      ),
    );

    if (!_enableNativeAudio) return;

    try {
      final player = AudioPlayer();
      _player = player;
      await player.setVolume(saved.volume.clamp(0.0, 1.0));
      await _applyRepeatModeToPlayer(saved.repeatMode);

      _subscriptions.add(
        player.playingStream.listen((playing) {
          _updateSnapshot(_snapshot.copyWith(isPlaying: playing));
          _osMediaControls.updatePlaybackStatus(isPlaying: playing);
          _syncAudioHandler();
          if (playing) {
            final current = _snapshot.currentTrackPath;
            if (current != null && current != _lastIncrementedPath) {
              _lastIncrementedPath = current;
              unawaited(_recordPlayStats(current));
            }
          }
        }),
      );

      _subscriptions.add(
        player.positionStream.listen((pos) {
          final secs = pos.inMilliseconds / 1000.0;
          _updateSnapshot(_snapshot.copyWith(positionSeconds: secs));
        }),
      );

      _subscriptions.add(
        player.durationStream.listen((dur) {
          if (dur != null) {
            final secs = dur.inMilliseconds / 1000.0;
            _updateSnapshot(_snapshot.copyWith(durationSeconds: secs));
            _osMediaControls.updateTimeline(
              position: player.position,
              duration: dur,
            );
            final current = _snapshot.currentTrackPath != null
                ? _trackLookup(_snapshot.currentTrackPath!)
                : null;
            if (current != null) {
              _audioHandler?.syncMediaItem(current, durationOverride: dur);
            }
          }
        }),
      );

      _subscriptions.add(
        player.currentIndexStream.listen((idx) {
          if (idx != null && idx >= 0 && idx < _snapshot.queue.length) {
            final newPath = _snapshot.queue[idx];
            final prevPath = _snapshot.currentTrackPath;
            final track = _trackLookup(newPath);
            _updateSnapshot(
              _snapshot.copyWith(
                queueIndex: idx,
                currentTrackPath: () => newPath,
                durationSeconds: track?.duration ?? _snapshot.durationSeconds,
              ),
            );
            if (newPath != prevPath) {
              _osMediaControls.updateTrack(track);
              _audioHandler?.syncMediaItem(track);
              _syncAudioHandler();
              if (player.playing && newPath != _lastIncrementedPath) {
                _lastIncrementedPath = newPath;
                unawaited(_recordPlayStats(newPath));
              }
              unawaited(_persistSession());
            }
          }
        }),
      );

      _subscriptions.add(
        player.processingStateStream.listen((procState) {
          if (procState == ProcessingState.completed &&
              _snapshot.repeatMode == AuraRepeatMode.off) {
            player.pause();
            _updateSnapshot(_snapshot.copyWith(isPlaying: false));
            _osMediaControls.updatePlaybackStatus(
              isPlaying: false,
              isStopped: true,
            );
            _syncAudioHandler(
              processingStateOverride: AudioProcessingState.completed,
            );
          } else {
            _syncAudioHandler();
          }
        }),
      );

      await _osMediaControls.initialize();
      _subscriptions.add(
        _osMediaControls.commands.listen((cmd) {
          switch (cmd) {
            case OsMediaCommand.play:
              play();
            case OsMediaCommand.pause:
              pause();
            case OsMediaCommand.next:
              nextTrack();
            case OsMediaCommand.previous:
              previousTrack();
            case OsMediaCommand.stop:
              stop();
          }
        }),
      );

      // Restore previous session queue without auto-playing.
      if (saved.queue.isNotEmpty) {
        final validQueue = saved.queue
            .where((path) => _trackLookup(path) != null)
            .toList();
        if (validQueue.isNotEmpty) {
          final restoredIdx =
              saved.queueIndex.clamp(0, validQueue.length - 1);
          await _loadPlayerQueue(
            validQueue,
            initialIndex: restoredIdx,
            initialPosition: Duration(
              milliseconds: (saved.positionSeconds * 1000).round(),
            ),
            autoPlay: false,
          );
          final restoredTrack = _trackLookup(validQueue[restoredIdx]);
          await _osMediaControls.updateTrack(restoredTrack);
          await _osMediaControls.updatePlaybackStatus(isPlaying: false);
          _syncAudioHandlerQueue(validQueue);
          _audioHandler?.syncMediaItem(restoredTrack);
          _syncAudioHandler();
        }
      }

      _persistTimer = Timer.periodic(
        const Duration(milliseconds: 1500),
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

    final initialTrack = _trackLookup(activeQueue[startIndex]);
    _updateSnapshot(
      _snapshot.copyWith(
        queue: activeQueue,
        queueIndex: startIndex,
        currentTrackPath: () => activeQueue[startIndex],
        shuffle: shuffle,
        positionSeconds: 0.0,
        durationSeconds: initialTrack?.duration ?? 0.0,
        errorMessage: () => null,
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

  /// Plays a specific index within the existing queue.
  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= _snapshot.queue.length) return;
    final path = _snapshot.queue[index];
    final track = _trackLookup(path);
    _updateSnapshot(
      _snapshot.copyWith(
        queueIndex: index,
        currentTrackPath: () => path,
        positionSeconds: 0.0,
        durationSeconds: track?.duration ?? 0.0,
      ),
    );
    if (_enableNativeAudio) {
      unawaited(FolderPickerService.requestNotificationPermission());
    }
    _audioHandler?.syncMediaItem(track);
    await _osMediaControls.updateTrack(track);

    final player = _player;
    if (player != null) {
      try {
        await player.seek(Duration.zero, index: index);
        unawaited(player.play());
      } catch (e) {
        _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
      }
    } else {
      _updateSnapshot(_snapshot.copyWith(isPlaying: true));
    }
    _syncAudioHandler();
    await _persistSession();
  }

  /// Inserts [trackPath] immediately after the currently playing track
  /// (enforcing the single-instance queue invariant).
  Future<void> playNext(String trackPath) async {
    final currentPath = _snapshot.currentTrackPath;
    if (currentPath == null || _snapshot.queue.isEmpty) {
      await playAll([trackPath]);
      return;
    }

    final newOrig = List<String>.of(_originalQueue)..remove(trackPath);
    final origAnchor = currentPath != '' ? newOrig.indexOf(currentPath) : -1;
    newOrig.insert(origAnchor >= 0 ? origAnchor + 1 : newOrig.length, trackPath);
    _originalQueue = newOrig;

    final newQueue = List<String>.of(_snapshot.queue)..remove(trackPath);
    final currentIdx = newQueue.indexOf(currentPath);
    final insertAt = currentIdx >= 0 ? currentIdx + 1 : newQueue.length;
    newQueue.insert(insertAt, trackPath);

    final updatedCurrentIdx = max(0, newQueue.indexOf(currentPath));
    _updateSnapshot(
      _snapshot.copyWith(queue: newQueue, queueIndex: updatedCurrentIdx),
    );
    await _rebuildSeamlessQueuePreservingPlayback(newQueue, updatedCurrentIdx);
    await _persistSession();
  }

  /// Appends [trackPath] to the end of the queue (moving it if already present).
  Future<void> addToQueue(String trackPath) async {
    final currentPath = _snapshot.currentTrackPath;
    if (currentPath == null || _snapshot.queue.isEmpty) {
      await playAll([trackPath]);
      return;
    }

    _originalQueue = List<String>.of(_originalQueue)
      ..remove(trackPath)
      ..add(trackPath);

    final newQueue = List<String>.of(_snapshot.queue)
      ..remove(trackPath)
      ..add(trackPath);
    final updatedCurrentIdx = max(0, newQueue.indexOf(currentPath));

    _updateSnapshot(
      _snapshot.copyWith(queue: newQueue, queueIndex: updatedCurrentIdx),
    );
    await _rebuildSeamlessQueuePreservingPlayback(newQueue, updatedCurrentIdx);
    await _persistSession();
  }

  Future<void> removeFromQueue(String trackPath) async {
    if (!_snapshot.queue.contains(trackPath)) return;
    final wasCurrent = _snapshot.currentTrackPath == trackPath;
    final oldIndex = _snapshot.queueIndex;

    _originalQueue = List<String>.of(_originalQueue)..remove(trackPath);
    final newQueue = List<String>.of(_snapshot.queue)..remove(trackPath);

    if (newQueue.isEmpty) {
      await clearQueue();
      return;
    }

    if (wasCurrent) {
      final nextIdx = oldIndex.clamp(0, newQueue.length - 1);
      final nextTrack = _trackLookup(newQueue[nextIdx]);
      _updateSnapshot(
        _snapshot.copyWith(
          queue: newQueue,
          queueIndex: nextIdx,
          currentTrackPath: () => newQueue[nextIdx],
          positionSeconds: 0.0,
          durationSeconds: nextTrack?.duration ?? 0.0,
        ),
      );
      await _loadPlayerQueue(
        newQueue,
        initialIndex: nextIdx,
        initialPosition: Duration.zero,
        autoPlay: _snapshot.isPlaying,
      );
    } else {
      final currentPath = _snapshot.currentTrackPath!;
      final updatedIdx = max(0, newQueue.indexOf(currentPath));
      _updateSnapshot(
        _snapshot.copyWith(queue: newQueue, queueIndex: updatedIdx),
      );
      await _rebuildSeamlessQueuePreservingPlayback(newQueue, updatedIdx);
    }
    await _persistSession();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final queue = List<String>.of(_snapshot.queue);
    if (oldIndex < 0 || oldIndex >= queue.length) return;

    final currentPath = _snapshot.currentTrackPath;
    final moved = queue.removeAt(oldIndex);
    final target = newIndex.clamp(0, queue.length);
    queue.insert(target, moved);
    _originalQueue = List<String>.of(queue);

    final updatedIdx =
        currentPath != null ? max(0, queue.indexOf(currentPath)) : 0;
    _updateSnapshot(_snapshot.copyWith(queue: queue, queueIndex: updatedIdx));
    await _rebuildSeamlessQueuePreservingPlayback(queue, updatedIdx);
    await _persistSession();
  }

  Future<void> clearQueue() async {
    await stop();
    _originalQueue = <String>[];
    _updateSnapshot(
      _snapshot.copyWith(
        queue: const [],
        queueIndex: -1,
        currentTrackPath: () => null,
        positionSeconds: 0.0,
        durationSeconds: 0.0,
      ),
    );
    await _osMediaControls.updateTrack(null);
    _audioHandler?.syncQueue(const []);
    _audioHandler?.syncMediaItem(null);
    _syncAudioHandler(processingStateOverride: AudioProcessingState.idle);
    await _persistSession();
  }

  Future<void> play() async {
    if (_enableNativeAudio) {
      unawaited(FolderPickerService.requestNotificationPermission());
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
    unawaited(player.play());
    _syncAudioHandler();
  }

  Future<void> pause() async {
    final player = _player;
    if (player != null) {
      await player.pause();
    } else {
      _updateSnapshot(_snapshot.copyWith(isPlaying: false));
    }
    await _persistSession();
  }

  Future<void> togglePlayPause() async {
    if (_snapshot.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stop() async {
    final player = _player;
    if (player != null) {
      await player.stop();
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
    final player = _player;
    if (player != null) {
      await player.seek(Duration(milliseconds: (clamped * 1000).round()));
    }
    _syncAudioHandler();
    await _persistSession();
  }

  Future<void> nextTrack() async {
    if (_snapshot.queue.isEmpty) return;
    final nextIdx = _computeNextIndex(_snapshot.queueIndex);
    if (nextIdx == null) return;
    await playQueueIndex(nextIdx);
  }

  Future<void> previousTrack() async {
    if (_snapshot.queue.isEmpty) return;
    if (_snapshot.positionSeconds > kSmartPrevThresholdSeconds) {
      await seek(0.0);
      return;
    }
    final prevIdx = _computePrevIndex(_snapshot.queueIndex);
    if (prevIdx == null) {
      await seek(0.0);
      return;
    }
    await playQueueIndex(prevIdx);
  }

  Future<void> toggleShuffle() => setShuffleEnabled(!_snapshot.shuffle);

  Future<void> setShuffleEnabled(bool enable) async {
    if (_snapshot.shuffle == enable) return;
    final currentPath = _snapshot.currentTrackPath;

    List<String> nextQueue;
    int nextIdx;
    if (enable) {
      final pool = List<String>.of(
        _originalQueue.isNotEmpty ? _originalQueue : _snapshot.queue,
      );
      final rng = Random();
      if (currentPath != null && pool.remove(currentPath)) {
        pool.shuffle(rng);
        nextQueue = [currentPath, ...pool];
        nextIdx = 0;
      } else {
        pool.shuffle(rng);
        nextQueue = pool;
        nextIdx = nextQueue.isEmpty ? -1 : 0;
      }
    } else {
      nextQueue = List<String>.of(
        _originalQueue.isNotEmpty ? _originalQueue : _snapshot.queue,
      );
      nextIdx = (currentPath != null && nextQueue.contains(currentPath))
          ? nextQueue.indexOf(currentPath)
          : (nextQueue.isEmpty ? -1 : 0);
    }

    _updateSnapshot(
      _snapshot.copyWith(
        shuffle: enable,
        queue: nextQueue,
        queueIndex: nextIdx,
      ),
    );
    _syncAudioHandlerQueue(nextQueue);
    if (nextQueue.isNotEmpty && nextIdx >= 0) {
      await _rebuildSeamlessQueuePreservingPlayback(nextQueue, nextIdx);
    }
    _syncAudioHandler();
    await _persistSession();
  }

  Future<void> cycleRepeatMode() => setRepeatMode(_snapshot.repeatMode.next);

  Future<void> setRepeatMode(AuraRepeatMode nextMode) async {
    _updateSnapshot(_snapshot.copyWith(repeatMode: nextMode));
    await _applyRepeatModeToPlayer(nextMode);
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
    await _player?.setVolume(v);
    await _persistSession();
  }

  Future<void> toggleMute() async {
    if (_snapshot.isMuted || _snapshot.volume == 0.0) {
      await setVolume(_preMuteVolume > 0.0 ? _preMuteVolume : 0.7);
    } else {
      _preMuteVolume = _snapshot.volume;
      await setVolume(0.0);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _persistTimer?.cancel();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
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
    final player = _player;
    if (player == null) return;
    final loop = switch (mode) {
      AuraRepeatMode.off => LoopMode.off,
      AuraRepeatMode.all => LoopMode.all,
      AuraRepeatMode.one => LoopMode.one,
    };
    await player.setLoopMode(loop);
  }

  Future<void> _loadPlayerQueue(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
    required bool autoPlay,
  }) async {
    final player = _player;
    if (player == null) {
      _updateSnapshot(_snapshot.copyWith(isPlaying: autoPlay));
      return;
    }
    try {
      final sources = paths
          .map((filePath) => AudioSource.file(filePath, tag: filePath))
          .toList();
      await player.setAudioSources(
        sources,
        initialIndex: initialIndex,
        initialPosition: initialPosition,
        preload: true,
      );
      if (autoPlay) {
        unawaited(player.play());
      }
    } catch (e) {
      _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
    }
  }

  Future<void> _rebuildSeamlessQueuePreservingPlayback(
    List<String> updatedQueue,
    int currentIdx,
  ) async {
    final player = _player;
    if (player == null || updatedQueue.isEmpty) return;
    final wasPlaying = player.playing;
    final pos = player.position;
    await _loadPlayerQueue(
      updatedQueue,
      initialIndex: currentIdx,
      initialPosition: pos,
      autoPlay: wasPlaying,
    );
  }

  Future<void> _recordPlayStats(String path) async {
    final updated = await _database.incrementPlayStats(path);
    if (updated != null) {
      _onTrackStatsUpdated?.call(updated);
    }
  }

  Future<void> _persistSession() async {
    if (_disposed) return;
    await _database.savePlayerState(
      SavedPlayerState(
        currentTrackPath: _snapshot.currentTrackPath,
        positionSeconds: _snapshot.positionSeconds,
        queue: _snapshot.queue,
        originalQueue: _originalQueue,
        queueIndex: _snapshot.queueIndex,
        repeatMode: _snapshot.repeatMode,
        shuffle: _snapshot.shuffle,
        volume: _snapshot.volume,
      ),
    );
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
