part of 'playback_controller.dart';

/// Desktop `media_kit` (`libmpv`) initialization, exclusive audio mode, and
/// 2-slot gapless sliding window synchronization for [PlaybackController].
extension DesktopMediaKitBridge on PlaybackController {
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
        final nextMedia =
            mk.Media(Uri.file(_snapshot.queue[nextIdx]).toString());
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
        final nextMedia =
            mk.Media(Uri.file(_snapshot.queue[nextIdx]).toString());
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
}
