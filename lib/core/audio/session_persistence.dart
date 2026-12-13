part of 'playback_controller.dart';

/// Session save/restore helpers for [PlaybackController].
extension PlaybackSessionPersistence on PlaybackController {
  /// Immediately persists the current playback session (used on app lifecycle
  /// pause/background/detach and window close).
  Future<void> saveSessionNow() => _persistSession();

  /// Restores the persisted session queue, current track, playback modes,
  /// volume, and exact timestamp in PAUSED state across Desktop & Mobile.
  Future<void> _restoreSavedSession(SavedPlayerState saved) async {
    if (saved.queue.isEmpty) return;

    final allDbTracks = await _database.getAllTracks();
    final dbByPath = <String, Track>{for (final t in allDbTracks) t.path: t};

    final validQueue = <String>[];
    final missingPaths = <String>[];
    for (final path in saved.queue) {
      final exists = _fileExistsOverride != null
          ? await _fileExistsOverride!(path)
          : (_enableNativeAudio
              ? await File(path).exists()
              : (_trackLookup(path) != null || dbByPath.containsKey(path)));
      if (exists) {
        validQueue.add(path);
      } else {
        missingPaths.add(path);
      }
    }

    if (missingPaths.isNotEmpty) {
      for (final path in missingPaths) {
        await _database.deleteTrack(path);
        _onMissingTrack?.call(path);
      }
      await _database.removeTracksFromAllPlaylists(missingPaths);
    }

    if (validQueue.isEmpty) {
      _originalQueue.clear();
      _updateSnapshot(
        _snapshot.copyWith(
          queue: const [],
          queueIndex: -1,
          currentTrackPath: () => null,
          positionSeconds: 0.0,
          durationSeconds: 0.0,
          isPlaying: false,
        ),
      );
      await _persistSession();
      return;
    }

    final savedCurrentIdx = saved.currentTrackPath != null
        ? validQueue.indexOf(saved.currentTrackPath!)
        : -1;
    final activeTrackWasMissing = savedCurrentIdx < 0;
    final restoredIdx = activeTrackWasMissing ? 0 : savedCurrentIdx;

    final restoredPath = validQueue[restoredIdx];
    final validOriginal = saved.originalQueue
        .where((p) => validQueue.contains(p))
        .toList();
    _originalQueue = validOriginal.isNotEmpty
        ? validOriginal
        : List<String>.of(validQueue);

    final restoredTrack = _trackLookup(restoredPath) ?? dbByPath[restoredPath];
    final savedDuration = restoredTrack?.duration ?? 0.0;
    final clampedPosSec = activeTrackWasMissing
        ? 0.0
        : (savedDuration > 0
            ? saved.positionSeconds.clamp(0.0, savedDuration)
            : max(0.0, saved.positionSeconds));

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
}
