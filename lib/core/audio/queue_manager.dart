part of 'playback_controller.dart';

/// Queue management, shuffle, repeat, and missing-track resolution for [PlaybackController].
extension PlaybackQueueManager on PlaybackController {
  /// Plays a specific index within the existing queue.
  Future<void> playQueueIndex(
    int index, {
    TrackTransitionDirection transition = TrackTransitionDirection.none,
    bool isErrorAutoAdvance = false,
  }) async {
    if (index < 0 || index >= _snapshot.queue.length) return;
    final path = _snapshot.queue[index];
    if (!isErrorAutoAdvance) {
      _consecutivePlaybackErrors = 0;
      clearUnplayablePath(path);
    }
    if (Platform.isIOS &&
        !isAudioExtensionSupportedOnPlatform(
          p.extension(path).toLowerCase(),
          isIos: true,
        )) {
      _updateSnapshot(
        _snapshot.copyWith(
          errorMessage: () =>
              'Unsupported audio format on iOS: ${p.extension(path).toLowerCase()}',
        ),
      );
      return;
    }
    if (!await _checkFileExists(path)) {
      await _recoverFromMissingPaths(
        [path],
        wasPlayingOverride: true,
        anchorIndexOverride: index,
      );
      return;
    }
    final track = _trackLookup(path);
    _updateSnapshot(
      _snapshot.copyWith(
        queueIndex: index,
        currentTrackPath: () => path,
        positionSeconds: 0.0,
        durationSeconds: track?.duration ?? 0.0,
        transitionDirection: transition,
        transitionId: _snapshot.transitionId + 1,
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
      final reqId = ++_playRequestId;
      try {
        _isLoadingQueue = true;
        if (player.sequenceState.effectiveSequence.length ==
                _snapshot.queue.length &&
            index < _snapshot.queue.length) {
          await player.seek(Duration.zero, index: index);
        } else {
          await player.setAudioSource(AudioSource.file(path, tag: path));
        }
        if (reqId != _playRequestId || _disposed) return;
        unawaited(player.play());
      } catch (e) {
        if (reqId == _playRequestId && !_disposed) {
          _schedulePlaybackErrorConfirmation(path, e);
        }
      } finally {
        if (reqId == _playRequestId) {
          _isLoadingQueue = false;
        }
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
    if (!_snapshot.shuffle) {
      _originalQueue = List<String>.of(queue);
    } else if (_originalQueue.isNotEmpty) {
      final orig = List<String>.of(_originalQueue)..remove(moved);
      if (target == 0) {
        orig.insert(0, moved);
      } else {
        final prevNeighbor = queue[target - 1];
        final anchorIdx = orig.indexOf(prevNeighbor);
        orig.insert(anchorIdx >= 0 ? anchorIdx + 1 : orig.length, moved);
      }
      _originalQueue = orig;
    }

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

  Future<void> nextTrack() async {
    if (_snapshot.queue.isEmpty) return;
    final int? nextIdx;
    if (_snapshot.repeatMode == AuraRepeatMode.one) {
      nextIdx = _snapshot.queue.length == 1
          ? 0
          : (_snapshot.queueIndex + 1) % _snapshot.queue.length;
    } else {
      nextIdx = _computeNextIndex(_snapshot.queueIndex);
    }
    if (nextIdx == null) return;
    await playQueueIndex(nextIdx, transition: TrackTransitionDirection.forward);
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
    await playQueueIndex(prevIdx, transition: TrackTransitionDirection.backward);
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

  /// Releases the active audio player's OS file handle if the currently active
  /// track is in [targetPaths] (prevents Windows sharing-violation errors when
  /// deleting the currently playing file). Keeps queue intact until deletion is
  /// confirmed via [handleDeletedTracks].
  Future<void> releaseFileHandlesIfActive(List<String> targetPaths) async {
    if (_disposed || targetPaths.isEmpty) return;
    final current = _snapshot.currentTrackPath;
    if (current == null) return;
    final targetNorm = targetPaths.map(_normPath).toSet();
    if (!targetNorm.contains(_normPath(current))) return;
    await stop();
  }

  /// Safely runs a file-mutating [action] (such as writing embedded audio tags)
  /// against [targetPath]. If [targetPath] is currently loaded in the audio
  /// engine, temporarily stops the stream to release OS file locks (critical on
  /// Windows/libmpv), executes [action], and immediately reloads the queue at
  /// the exact saved position while restoring `Playing` vs. `Paused` state.
  Future<T> runWithFileUnlocked<T>(
    String targetPath,
    Future<T> Function() action,
  ) async {
    final current = _snapshot.currentTrackPath;
    final isActive = !_disposed &&
        current != null &&
        _normPath(current) == _normPath(targetPath);

    if (!isActive || !_enableNativeAudio) {
      return action();
    }

    final wasPlaying = _snapshot.isPlaying;
    final savedPosSec = isNativePlaying
        ? livePlayerPosition.inMilliseconds / 1000.0
        : _snapshot.positionSeconds;
    final savedPos = Duration(milliseconds: (savedPosSec * 1000.0).round());
    final queueCopy = List<String>.from(_snapshot.queue);
    final savedIndex = _snapshot.queueIndex;

    await stop();
    if (Platform.isWindows) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }

    try {
      return await action();
    } finally {
      if (!_disposed &&
          queueCopy.isNotEmpty &&
          savedIndex >= 0 &&
          savedIndex < queueCopy.length) {
        await _loadPlayerQueue(
          queueCopy,
          initialIndex: savedIndex,
          initialPosition: savedPos,
          autoPlay: wasPlaying,
        );
        _updateSnapshot(
          _snapshot.copyWith(
            isPlaying: wasPlaying,
            positionSeconds: savedPosSec,
          ),
        );
        _syncAudioHandler();
      }
    }
  }

  /// Immediately removes [deletedPaths] from the queue and recovers playback
  /// cleanly using forward valid-track traversal, repeat-mode rules, and
  /// `Playing`/`Paused` state preservation.
  Future<void> handleDeletedTracks(
    List<String> deletedPaths, {
    bool? wasPlayingOverride,
  }) =>
      _recoverFromMissingPaths(
        deletedPaths,
        wasPlayingOverride: wasPlayingOverride,
      );

  /// Unified recovery routine when one or more tracks are deleted, moved, or
  /// renamed externally (or removed by in-app deletion):
  /// - Non-active missing tracks are pruned silently from the queue without
  ///   interrupting playback.
  /// - If the active track (or target [anchorIndexOverride]) is missing:
  ///   1. Captures whether playback was playing or paused (`wasPlaying`).
  ///   2. Removes missing track(s) from SQLite, all playlists/Favorites, and UI.
  ///   3. Advances forward through the queue, verifying `File.exists()` on each
  ///      candidate and pruning any additional missing tracks encountered.
  ///   4. Wraps around to index `0` ONLY when `repeatMode == AuraRepeatMode.all`
  ///      (never wraps on `off` or `one`).
  ///   5. Loads the first valid track at `Duration.zero` preserving `wasPlaying`,
  ///      or transitions cleanly to the empty-queue state if none remain.
  Future<void> _recoverFromMissingPaths(
    List<String> missingPaths, {
    bool? wasPlayingOverride,
    int? anchorIndexOverride,
  }) async {
    if (_disposed || missingPaths.isEmpty || _isRecoveringMissing) return;
    _isRecoveringMissing = true;
    try {
      final wasPlaying = wasPlayingOverride ?? _snapshot.isPlaying;
      final missingNorm = missingPaths.map(_normPath).toSet();

      for (final path in missingPaths) {
        await _database.deleteTrack(path);
        _onMissingTrack?.call(path);
      }
      await _database.removeTracksFromAllPlaylists(missingPaths);

      final oldQueue = List<String>.of(_snapshot.queue);
      final current = _snapshot.currentTrackPath;
      final currentMissing =
          current != null && missingNorm.contains(_normPath(current));
      final anchorMissing = anchorIndexOverride != null &&
          anchorIndexOverride >= 0 &&
          anchorIndexOverride < oldQueue.length;

      // Case A: Only non-active queued tracks were deleted — prune silently.
      if (!currentMissing && !anchorMissing) {
        _originalQueue
            .removeWhere((path) => missingNorm.contains(_normPath(path)));
        final nextQueue = oldQueue
            .where((path) => !missingNorm.contains(_normPath(path)))
            .toList();
        if (nextQueue.length != oldQueue.length) {
          final nextIdx = current != null ? nextQueue.indexOf(current) : -1;
          _updateSnapshot(
            _snapshot.copyWith(queue: nextQueue, queueIndex: nextIdx),
          );
          await _rebuildSeamlessQueuePreservingPlayback(nextQueue, nextIdx);
          _syncAudioHandlerQueue(nextQueue);
          await _persistSession();
        }
        return;
      }

      // Case B: Active track (or requested track) is missing — traverse forward.
      final startIdx = anchorIndexOverride ??
          (_snapshot.queueIndex >= 0
              ? _snapshot.queueIndex
              : (current != null ? oldQueue.indexOf(current) : -1));
      final canWrap = _snapshot.repeatMode == AuraRepeatMode.all;

      final candidateIndices = <int>[];
      if (startIdx >= 0 && startIdx < oldQueue.length) {
        for (var i = startIdx + 1; i < oldQueue.length; i++) {
          candidateIndices.add(i);
        }
        if (canWrap) {
          for (var i = 0; i < startIdx; i++) {
            candidateIndices.add(i);
          }
        }
      } else {
        for (var i = 0; i < oldQueue.length; i++) {
          candidateIndices.add(i);
        }
      }

      String? validPath;
      final discoveredMissing = <String>[];

      for (final idx in candidateIndices) {
        final candidate = oldQueue[idx];
        final norm = _normPath(candidate);
        if (missingNorm.contains(norm)) continue;

        final exists = await _checkFileExists(candidate);
        if (exists) {
          validPath = candidate;
          break;
        }
        missingNorm.add(norm);
        discoveredMissing.add(candidate);
      }

      if (discoveredMissing.isNotEmpty) {
        for (final path in discoveredMissing) {
          await _database.deleteTrack(path);
          _onMissingTrack?.call(path);
        }
        await _database.removeTracksFromAllPlaylists(discoveredMissing);
      }

      _originalQueue
          .removeWhere((path) => missingNorm.contains(_normPath(path)));
      final nextQueue = oldQueue
          .where((path) => !missingNorm.contains(_normPath(path)))
          .toList();

      // Fallback: no valid track found -> transition to clean empty-queue state.
      if (validPath == null || nextQueue.isEmpty) {
        await _enterEmptyQueueState();
        return;
      }

      final targetIdx = nextQueue.indexOf(validPath);
      if (targetIdx < 0) {
        await _enterEmptyQueueState();
        return;
      }

      final track = _trackLookup(validPath);
      _updateSnapshot(
        _snapshot.copyWith(
          queue: nextQueue,
          queueIndex: targetIdx,
          currentTrackPath: () => validPath,
          positionSeconds: 0.0,
          durationSeconds: track?.duration ?? 0.0,
          isPlaying: wasPlaying,
          transitionDirection: TrackTransitionDirection.forward,
          transitionId: _snapshot.transitionId + 1,
          errorMessage: () => null,
        ),
      );

      _syncAudioHandlerQueue(nextQueue);
      _audioHandler?.syncMediaItem(track);
      await _osMediaControls.updateTrack(track);

      await _forceReloadActiveTrackOnBackend(
        nextQueue,
        initialIndex: targetIdx,
        autoPlay: wasPlaying,
      );
      if (!wasPlaying) {
        _updateSnapshot(
          _snapshot.copyWith(positionSeconds: 0.0, isPlaying: false),
        );
        await _osMediaControls.updatePlaybackStatus(isPlaying: false);
      }

      _syncAudioHandler();
      await _persistSession();
    } finally {
      _isRecoveringMissing = false;
    }
  }

  /// Transitions cleanly into AuraPlayer's empty-queue / no-active-track state
  /// (stopping the audio engine, clearing queue & active track so MiniPlayer
  /// and Full Player dismiss automatically).
  Future<void> _enterEmptyQueueState() async {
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
        errorMessage: () => null,
      ),
    );
    _syncAudioHandlerQueue(const []);
    _audioHandler?.syncMediaItem(null);
    await _osMediaControls.updateTrack(null);
    _syncAudioHandler(processingStateOverride: AudioProcessingState.idle);
    await _persistSession();
  }
}
