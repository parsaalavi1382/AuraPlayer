import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart' show AudioProcessingState;
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path/path.dart' as p;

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

/// Lightweight audio output device descriptor exposed to UI widgets.
class AudioOutputDeviceInfo {
  final String name;
  final String description;

  const AudioOutputDeviceInfo({
    required this.name,
    required this.description,
  });
}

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
    String? audioOutputDevice,
    List<AudioOutputDeviceInfo>? availableAudioDevices,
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
      audioOutputDevice: audioOutputDevice ?? this.audioOutputDevice,
      availableAudioDevices:
          availableAudioDevices ?? this.availableAudioDevices,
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
  bool _initialized = false;
  int _playRequestId = 0;
  int? _mkPreQueuedIndex;
  String? _mkPreQueuedUri;
  DateTime? _lastPrevTapAt;
  bool _disposed = false;

  PlaybackController({
    required AppDatabase database,
    required Track? Function(String path) trackLookup,
    void Function(Track updatedTrack)? onTrackStatsUpdated,
    void Function(String trackPath)? onMissingTrack,
    OsMediaControls? osMediaControls,
    AuraAudioHandler? audioHandler,
    bool enableNativeAudio = true,
  })  : _osMediaControls = osMediaControls ?? createOsMediaControls() {
    _initFields(
      database: database,
      trackLookup: trackLookup,
      onTrackStatsUpdated: onTrackStatsUpdated,
      onMissingTrack: onMissingTrack,
      audioHandler: audioHandler,
      enableNativeAudio: enableNativeAudio,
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
  }) {
    _onMissingTrack = onMissingTrack;
    _database = database;
    _trackLookup = trackLookup;
    _onTrackStatsUpdated = onTrackStatsUpdated;
    _audioHandler = audioHandler;
    _enableNativeAudio = enableNativeAudio;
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
        await _initDesktopMediaKit(saved);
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

  /// Immediately persists the current playback session (used on app lifecycle
  /// pause/background/detach and window close).
  Future<void> saveSessionNow() => _persistSession();

  Future<void> _initDesktopMediaKit(SavedPlayerState saved) async {
    final mkPlayer = mk.Player();
    _mkPlayer = mkPlayer;
    if (mkPlayer.platform is mk.NativePlayer) {
      final native = mkPlayer.platform as mk.NativePlayer;
      await native.setProperty('gapless-audio', 'yes');
      await native.setProperty('prefetch-playlist', 'no');
      await native.setProperty('audio-buffer', '0.1');
      await native.setProperty('audio-stream-silence', 'yes');
    }
    await mkPlayer.setVolume(saved.volume.clamp(0.0, 1.0) * 100.0);
    // Keep mpv in PlaylistMode.none; Dart's 2-slot sliding window manages
    // Repeat Off / All / One deterministically with zero index desync.
    await mkPlayer.setPlaylistMode(mk.PlaylistMode.none);

    _subscriptions.add(
      mkPlayer.stream.playing.listen((playing) {
        if (_isLoadingQueue || _isSyncingWindow) return;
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
      mkPlayer.stream.position.listen((pos) {
        if (_isLoadingQueue) return;
        final secs = pos.inMilliseconds / 1000.0;
        _updateSnapshot(_snapshot.copyWith(positionSeconds: secs));
      }),
    );

    _subscriptions.add(
      mkPlayer.stream.duration.listen((dur) {
        if (dur > Duration.zero) {
          final secs = dur.inMilliseconds / 1000.0;
          _updateSnapshot(_snapshot.copyWith(durationSeconds: secs));
          _osMediaControls.updateTimeline(
            position: mkPlayer.state.position,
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
      mkPlayer.stream.playlist.listen((pl) {
        if (_isLoadingQueue || _isSyncingWindow) return;
        if (pl.index < 0 || pl.index >= pl.medias.length) return;
        final activeUri = pl.medias[pl.index].uri;
        final currentPath = _snapshot.currentTrackPath;
        final currentUri =
            currentPath != null ? Uri.file(currentPath).toString() : null;

        // Ignore index-0 shift notifications when active media is still currentTrack.
        if (activeUri == currentUri &&
            _snapshot.repeatMode != AuraRepeatMode.one) {
          return;
        }

        // Promote only when active URI matches the pre-queued next track in slot 1.
        if (pl.index == 1 &&
            _mkPreQueuedIndex != null &&
            _mkPreQueuedUri != null &&
            activeUri == _mkPreQueuedUri) {
          final promotedIdx = _mkPreQueuedIndex!;
          _mkPreQueuedIndex = null;
          _mkPreQueuedUri = null;
          if (promotedIdx >= 0 && promotedIdx < _snapshot.queue.length) {
            final newPath = _snapshot.queue[promotedIdx];
            final track = _trackLookup(newPath);
            _updateSnapshot(
              _snapshot.copyWith(
                queueIndex: promotedIdx,
                currentTrackPath: () => newPath,
                positionSeconds: 0.0,
                durationSeconds: track?.duration ?? _snapshot.durationSeconds,
              ),
            );
            _osMediaControls.updateTrack(track);
            _audioHandler?.syncMediaItem(track);
            _syncAudioHandler();
            if (mkPlayer.state.playing && newPath != _lastIncrementedPath) {
              _lastIncrementedPath = newPath;
              unawaited(_recordPlayStats(newPath));
            }
            unawaited(_persistSession());
            unawaited(_slideDesktopWindowAfterPromote(promotedIdx));
          }
        }
      }),
    );

    _subscriptions.add(
      mkPlayer.stream.completed.listen((completed) {
        if (!completed || _isLoadingQueue || _isSyncingWindow) return;
        // Failsafe: if mpv finished without auto-advancing into slot 1,
        // advance deterministically if a next track exists.
        if (mkPlayer.state.playlist.medias.length <= 1 ||
            mkPlayer.state.playlist.index >=
                mkPlayer.state.playlist.medias.length - 1) {
          final nextIdx = _computeNextIndex(_snapshot.queueIndex);
          if (nextIdx != null) {
            unawaited(playQueueIndex(nextIdx));
            return;
          }
        }
        if (_mkPreQueuedIndex == null) {
          _updateSnapshot(_snapshot.copyWith(isPlaying: false));
          _osMediaControls.updatePlaybackStatus(
            isPlaying: false,
            isStopped: true,
          );
          _syncAudioHandler(
            processingStateOverride: AudioProcessingState.completed,
          );
        }
      }),
    );

    void syncDevices(List<mk.AudioDevice> devices) {
      final mapped = devices
          .where(
            (d) =>
                d.name != 'auto' &&
                d.name != 'openal' &&
                !d.description.toLowerCase().contains('default (openal)'),
          )
          .map(
            (d) => AudioOutputDeviceInfo(
              name: d.name,
              description: d.description.isNotEmpty ? d.description : d.name,
            ),
          )
          .toList();
      _updateSnapshot(
        _snapshot.copyWith(availableAudioDevices: mapped),
      );
    }

    _subscriptions.add(mkPlayer.stream.audioDevices.listen(syncDevices));
    if (mkPlayer.state.audioDevices.isNotEmpty) {
      syncDevices(mkPlayer.state.audioDevices);
    }

    if (saved.audioOutputDevice != 'auto') {
      final match = mkPlayer.state.audioDevices
          .where((d) => d.name == saved.audioOutputDevice)
          .firstOrNull;
      if (match != null) {
        await mkPlayer.setAudioDevice(match);
      } else {
        await mkPlayer.setAudioDevice(mk.AudioDevice.auto());
        _updateSnapshot(_snapshot.copyWith(audioOutputDevice: 'auto'));
      }
    }
  }

  Future<void> _initMobileJustAudio(SavedPlayerState saved) async {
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
          if (_isLoadingQueue) return;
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
          if (_isLoadingQueue) return;
          final seqLen = player.sequenceState.effectiveSequence.length;
          if (seqLen != _snapshot.queue.length) return;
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
  }

  /// Restores the persisted session queue, current track, playback modes,
  /// volume, and exact timestamp in PAUSED state across Desktop & Mobile.
  Future<void> _restoreSavedSession(SavedPlayerState saved) async {
    if (saved.queue.isEmpty) return;

    final allDbTracks = await _database.getAllTracks();
    final dbByPath = <String, Track>{for (final t in allDbTracks) t.path: t};

    final validQueue = <String>[];
    for (final path in saved.queue) {
      if (_enableNativeAudio) {
        if (File(path).existsSync()) {
          validQueue.add(path);
        }
      } else if (_trackLookup(path) != null || dbByPath.containsKey(path)) {
        validQueue.add(path);
      }
    }

    if (validQueue.isEmpty) {
      _updateSnapshot(
        _snapshot.copyWith(
          queue: const [],
          queueIndex: -1,
          currentTrackPath: () => null,
          positionSeconds: 0.0,
          isPlaying: false,
        ),
      );
      return;
    }

    int restoredIdx = saved.currentTrackPath != null
        ? validQueue.indexOf(saved.currentTrackPath!)
        : -1;
    if (restoredIdx < 0) {
      restoredIdx = saved.queueIndex.clamp(0, validQueue.length - 1);
    }

    final restoredPath = validQueue[restoredIdx];
    final validOriginal = saved.originalQueue
        .where((p) => validQueue.contains(p))
        .toList();
    _originalQueue = validOriginal.isNotEmpty
        ? validOriginal
        : List<String>.of(validQueue);

    final restoredTrack = _trackLookup(restoredPath) ?? dbByPath[restoredPath];
    final savedDuration = restoredTrack?.duration ?? 0.0;
    final clampedPosSec = savedDuration > 0
        ? saved.positionSeconds.clamp(0.0, savedDuration)
        : max(0.0, saved.positionSeconds);

    _updateSnapshot(
      _snapshot.copyWith(
        queue: validQueue,
        queueIndex: restoredIdx,
        currentTrackPath: () => restoredPath,
        positionSeconds: clampedPosSec,
        durationSeconds: savedDuration,
        repeatMode: saved.repeatMode,
        shuffle: saved.shuffle,
        volume: saved.volume,
        isMuted: saved.volume == 0.0,
        isPlaying: false,
      ),
    );

    if (!_enableNativeAudio) return;

    await _loadPlayerQueue(
      validQueue,
      initialIndex: restoredIdx,
      initialPosition: Duration(milliseconds: (clampedPosSec * 1000).round()),
      autoPlay: false,
    );

    // Keep exact restored timestamp in paused state until the user taps Play.
    _updateSnapshot(
      _snapshot.copyWith(
        positionSeconds: clampedPosSec,
        isPlaying: false,
      ),
    );

    await _osMediaControls.updateTrack(restoredTrack);
    await _osMediaControls.updatePlaybackStatus(isPlaying: false);
    _syncAudioHandlerQueue(validQueue);
    _audioHandler?.syncMediaItem(restoredTrack);
    _syncAudioHandler();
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
    if (_enableNativeAudio && startTrackPath != null) {
      if (!await File(startTrackPath).exists()) {
        await _handleMissingTrack(startTrackPath);
        return;
      }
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
    if (_enableNativeAudio && !await File(path).exists()) {
      await _handleMissingTrack(path);
      return;
    }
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

    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      await _loadPlayerQueue(
        _snapshot.queue,
        initialIndex: index,
        initialPosition: Duration.zero,
        autoPlay: true,
      );
    } else if (_player != null) {
      final player = _player!;
      try {
        _isLoadingQueue = true;
        if (player.sequenceState.effectiveSequence.length ==
                _snapshot.queue.length &&
            index < _snapshot.queue.length) {
          await player.seek(Duration.zero, index: index);
        } else {
          await player.setAudioSource(AudioSource.file(path, tag: path));
        }
        unawaited(player.play());
      } catch (e) {
        _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
      } finally {
        _isLoadingQueue = false;
      }
    } else {
      _updateSnapshot(_snapshot.copyWith(isPlaying: true));
    }
    _syncAudioHandler();
    await _persistSession();
  }

  /// Inserts [trackPath] immediately after the currently playing track
  /// (enforcing the single-instance queue invariant).
  Future<void> playNext(String trackPath) => playNextTracks([trackPath]);

  /// Inserts [trackPaths] immediately after the currently playing track
  /// (removing any existing duplicate occurrences first, without interrupting
  /// current playback).
  Future<void> playNextTracks(List<String> trackPaths) async {
    final seen = <String>{};
    final deduped = <String>[];
    for (final path in trackPaths) {
      if (seen.add(path)) deduped.add(path);
    }
    if (deduped.isEmpty) return;

    final currentPath = _snapshot.currentTrackPath;
    if (currentPath == null || _snapshot.queue.isEmpty) {
      await playAll(deduped);
      return;
    }

    final toInsert = deduped.where((p) => p != currentPath).toList();
    if (toInsert.isEmpty) return;

    final removeSet = toInsert.toSet();
    final newOrig = List<String>.of(_originalQueue)
      ..removeWhere(removeSet.contains);
    final origAnchor = newOrig.indexOf(currentPath);
    newOrig.insertAll(
      origAnchor >= 0 ? origAnchor + 1 : newOrig.length,
      toInsert,
    );
    _originalQueue = newOrig;

    final newQueue = List<String>.of(_snapshot.queue)
      ..removeWhere(removeSet.contains);
    final currentIdx = newQueue.indexOf(currentPath);
    final insertAt = currentIdx >= 0 ? currentIdx + 1 : newQueue.length;
    newQueue.insertAll(insertAt, toInsert);

    final updatedCurrentIdx = max(0, newQueue.indexOf(currentPath));
    _updateSnapshot(
      _snapshot.copyWith(queue: newQueue, queueIndex: updatedCurrentIdx),
    );
    await _rebuildSeamlessQueuePreservingPlayback(newQueue, updatedCurrentIdx);
    _syncAudioHandlerQueue(newQueue);
    await _persistSession();
  }

  /// Appends [trackPath] to the end of the queue (moving it if already present).
  Future<void> addToQueue(String trackPath) => addTracksToQueue([trackPath]);

  /// Appends [trackPaths] to the end of the queue (removing any existing
  /// duplicate occurrences first, without interrupting current playback).
  Future<void> addTracksToQueue(List<String> trackPaths) async {
    final seen = <String>{};
    final deduped = <String>[];
    for (final path in trackPaths) {
      if (seen.add(path)) deduped.add(path);
    }
    if (deduped.isEmpty) return;

    final currentPath = _snapshot.currentTrackPath;
    if (currentPath == null || _snapshot.queue.isEmpty) {
      await playAll(deduped);
      return;
    }

    final toAppend = deduped.where((p) => p != currentPath).toList();
    if (toAppend.isEmpty) return;

    final removeSet = toAppend.toSet();
    _originalQueue = List<String>.of(_originalQueue)
      ..removeWhere(removeSet.contains)
      ..addAll(toAppend);

    final newQueue = List<String>.of(_snapshot.queue)
      ..removeWhere(removeSet.contains)
      ..addAll(toAppend);
    final updatedCurrentIdx = max(0, newQueue.indexOf(currentPath));

    _updateSnapshot(
      _snapshot.copyWith(queue: newQueue, queueIndex: updatedCurrentIdx),
    );
    await _rebuildSeamlessQueuePreservingPlayback(newQueue, updatedCurrentIdx);
    _syncAudioHandlerQueue(newQueue);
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
    unawaited(player.play());
    _syncAudioHandler();
  }

  Future<void> pause() async {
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

  Future<void> togglePlayPause() async {
    if (_snapshot.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stop() async {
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
    } else {
      _updateSnapshot(_snapshot.copyWith(isPlaying: true));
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
    final now = DateTime.now();
    final isDoubleTap = _lastPrevTapAt != null &&
        now.difference(_lastPrevTapAt!) < const Duration(milliseconds: 800);
    _lastPrevTapAt = now;

    if (!isDoubleTap &&
        _snapshot.positionSeconds > kSmartPrevThresholdSeconds) {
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
        currentTrackPath: () => currentPath,
      ),
    );
    await _rebuildSeamlessQueuePreservingPlayback(nextQueue, nextIdx);
    _syncAudioHandlerQueue(nextQueue);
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
    // Apply volume immediately without waiting for DB persistence.
    if (_mkPlayer != null) {
      unawaited(_mkPlayer!.setVolume(v * 100.0));
    } else {
      unawaited(_player?.setVolume(v));
    }
    unawaited(_persistSession());
  }

  static const MethodChannel _mobileAudioChannel = MethodChannel(
    'com.auraplayer/audio_output',
  );

  /// Opens native OS audio output settings/picker on Android & iOS.
  Future<bool> openAndroidOutputSwitcher() async {
    if (!_enableNativeAudio || (!Platform.isAndroid && !Platform.isIOS)) {
      return false;
    }
    try {
      final ok = await _mobileAudioChannel.invokeMethod<bool>(
        'openSystemOutputSwitcher',
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Queries connected audio output devices on Android/iOS via MethodChannel.
  Future<void> refreshMobileAudioDevices() async {
    if (!_enableNativeAudio || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      final raw = await _mobileAudioChannel.invokeListMethod<dynamic>(
        'getOutputDevices',
      );
      if (raw == null) return;
      final mapped = <AudioOutputDeviceInfo>[];
      for (final item in raw) {
        if (item is Map) {
          final name = item['name']?.toString() ?? '';
          final desc = item['description']?.toString() ?? '';
          if (name.isNotEmpty && desc.isNotEmpty) {
            mapped.add(AudioOutputDeviceInfo(name: name, description: desc));
          }
        }
      }
      _updateSnapshot(_snapshot.copyWith(availableAudioDevices: mapped));
    } on MissingPluginException {
      // Ignored in tests or unsupported environments.
    } catch (_) {}
  }

  /// Routes audio playback to [deviceName] (`'auto'` for System Default)
  /// and persists the selection.
  Future<void> setAudioDevice(String deviceName) async {
    _updateSnapshot(_snapshot.copyWith(audioOutputDevice: deviceName));
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      if (deviceName == 'auto' || deviceName == 'default') {
        await mkPlayer.setAudioDevice(mk.AudioDevice.auto());
      } else {
        final match = mkPlayer.state.audioDevices
            .where((d) => d.name == deviceName)
            .firstOrNull;
        await mkPlayer.setAudioDevice(match ?? mk.AudioDevice.auto());
      }
    } else if (_enableNativeAudio && (Platform.isAndroid || Platform.isIOS)) {
      try {
        await _mobileAudioChannel.invokeMethod<bool>('setOutputDevice', {
          'name': deviceName,
        });
      } catch (_) {}
    }
    unawaited(_persistSession());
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

  /// Slides the 2-slot mpv gapless window after mpv auto-advances to slot 1:
  /// removes finished slot 0 (keeping active audio untouched) and appends the
  /// newly resolved next track into slot 1.
  Future<void> _slideDesktopWindowAfterPromote(int promotedIdx) async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || _disposed) return;
    _isSyncingWindow = true;
    try {
      if (mkPlayer.state.playlist.medias.length > 1 &&
          mkPlayer.state.playlist.index >= 1) {
        await mkPlayer.remove(0);
      }
      final nextIdx = _computeNextIndex(promotedIdx);
      _mkPreQueuedIndex = nextIdx;
      _mkPreQueuedUri = (nextIdx != null && nextIdx < _snapshot.queue.length)
          ? Uri.file(_snapshot.queue[nextIdx]).toString()
          : null;
      if (_mkPreQueuedUri != null) {
        await mkPlayer.add(mk.Media(_mkPreQueuedUri!));
      }
    } catch (_) {
    } finally {
      _isSyncingWindow = false;
    }
  }

  /// Syncs ONLY slot 1 (the pre-queued next track) in mpv without ever calling
  /// open(), pause(), or seek() on the actively playing track in slot 0.
  Future<void> _syncDesktopNextSlot() async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || _disposed || _snapshot.queue.isEmpty) return;
    _isSyncingWindow = true;
    try {
      while (mkPlayer.state.playlist.medias.length > 1) {
        await mkPlayer.remove(mkPlayer.state.playlist.medias.length - 1);
      }
      final nextIdx = _computeNextIndex(_snapshot.queueIndex);
      _mkPreQueuedIndex = nextIdx;
      _mkPreQueuedUri = (nextIdx != null && nextIdx < _snapshot.queue.length)
          ? Uri.file(_snapshot.queue[nextIdx]).toString()
          : null;
      if (_mkPreQueuedUri != null) {
        await mkPlayer.add(mk.Media(_mkPreQueuedUri!));
      }
    } catch (_) {
    } finally {
      _isSyncingWindow = false;
    }
  }

  Future<void> _loadPlayerQueue(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
    required bool autoPlay,
  }) async {
    final reqId = ++_playRequestId;
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      if (paths.isEmpty || initialIndex < 0 || initialIndex >= paths.length) {
        return;
      }
      _isLoadingQueue = true;
      _isSyncingWindow = true;
      final targetVol = _snapshot.isMuted
          ? 0.0
          : _snapshot.volume.clamp(0.0, 1.0).toDouble() * 100.0;
      try {
        await mkPlayer.setVolume(0.0);
        await mkPlayer.stop();
        if (reqId != _playRequestId || _disposed) return;

        final currentUri = Uri.file(paths[initialIndex]).toString();
        _mkPreQueuedIndex = null;
        _mkPreQueuedUri = null;

        await mkPlayer.open(
          mk.Playlist([mk.Media(currentUri)], index: 0),
          play: false,
        );
        if (reqId != _playRequestId || _disposed) return;

        if (initialPosition > Duration.zero) {
          if (mkPlayer.state.duration <= Duration.zero) {
            try {
              await mkPlayer.stream.duration
                  .firstWhere((d) => d > Duration.zero)
                  .timeout(const Duration(seconds: 3));
            } catch (_) {}
          }
          if (reqId != _playRequestId || _disposed) return;
          await mkPlayer.seek(initialPosition);
        }
        await mkPlayer.setVolume(targetVol);

        // Append slot 1 ONLY after open() completes cleanly.
        final nextIdx = _computeNextIndex(initialIndex);
        if (reqId == _playRequestId &&
            !_disposed &&
            nextIdx != null &&
            nextIdx < paths.length) {
          final nextUri = Uri.file(paths[nextIdx]).toString();
          _mkPreQueuedIndex = nextIdx;
          _mkPreQueuedUri = nextUri;
          await mkPlayer.add(mk.Media(nextUri));
        }
      } catch (e) {
        await mkPlayer.setVolume(targetVol);
        if (reqId == _playRequestId) {
          _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
        }
        return;
      } finally {
        if (reqId == _playRequestId) {
          _isLoadingQueue = false;
          _isSyncingWindow = false;
        }
      }
      if (autoPlay && reqId == _playRequestId && !_disposed) {
        unawaited(mkPlayer.play());
      }
      return;
    }

    final player = _player;
    if (player == null) {
      _updateSnapshot(_snapshot.copyWith(isPlaying: autoPlay));
      return;
    }
    _isLoadingQueue = true;
    final targetVolume =
        _snapshot.isMuted ? 0.0 : _snapshot.volume.clamp(0.0, 1.0).toDouble();
    try {
      // Mute & stop before replacing sources so the backend flushes any stale
      // buffered frames and can NEVER bleed track #0 audio before seeking to
      // `initialIndex`.
      await player.setVolume(0.0);
      await player.stop();
      final sources = paths
          .map((filePath) => AudioSource.file(filePath, tag: filePath))
          .toList();
      await player.setAudioSources(
        sources,
        initialIndex: initialIndex,
        initialPosition: initialPosition,
        preload: true,
      );
      if (player.currentIndex != initialIndex ||
          initialPosition != Duration.zero) {
        await player.seek(initialPosition, index: initialIndex);
      }
      await player.setVolume(targetVolume);
    } catch (e) {
      await player.setVolume(targetVolume);
      _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
      return;
    } finally {
      _isLoadingQueue = false;
    }

    if (autoPlay) {
      unawaited(player.play());
    }
  }

  Future<void> _rebuildSeamlessQueuePreservingPlayback(
    List<String> updatedQueue,
    int currentIdx,
  ) async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null && updatedQueue.isNotEmpty) {
      await _syncDesktopNextSlot();
      return;
    }
    final player = _player;
    if (player == null || updatedQueue.isEmpty) return;
    _isLoadingQueue = true;
    try {
      final curJaIdx = player.currentIndex ?? -1;
      final oldLen = player.sequenceState.effectiveSequence.length;
      if (curJaIdx >= 0 && curJaIdx < oldLen) {
        if (curJaIdx > 0) {
          await player.moveAudioSource(curJaIdx, 0);
        }
        if (oldLen > 1) {
          await player.removeAudioSourceRange(1, oldLen);
        }
        if (currentIdx > 0) {
          final before = updatedQueue
              .sublist(0, currentIdx)
              .map((p) => AudioSource.file(p, tag: p))
              .toList();
          await player.insertAudioSources(0, before);
        }
        if (currentIdx + 1 < updatedQueue.length) {
          final after = updatedQueue
              .sublist(currentIdx + 1)
              .map((p) => AudioSource.file(p, tag: p))
              .toList();
          await player.addAudioSources(after);
        }
      }
    } catch (_) {
      // Fallback: keep current playback uninterrupted.
    } finally {
      _isLoadingQueue = false;
    }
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

  /// Immediately removes [deletedPaths] from the queue and skips to the next
  /// valid track if the currently active track was deleted from disk.
  Future<void> handleDeletedTracks(List<String> deletedPaths) async {
    if (_disposed || deletedPaths.isEmpty) return;
    final deletedNorm = deletedPaths.map(_normPath).toSet();

    _originalQueue.removeWhere((path) => deletedNorm.contains(_normPath(path)));
    final nextQueue = _snapshot.queue
        .where((path) => !deletedNorm.contains(_normPath(path)))
        .toList();

    final current = _snapshot.currentTrackPath;
    final currentDeleted =
        current != null && deletedNorm.contains(_normPath(current));

    if (!currentDeleted) {
      if (nextQueue.length != _snapshot.queue.length) {
        final nextIdx = current != null ? nextQueue.indexOf(current) : -1;
        _updateSnapshot(
          _snapshot.copyWith(queue: nextQueue, queueIndex: nextIdx),
        );
        await _persistSession();
      }
      return;
    }

    if (nextQueue.isEmpty) {
      await stop();
      _updateSnapshot(
        _snapshot.copyWith(
          queue: const [],
          queueIndex: -1,
          currentTrackPath: () => null,
          errorMessage: () => 'Current track was deleted from disk',
        ),
      );
      await _persistSession();
      return;
    }

    final targetIdx = _snapshot.queueIndex.clamp(0, nextQueue.length - 1);
    _updateSnapshot(
      _snapshot.copyWith(
        queue: nextQueue,
        queueIndex: targetIdx,
        errorMessage: () =>
            'Current track was deleted from disk — skipped to next track',
      ),
    );
    await playQueueIndex(targetIdx);
  }

  Future<void> _handleMissingTrack(String path) async {
    await _database.deleteTrack(path);
    _onMissingTrack?.call(path);
    _originalQueue.remove(path);
    final nextQueue = List<String>.of(_snapshot.queue)..remove(path);
    final nextIdx = _snapshot.currentTrackPath == path
        ? -1
        : (_snapshot.currentTrackPath != null
            ? nextQueue.indexOf(_snapshot.currentTrackPath!)
            : -1);
    _updateSnapshot(
      _snapshot.copyWith(
        queue: nextQueue,
        queueIndex: nextIdx,
        currentTrackPath: _snapshot.currentTrackPath == path
            ? () => null
            : null,
        errorMessage: () => 'Track file not found — removed from library',
      ),
    );
    await _persistSession();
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
        audioOutputDevice: _snapshot.audioOutputDevice,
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
