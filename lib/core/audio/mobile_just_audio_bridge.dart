part of 'playback_controller.dart';

/// Mobile `just_audio` + `AudioSession` initialization, active-track sync,
/// and seamless queue rebuilding for [PlaybackController].
extension MobileJustAudioBridge on PlaybackController {
  Future<void> _initMobileJustAudio(SavedPlayerState saved) async {
    // Configure pure music audio session on Android & iOS (avoiding voice
    // DSP filters on iOS and setting MUSIC/MEDIA attributes on Android).
    // `androidWillPauseWhenDucked: false` ensures incoming notification
    // sounds duck smoothly without pausing or stuttering playback.
    AudioSession? session;
    try {
      session = await AudioSession.instance;
      await session.configure(
        const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.none,
          avAudioSessionMode: AVAudioSessionMode.defaultMode,
          avAudioSessionRouteSharingPolicy:
              AVAudioSessionRouteSharingPolicy.defaultPolicy,
          avAudioSessionSetActiveOptions:
              AVAudioSessionSetActiveOptions.none,
          androidAudioAttributes: AndroidAudioAttributes(
            contentType: AndroidAudioContentType.music,
            usage: AndroidAudioUsage.media,
          ),
          androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
          androidWillPauseWhenDucked: false,
        ),
      );
    } catch (_) {}

    final player = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(seconds: 30),
          maxBufferDuration: Duration(seconds: 90),
          bufferForPlaybackDuration: Duration(milliseconds: 1500),
          bufferForPlaybackAfterRebufferDuration: Duration(seconds: 3),
        ),
      ),
      androidApplyAudioAttributes: true,
      androidAudioOffloadPreferences: const AndroidAudioOffloadPreferences(
        audioOffloadMode: AndroidAudioOffloadMode.disabled,
      ),
    );
    _player = player;
    await player.setSpeed(1.0);
    await player.setVolume(saved.volume.clamp(0.0, 1.0));
    await _applyRepeatModeToPlayer(saved.repeatMode);

    if (session != null) {
      _subscriptions.add(
        session.interruptionEventStream.listen(
          (event) => unawaited(handleAudioInterruption(event)),
        ),
      );
      _subscriptions.add(
        session.becomingNoisyEventStream.listen((_) => unawaited(pause())),
      );
    }

    _subscriptions.add(
      player.playingStream.listen((playing) {
        if (playing && !_isLoadingQueue) {
          _consecutivePlaybackErrors = 0;
        }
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
        if (pos > Duration.zero) {
          _consecutivePlaybackErrors = 0;
        }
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
      player.playbackEventStream.listen(
        (_) {},
        onError: (Object error, StackTrace _) {
          if (_disposed || _isRecoveringMissing || _isHandlingPlaybackError) {
            return;
          }
          final current = _snapshot.currentTrackPath;
          if (current == null) return;
          _schedulePlaybackErrorConfirmation(current, error);
        },
      ),
    );

    _subscriptions.add(
      player.currentIndexStream.listen((idx) {
        if (_isLoadingQueue) return;
        final taggedPath = player.sequenceState.currentSource?.tag as String?;
        _syncMobileActiveTrack(player, idx, taggedPath: taggedPath);
      }),
    );

    _subscriptions.add(
      player.sequenceStateStream.listen((seqState) {
        if (_isLoadingQueue) return;
        final taggedPath = seqState.currentSource?.tag as String?;
        _syncMobileActiveTrack(
          player,
          seqState.currentIndex,
          taggedPath: taggedPath,
        );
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

  /// Synchronizes active track metadata on mobile (`just_audio`) whenever the
  /// player's index or sequence state advances (natural completion or manual skip).
  void _syncMobileActiveTrack(
    AudioPlayer player,
    int? idx, {
    String? taggedPath,
  }) {
    if (_isLoadingQueue || _disposed || _snapshot.queue.isEmpty) return;

    int? resolvedIdx;
    String? newPath;

    if (taggedPath != null && taggedPath.isNotEmpty) {
      if (idx != null &&
          idx >= 0 &&
          idx < _snapshot.queue.length &&
          _snapshot.queue[idx] == taggedPath) {
        resolvedIdx = idx;
        newPath = taggedPath;
      } else {
        final foundIdx = _snapshot.queue.indexOf(taggedPath);
        if (foundIdx >= 0) {
          resolvedIdx = foundIdx;
          newPath = taggedPath;
        }
      }
    }

    if (newPath == null &&
        idx != null &&
        idx >= 0 &&
        idx < _snapshot.queue.length) {
      resolvedIdx = idx;
      newPath = _snapshot.queue[idx];
    }

    if (resolvedIdx == null || newPath == null) return;

    final prevPath = _snapshot.currentTrackPath;
    final prevIdx = _snapshot.queueIndex;
    if (newPath == prevPath && resolvedIdx == prevIdx) return;

    final track = _trackLookup(newPath);
    _updateSnapshot(
      _snapshot.copyWith(
        queueIndex: resolvedIdx,
        currentTrackPath: () => newPath,
        positionSeconds: 0.0,
        durationSeconds: track?.duration ?? _snapshot.durationSeconds,
        transitionDirection: TrackTransitionDirection.forward,
        transitionId: _snapshot.transitionId + 1,
      ),
    );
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
