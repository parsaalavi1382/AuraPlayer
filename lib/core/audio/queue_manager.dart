part of 'playback_controller.dart';

/// Queue management, shuffle, repeat, and missing-track resolution for [PlaybackController].
extension PlaybackQueueManager on PlaybackController {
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
          _updateSnapshot(_snapshot.copyWith(errorMessage: () => e.toString()));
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
        if (nextIdx >= 0) {
          await _rebuildSeamlessQueuePreservingPlayback(nextQueue, nextIdx);
        }
        _syncAudioHandlerQueue(nextQueue);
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
    final wasCurrent = _snapshot.currentTrackPath == path;
    _originalQueue.remove(path);
    final nextQueue = List<String>.of(_snapshot.queue)..remove(path);

    if (wasCurrent) {
      if (nextQueue.isEmpty) {
        await stop();
        _updateSnapshot(
          _snapshot.copyWith(
            queue: const [],
            queueIndex: -1,
            currentTrackPath: () => null,
            positionSeconds: 0.0,
            durationSeconds: 0.0,
            errorMessage: () => 'Track file not found — removed from library',
          ),
        );
        await _osMediaControls.updateTrack(null);
        _audioHandler?.syncQueue(const []);
        _audioHandler?.syncMediaItem(null);
        _syncAudioHandler(processingStateOverride: AudioProcessingState.idle);
        await _persistSession();
        return;
      }

      final targetIdx = _snapshot.queueIndex.clamp(0, nextQueue.length - 1);
      _updateSnapshot(
        _snapshot.copyWith(
          queue: nextQueue,
          queueIndex: targetIdx,
          errorMessage: () => 'Track file not found — removed from library',
        ),
      );
      await playQueueIndex(targetIdx);
      return;
    }

    final nextIdx = _snapshot.currentTrackPath != null
        ? nextQueue.indexOf(_snapshot.currentTrackPath!)
        : -1;
    _updateSnapshot(
      _snapshot.copyWith(
        queue: nextQueue,
        queueIndex: nextIdx,
        errorMessage: () => 'Track file not found — removed from library',
      ),
    );
    if (nextIdx >= 0) {
      await _rebuildSeamlessQueuePreservingPlayback(nextQueue, nextIdx);
    }
    _syncAudioHandlerQueue(nextQueue);
    await _persistSession();
  }
}
