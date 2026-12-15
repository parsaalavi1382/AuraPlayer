part of 'playback_controller.dart';

/// Missing-track recovery, unplayable/corrupted-track eviction, and file-lock
/// release helpers for [PlaybackController].
extension MissingTrackRecovery on PlaybackController {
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
