part of 'playback_controller.dart';

/// Platform backend initialization, audio output routing, and seamless queue loading.
extension PlaybackBackendBridge on PlaybackController {
  Future<void> _initDesktopMediaKit(
    SavedPlayerState saved, {
    bool exclusiveAudioMode = false,
  }) async {
    final mkPlayer = mk.Player();
    _mkPlayer = mkPlayer;
    if (mkPlayer.platform is mk.NativePlayer) {
      final native = mkPlayer.platform as mk.NativePlayer;
      // Enforce bit-transparent libmpv pipeline across Windows, macOS, Linux.
      await native.setProperty('replaygain', 'no');
      await native.setProperty('audio-pitch-correction', 'no');
      await native.setProperty('gapless-audio', 'yes');
      await native.setProperty('prefetch-playlist', 'no');
      await native.setProperty('audio-buffer', '0.1');
      await native.setProperty('audio-stream-silence', 'yes');
      if (exclusiveAudioMode) {
        final ok = await _applyExclusiveProperties(native, enabled: true);
        if (!ok) {
          await _applyExclusiveProperties(native, enabled: false);
        }
      }
    }
    await mkPlayer.setRate(1.0);
    await mkPlayer.setVolume(saved.volume.clamp(0.0, 1.0) * 100.0);
    // Keep mpv in PlaylistMode.none; Dart's 2-slot sliding window manages
    // Repeat Off / All / One deterministically with zero index desync.
    await mkPlayer.setPlaylistMode(mk.PlaylistMode.none);

    _subscriptions.add(
      mkPlayer.stream.playing.listen((playing) {
        if (_isLoadingQueue || _isSyncingWindow) return;
        if (playing && mkPlayer.state.duration > Duration.zero) {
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
      mkPlayer.stream.position.listen((pos) {
        if (_isLoadingQueue) return;
        if (pos > Duration.zero) {
          _consecutivePlaybackErrors = 0;
        }
        if (!_isSyncingWindow &&
            mkPlayer.state.playlist.index == 1 &&
            _mkPreQueuedIndex != null) {
          _handleDesktopPlaylistUpdate(mkPlayer.state.playlist);
        }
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
      mkPlayer.stream.playlist.listen(_handleDesktopPlaylistUpdate),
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
            unawaited(
              playQueueIndex(
                nextIdx,
                transition: TrackTransitionDirection.forward,
              ),
            );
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

    _subscriptions.add(
      mkPlayer.stream.error.listen((error) {
        if (_disposed || _isRecoveringMissing || _isHandlingPlaybackError) {
          return;
        }
        final current = _snapshot.currentTrackPath;
        if (current == null) return;
        _schedulePlaybackErrorConfirmation(current, error);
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

  Future<bool> _applyExclusiveProperties(
    mk.NativePlayer native, {
    required bool enabled,
  }) async {
    try {
      await native.setProperty('audio-exclusive', enabled ? 'yes' : 'no');
      if (Platform.isMacOS) {
        await native.setProperty(
          'coreaudio-change-physical-format',
          enabled ? 'yes' : 'no',
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Toggles Desktop Exclusive / Bit-Perfect audio output mode with mandatory
  /// safe fallback: if the audio device rejects exclusive mode (busy or
  /// unsupported), automatically reverts to Shared mode (`audio-exclusive=no`)
  /// so playback continues uninterrupted and returns `false`.
  Future<bool> setExclusiveAudioMode(bool enabled) async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || mkPlayer.platform is! mk.NativePlayer) {
      return true;
    }
    final native = mkPlayer.platform as mk.NativePlayer;
    final wasPlaying = _snapshot.isPlaying;
    final currentPos = livePlayerPosition;
    final currentIdx = _snapshot.queueIndex;
    final currentQueue = List<String>.of(_snapshot.queue);

    if (!enabled) {
      await _applyExclusiveProperties(native, enabled: false);
      if (currentQueue.isNotEmpty &&
          currentIdx >= 0 &&
          currentIdx < currentQueue.length) {
        await _loadPlayerQueue(
          currentQueue,
          initialIndex: currentIdx,
          initialPosition: currentPos,
          autoPlay: wasPlaying,
        );
      }
      return true;
    }

    var exclusiveError = false;
    final errSub = mkPlayer.stream.error.listen((msg) {
      final lower = msg.toLowerCase();
      if (lower.contains('audio') ||
          lower.contains('exclusive') ||
          lower.contains('wasapi') ||
          lower.contains('coreaudio') ||
          lower.contains('alsa') ||
          lower.contains('ao')) {
        exclusiveError = true;
      }
    });

    try {
      final applied = await _applyExclusiveProperties(native, enabled: true);
      if (!applied) {
        await _applyExclusiveProperties(native, enabled: false);
        return false;
      }

      if (currentQueue.isNotEmpty &&
          currentIdx >= 0 &&
          currentIdx < currentQueue.length) {
        await _loadPlayerQueue(
          currentQueue,
          initialIndex: currentIdx,
          initialPosition: currentPos,
          autoPlay: wasPlaying,
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }

      if (exclusiveError) {
        await _applyExclusiveProperties(native, enabled: false);
        if (currentQueue.isNotEmpty &&
            currentIdx >= 0 &&
            currentIdx < currentQueue.length) {
          await _loadPlayerQueue(
            currentQueue,
            initialIndex: currentIdx,
            initialPosition: currentPos,
            autoPlay: wasPlaying,
          );
        }
        return false;
      }
      return true;
    } catch (_) {
      await _applyExclusiveProperties(native, enabled: false);
      if (currentQueue.isNotEmpty &&
          currentIdx >= 0 &&
          currentIdx < currentQueue.length) {
        await _loadPlayerQueue(
          currentQueue,
          initialIndex: currentIdx,
          initialPosition: currentPos,
          autoPlay: wasPlaying,
        );
      }
      return false;
    } finally {
      await errSub.cancel();
    }
  }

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

  /// Opens native OS audio output settings/picker on Android & iOS.
  Future<bool> openAndroidOutputSwitcher() async {
    if (!_enableNativeAudio || (!Platform.isAndroid && !Platform.isIOS)) {
      return false;
    }
    try {
      final ok = await PlaybackController._mobileAudioChannel.invokeMethod<bool>(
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
      final raw = await PlaybackController._mobileAudioChannel.invokeListMethod<dynamic>(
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
        await PlaybackController._mobileAudioChannel.invokeMethod<bool>('setOutputDevice', {
          'name': deviceName,
        });
      } catch (_) {}
    }
    unawaited(_persistSession());
  }

  /// Slides the 2-slot mpv gapless window after mpv auto-advances to slot 1:
  /// removes finished slot 0 (keeping active audio untouched) and appends the
  /// newly resolved next track into slot 1.
  Future<void> _slideDesktopWindowAfterPromote(int promotedIdx) async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || _disposed) return;
    if (_isSyncingWindow) {
      _windowSyncPending = true;
      return;
    }
    final token = ++_windowSyncToken;
    _isSyncingWindow = true;
    try {
      if (mkPlayer.state.playlist.medias.length > 1 &&
          mkPlayer.state.playlist.index >= 1) {
        await mkPlayer.remove(0);
      }
      if (token != _windowSyncToken || _disposed) return;
      final nextIdx = _computeNextIndex(promotedIdx);
      _mkPreQueuedIndex = nextIdx;
      if (nextIdx != null && nextIdx < _snapshot.queue.length) {
        final nextMedia = mk.Media(Uri.file(_snapshot.queue[nextIdx]).toString());
        _mkPreQueuedUri = nextMedia.uri;
        await mkPlayer.add(nextMedia);
      } else {
        _mkPreQueuedUri = null;
      }
    } catch (_) {
    } finally {
      if (token == _windowSyncToken) {
        _isSyncingWindow = false;
      }
    }
    if (_windowSyncPending && !_isLoadingQueue && !_disposed) {
      _windowSyncPending = false;
      await _syncDesktopNextSlot();
      return;
    }
    if (!_disposed &&
        mkPlayer.state.playlist.index == 1 &&
        _mkPreQueuedIndex != null) {
      _handleDesktopPlaylistUpdate(mkPlayer.state.playlist);
    }
  }

  /// Syncs ONLY slot 1 (the pre-queued next track) in mpv without ever calling
  /// open(), pause(), or seek() on the actively playing track in slot 0.
  Future<void> _syncDesktopNextSlot() async {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || _disposed || _snapshot.queue.isEmpty) return;
    if (_isSyncingWindow) {
      _windowSyncPending = true;
      return;
    }
    final token = ++_windowSyncToken;
    _isSyncingWindow = true;
    try {
      while (mkPlayer.state.playlist.medias.length > 1) {
        await mkPlayer.remove(mkPlayer.state.playlist.medias.length - 1);
        if (token != _windowSyncToken || _disposed) return;
      }
      final nextIdx = _computeNextIndex(_snapshot.queueIndex);
      _mkPreQueuedIndex = nextIdx;
      if (nextIdx != null && nextIdx < _snapshot.queue.length) {
        final nextMedia = mk.Media(Uri.file(_snapshot.queue[nextIdx]).toString());
        _mkPreQueuedUri = nextMedia.uri;
        await mkPlayer.add(nextMedia);
      } else {
        _mkPreQueuedUri = null;
      }
    } catch (_) {
    } finally {
      if (token == _windowSyncToken) {
        _isSyncingWindow = false;
      }
    }
    if (_windowSyncPending && !_isLoadingQueue && !_disposed) {
      _windowSyncPending = false;
      await _syncDesktopNextSlot();
    }
  }

  /// Explicitly stops and replaces the active audio stream on `media_kit` or
  /// `just_audio` with `paths[initialIndex]` at `Duration.zero`, flushing any
  /// buffered audio from a deleted track and enforcing [autoPlay] (`play()` vs
  /// `pause()`).
  Future<void> _forceReloadActiveTrackOnBackend(
    List<String> paths, {
    required int initialIndex,
    required bool autoPlay,
  }) async {
    if (paths.isEmpty || initialIndex < 0 || initialIndex >= paths.length) {
      await _forceStopBackend();
      return;
    }
    _windowSyncToken++;
    _windowSyncPending = false;
    await _onBackendReloadForTest?.call(
      paths[initialIndex],
      autoPlay: autoPlay,
    );

    if (!_enableNativeAudio) {
      _updateSnapshot(
        _snapshot.copyWith(positionSeconds: 0.0, isPlaying: autoPlay),
      );
      return;
    }

    final reqId = ++_playRequestId;
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      _isLoadingQueue = true;
      _isSyncingWindow = true;
      final targetVol = _snapshot.isMuted
          ? 0.0
          : _snapshot.volume.clamp(0.0, 1.0).toDouble() * 100.0;
      try {
        await mkPlayer.setVolume(0.0);
        await mkPlayer.pause();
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

        await mkPlayer.setVolume(targetVol);

        final nextIdx = _computeNextIndex(initialIndex);
        if (reqId == _playRequestId &&
            !_disposed &&
            nextIdx != null &&
            nextIdx < paths.length) {
          final nextMedia = mk.Media(Uri.file(paths[nextIdx]).toString());
          _mkPreQueuedIndex = nextIdx;
          _mkPreQueuedUri = nextMedia.uri;
          await mkPlayer.add(nextMedia);
        }
      } catch (e) {
        await mkPlayer.setVolume(targetVol);
        if (reqId == _playRequestId && !_disposed) {
          _schedulePlaybackErrorConfirmation(paths[initialIndex], e);
        }
        return;
      } finally {
        if (reqId == _playRequestId) {
          _isLoadingQueue = false;
          _isSyncingWindow = false;
        }
      }
      if (reqId == _playRequestId && !_disposed) {
        if (autoPlay) {
          await mkPlayer.play();
        } else {
          await mkPlayer.pause();
        }
      }
      return;
    }

    final player = _player;
    if (player == null) {
      _updateSnapshot(
        _snapshot.copyWith(positionSeconds: 0.0, isPlaying: autoPlay),
      );
      return;
    }
    _isLoadingQueue = true;
    final targetVolume =
        _snapshot.isMuted ? 0.0 : _snapshot.volume.clamp(0.0, 1.0).toDouble();
    try {
      await player.setVolume(0.0);
      if (reqId != _playRequestId || _disposed) return;
      await player.stop();
      if (reqId != _playRequestId || _disposed) return;
      final sources = paths
          .map((filePath) => AudioSource.file(filePath, tag: filePath))
          .toList();
      await player.setAudioSources(
        sources,
        initialIndex: initialIndex,
        initialPosition: Duration.zero,
        preload: true,
      );
      if (reqId != _playRequestId || _disposed) return;
      await player.seek(Duration.zero, index: initialIndex);
      if (reqId != _playRequestId || _disposed) return;
      await player.setVolume(targetVolume);
      if (autoPlay) {
        unawaited(AudioSession.instance.then((s) => s.setActive(true)));
      unawaited(player.play());
      } else {
        await player.pause();
      }
    } catch (e) {
      if (reqId == _playRequestId && !_disposed) {
        await player.setVolume(targetVolume);
        _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
      }
    } finally {
      if (reqId == _playRequestId) {
        _isLoadingQueue = false;
      }
    }
  }

  /// Explicitly stops the underlying audio engine (`media_kit` / `just_audio`)
  /// so no buffered audio can continue playing when the queue becomes empty.
  Future<void> _forceStopBackend() async {
    await stop();
    await _onBackendStopForTest?.call();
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
          final nextMedia = mk.Media(Uri.file(paths[nextIdx]).toString());
          _mkPreQueuedIndex = nextIdx;
          _mkPreQueuedUri = nextMedia.uri;
          await mkPlayer.add(nextMedia);
        }
      } catch (e) {
        await mkPlayer.setVolume(targetVol);
        if (reqId == _playRequestId && !_disposed) {
          _schedulePlaybackErrorConfirmation(paths[initialIndex], e);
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
      if (reqId != _playRequestId || _disposed) return;
      await player.stop();
      if (reqId != _playRequestId || _disposed) return;
      final sources = paths
          .map((filePath) => AudioSource.file(filePath, tag: filePath))
          .toList();
      await player.setAudioSources(
        sources,
        initialIndex: initialIndex,
        initialPosition: initialPosition,
        preload: true,
      );
      if (reqId != _playRequestId || _disposed) return;
      if (player.currentIndex != initialIndex ||
          initialPosition != Duration.zero) {
        await player.seek(initialPosition, index: initialIndex);
        if (reqId != _playRequestId || _disposed) return;
      }
      await player.setVolume(targetVolume);
    } catch (e) {
      if (reqId == _playRequestId && !_disposed) {
        await player.setVolume(targetVolume);
        _schedulePlaybackErrorConfirmation(paths[initialIndex], e);
      }
      return;
    } finally {
      if (reqId == _playRequestId) {
        _isLoadingQueue = false;
      }
    }

    if (autoPlay && reqId == _playRequestId && !_disposed) {
      unawaited(AudioSession.instance.then((s) => s.setActive(true)));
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

  /// Promotes the pre-queued desktop slot 1 track when mpv auto-advances,
  /// updating UI snapshot, OS media controls, lyrics/handler, play stats, and session.
  void _handleDesktopPlaylistUpdate(mk.Playlist pl) {
    final mkPlayer = _mkPlayer;
    if (mkPlayer == null || _isLoadingQueue || _isSyncingWindow || _disposed) {
      return;
    }
    if (pl.index < 0 || pl.index >= pl.medias.length) return;
    final activeUri = pl.medias[pl.index].uri;
    final currentPath = _snapshot.currentTrackPath;
    final currentUri = currentPath != null
        ? mk.Media(Uri.file(currentPath).toString()).uri
        : null;

    // Ignore index-0 shift notifications when active media is still currentTrack.
    if (pl.index == 0 &&
        activeUri == currentUri &&
        _snapshot.repeatMode != AuraRepeatMode.one) {
      return;
    }

    // Promote whenever mpv advances into pre-queued slot 1.
    if (pl.index == 1 && _mkPreQueuedIndex != null) {
      final matchesUri =
          _mkPreQueuedUri == null || activeUri == _mkPreQueuedUri;
      if (!matchesUri) return;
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
            transitionDirection: TrackTransitionDirection.forward,
            transitionId: _snapshot.transitionId + 1,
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

  /// Debounces backend error events (350ms) and verifies that playback has not
  /// actually started or progressed before treating [trackPath] as fatally
  /// corrupted, preventing false positives from non-fatal `libmpv` warnings on
  /// Windows.
  void _schedulePlaybackErrorConfirmation(String trackPath, Object error) {
    final capturedRequestId = _playRequestId;
    final initialPos = livePlayerPosition;
    unawaited(() async {
      if (_disposed || _isRecoveringMissing || _isHandlingPlaybackError) return;
      if (!await _checkFileExists(trackPath)) {
        await _recoverFromMissingPaths([trackPath]);
        return;
      }

      await Future<void>.delayed(const Duration(milliseconds: 350));

      if (_disposed || _isRecoveringMissing || _isHandlingPlaybackError) return;
      if (_playRequestId != capturedRequestId) return;
      final activePath = _snapshot.currentTrackPath;
      if (activePath == null || !pathsEqual(activePath, trackPath)) return;

      if (_isLoadingQueue) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed ||
            _isLoadingQueue ||
            _isRecoveringMissing ||
            _isHandlingPlaybackError ||
            _playRequestId != capturedRequestId) {
          return;
        }
        final recheckedActive = _snapshot.currentTrackPath;
        if (recheckedActive == null || !pathsEqual(recheckedActive, trackPath)) {
          return;
        }
      }

      final mkPlayer = _mkPlayer;
      if (mkPlayer != null) {
        final pos = mkPlayer.state.position;
        final dur = mkPlayer.state.duration;
        final isHealthyStream = pos > initialPos ||
            pos > Duration.zero ||
            (mkPlayer.state.playing && dur > Duration.zero);
        if (isHealthyStream) return;
      } else {
        final player = _player;
        if (player != null) {
          final pos = player.position;
          final isHealthyStream = pos > initialPos ||
              pos > Duration.zero ||
              (player.playing &&
                  player.processingState == ProcessingState.ready);
          if (isHealthyStream) return;
        }
      }

      await _handleConfirmedCorruptedTrack(trackPath, error);
    }());
  }

  /// Handles a confirmed corrupted/unplayable audio file:
  /// 1. Records its normalized path in `unplayablePaths`.
  /// 2. Removes it from `queue` and `_originalQueue`.
  /// 3. Emits a clear red error notification message (`errorMessage` + `errorId`).
  /// 4. Closes/resets the player if the queue is now empty, or auto-advances
  ///    to the next track (capped at 3 consecutive failures).
  Future<void> _handleConfirmedCorruptedTrack(
    String failedPath,
    Object error,
  ) async {
    if (_disposed || _isHandlingPlaybackError) return;
    _isHandlingPlaybackError = true;
    try {
      final track = _trackLookup(failedPath);
      final title = (track?.title.isNotEmpty ?? false)
          ? track!.title
          : p.basename(failedPath);
      final message =
          'Unable to play "$title" — corrupted or unsupported audio file';

      final failedKey = normalizePathKey(failedPath);
      final nextUnplayable = Set<String>.of(_snapshot.unplayablePaths)
        ..add(failedKey);

      final oldIndex = _snapshot.queueIndex;
      _originalQueue.removeWhere((path) => normalizePathKey(path) == failedKey);
      final nextQueue = _snapshot.queue
          .where((path) => normalizePathKey(path) != failedKey)
          .toList();

      _consecutivePlaybackErrors++;

      if (nextQueue.isEmpty) {
        _originalQueue.clear();
        await _forceStopBackend();
        _updateSnapshot(
          _snapshot.copyWith(
            queue: const [],
            queueIndex: -1,
            currentTrackPath: () => null,
            positionSeconds: 0.0,
            durationSeconds: 0.0,
            isPlaying: false,
            unplayablePaths: Set.unmodifiable(nextUnplayable),
            errorMessage: () => message,
            errorId: _snapshot.errorId + 1,
          ),
        );
        _syncAudioHandlerQueue(const []);
        _audioHandler?.syncMediaItem(null);
        await _osMediaControls.updateTrack(null);
        _syncAudioHandler(processingStateOverride: AudioProcessingState.idle);
        await _persistSession();
        return;
      }

      int? targetIdx;
      if (oldIndex >= 0 && oldIndex < nextQueue.length) {
        targetIdx = oldIndex;
      } else if (_snapshot.repeatMode == AuraRepeatMode.all) {
        targetIdx = 0;
      }

      final canAutoAdvance = targetIdx != null &&
          _consecutivePlaybackErrors <
              PlaybackController._maxConsecutivePlaybackErrors;

      if (canAutoAdvance) {
        _updateSnapshot(
          _snapshot.copyWith(
            queue: nextQueue,
            unplayablePaths: Set.unmodifiable(nextUnplayable),
            errorMessage: () => message,
            errorId: _snapshot.errorId + 1,
          ),
        );
        _syncAudioHandlerQueue(nextQueue);
        await playQueueIndex(
          targetIdx,
          transition: TrackTransitionDirection.forward,
          isErrorAutoAdvance: true,
        );
      } else {
        final fallbackIdx = oldIndex.clamp(0, nextQueue.length - 1);
        final fallbackPath = nextQueue[fallbackIdx];
        final fallbackTrack = _trackLookup(fallbackPath);
        await _forceStopBackend();
        _updateSnapshot(
          _snapshot.copyWith(
            queue: nextQueue,
            queueIndex: fallbackIdx,
            currentTrackPath: () => fallbackPath,
            positionSeconds: 0.0,
            durationSeconds: fallbackTrack?.duration ?? 0.0,
            isPlaying: false,
            unplayablePaths: Set.unmodifiable(nextUnplayable),
            errorMessage: () => message,
            errorId: _snapshot.errorId + 1,
          ),
        );
        _syncAudioHandlerQueue(nextQueue);
        _audioHandler?.syncMediaItem(fallbackTrack);
        await _osMediaControls.updateTrack(fallbackTrack);
        await _osMediaControls.updatePlaybackStatus(
          isPlaying: false,
          isStopped: true,
        );
        _syncAudioHandler(processingStateOverride: AudioProcessingState.idle);
        await _persistSession();
      }
    } finally {
      _isHandlingPlaybackError = false;
    }
  }
}
