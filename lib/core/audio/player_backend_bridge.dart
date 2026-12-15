part of 'playback_controller.dart';

/// Shared backend queue loading, force-reload, and force-stop helpers for
/// [PlaybackController].
extension PlaybackBackendBridge on PlaybackController {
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
}
