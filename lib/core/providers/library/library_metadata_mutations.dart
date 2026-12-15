part of 'library_tracks_provider.dart';

/// Metadata, album-level batch tag editing, and custom artist cover mutations
/// for [LibraryNotifier].
mixin _LibraryMetadataMutations on _LibraryNotifierBase {
  /// Applies user-edited metadata and artwork immediately in SQLite and all
  /// active UI providers (`isMetadataUserEdited: true`), then either writes
  /// directly to the audio file on disk (when not currently playing) or
  /// enqueues a persistent deferred write via [PendingTagWriteService] (when
  /// currently playing) so playback and the queue are never interrupted.
  Future<({bool success, bool deferred, String? error})> saveTrackMetadata({
    required Track track,
    required MetadataPatch patch,
  }) async {
    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return (
        success: false,
        deferred: false,
        error: 'All Files Access permission is required to edit metadata.',
      );
    }

    String? nextArtworkPath = track.artworkPath;
    bool nextHasArt = track.hasEmbeddedArt;
    String? persistedCoverFile = patch.coverFilePath;
    String? newlyCopiedCoverPath;

    if (patch.updateCover) {
      if (patch.removeCover) {
        nextArtworkPath = null;
        nextHasArt = false;
        persistedCoverFile = null;
      } else if (patch.coverFilePath != null &&
          File(patch.coverFilePath!).existsSync()) {
        try {
          final cacheDir = await _db.getArtworkCacheDirectory();
          await Directory(cacheDir).create(recursive: true);
          final ext = p.extension(patch.coverFilePath!).toLowerCase();
          final safeExt = (ext == '.png' || ext == '.webp') ? ext : '.jpg';
          final dest = File(
            p.join(
              cacheDir,
              'edited_${DateTime.now().millisecondsSinceEpoch}_${track.path.hashCode.abs()}$safeExt',
            ),
          );
          await File(patch.coverFilePath!).copy(dest.path);
          nextArtworkPath = dest.path;
          persistedCoverFile = dest.path;
          newlyCopiedCoverPath = dest.path;
          nextHasArt = true;
        } catch (_) {
          nextArtworkPath = patch.coverFilePath;
          nextHasArt = true;
        }
      }
    }

    final effectivePatch = MetadataPatch(
      title: patch.title,
      artists: patch.artists,
      album: patch.album,
      albumArtists: patch.albumArtists,
      genres: patch.genres,
      year: patch.year,
      updateTrackNumber: patch.updateTrackNumber,
      trackNumber: patch.trackNumber,
      updateDiscNumber: patch.updateDiscNumber,
      discNumber: patch.discNumber,
      updateCover: patch.updateCover,
      removeCover: patch.removeCover,
      coverFilePath: persistedCoverFile,
      coverMime: patch.coverMime,
      updateEmbeddedLyrics: patch.updateEmbeddedLyrics,
      embeddedLyrics: patch.embeddedLyrics,
    );

    final activePath = ref.read(playbackStateProvider).currentTrackPath;
    final isCurrentlyPlaying =
        activePath != null && _pathsEqual(activePath, track.path);
    final isSupported = EmbeddedMetadataWriter.isSupportedPath(track.path);

    int? syncedMtimeMs;
    int? syncedFileSize;

    // 1. Write to disk FIRST (when supported and not playing) so a failed
    // write on a read-only/locked file never desyncs SQLite or deletes old
    // cached cover art.
    if (isSupported && !isCurrentlyPlaying) {
      markPathUpdating(track.path);
      try {
        await EmbeddedMetadataWriter.writeAsync(
          File(track.path),
          effectivePatch,
        );
        try {
          final stat = await File(track.path).stat();
          syncedMtimeMs = stat.modified.millisecondsSinceEpoch;
          syncedFileSize = stat.size;
        } catch (_) {}
      } catch (e) {
        if (newlyCopiedCoverPath != null) {
          try {
            final f = File(newlyCopiedCoverPath);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
        return (
          success: false,
          deferred: false,
          error: 'Could not write file tags: $e',
        );
      } finally {
        unmarkPathUpdating(track.path);
      }
    }

    // 2. Evict and clean up old cover cache only after disk write succeeds
    // (or when deferred / library-only).
    if (patch.updateCover) {
      MetadataScanner.evictArtworkCache(
        trackPath: track.path,
        artworkPath: track.artworkPath,
      );
      evictAmbientColorCache(track.albumKey);
      if (patch.removeCover) {
        final oldArtPath = track.artworkPath;
        if (oldArtPath != null && oldArtPath.isNotEmpty) {
          final usedByOtherTrack = state.tracks.any(
            (t) =>
                !_pathsEqual(t.path, track.path) &&
                t.artworkPath == oldArtPath,
          );
          if (!usedByOtherTrack) {
            try {
              final f = File(oldArtPath);
              if (await f.exists()) await f.delete();
            } catch (_) {}
          }
        }
      }
    }

    final updatedTrack = track.copyWith(
      title: patch.title ?? track.title,
      artists: (patch.artists != null && patch.artists!.isNotEmpty)
          ? patch.artists!
          : track.artists,
      album: patch.album ?? track.album,
      albumArtists:
          (patch.albumArtists != null && patch.albumArtists!.isNotEmpty)
              ? patch.albumArtists!
              : ((patch.artists != null && patch.artists!.isNotEmpty)
                  ? patch.artists!
                  : track.albumArtists),
      genre: patch.genres != null ? patch.genres!.join('; ') : track.genre,
      year: patch.year ?? track.year,
      trackNumber: patch.updateTrackNumber
          ? () => patch.trackNumber
          : () => track.trackNumber,
      discNumber: patch.updateDiscNumber
          ? (patch.discNumber ?? 0)
          : track.discNumber,
      hasEmbeddedArt: nextHasArt,
      artworkPath: () => nextArtworkPath,
      fileMtimeMs: syncedMtimeMs != null
          ? () => syncedMtimeMs
          : () => track.fileMtimeMs,
      fileSize: syncedFileSize != null
          ? () => syncedFileSize
          : () => track.fileSize,
      isMetadataUserEdited: true,
    );

    // 3. Persist in SQLite & refresh all reactive UI providers.
    if (patch.updateCover) {
      evictAmbientColorCache(updatedTrack.albumKey);
    }
    await _db.upsertTracks([updatedTrack]);
    applyUpdatedTrack(updatedTrack);

    if (!isSupported) {
      return (
        success: true,
        deferred: false,
        error:
            'Updated in library (direct tag writing is not supported for ${p.extension(track.path)} files).',
      );
    }

    if (isCurrentlyPlaying) {
      await PendingTagWriteService.enqueue(_db, track.path, effectivePatch);
      return (success: true, deferred: true, error: null);
    }

    return (success: true, deferred: false, error: null);
  }

  /// Persists [imageBytes] as the custom cover for [artistName] in app support
  /// storage + SQLite `artist_metadata` and refreshes artist views live.
  Future<String> applyCustomArtistCover(
    String artistName,
    Uint8List imageBytes,
  ) async {
    final savedPath = await ArtistCoverService.applyCustomArtistCover(
      _db,
      artistName,
      imageBytes,
    );
    final key = ArtistCoverService.normalizeKey(artistName);
    final nextCovers = Map<String, String>.of(state.artistCovers)
      ..[key] = savedPath;
    state = state.copyWith(artistCovers: nextCovers);
    return savedPath;
  }

  /// Deletes any custom cover for [artistName] and reverts to automatic album /
  /// monogram resolution immediately.
  Future<void> removeCustomArtistCover(String artistName) async {
    await ArtistCoverService.removeCustomArtistCover(_db, artistName);
    final key = ArtistCoverService.normalizeKey(artistName);
    final nextCovers = Map<String, String>.of(state.artistCovers)..remove(key);
    state = state.copyWith(artistCovers: nextCovers);
  }

  /// Applies unified album-level metadata (`Album Name`, `Album Artist(s)`,
  /// `Year Released`, and target cover) across every track in [album] while
  /// preserving each track's individual `Title`, `Track #`, `Disc #`,
  /// `Artist(s)`, `Genre(s)`, and `Lyrics`.
  Future<
    ({
      bool success,
      int updatedCount,
      int deferredCount,
      int failedCount,
      String? newAlbumKey,
      String? error,
    })
  >
  saveAlbumMetadata({
    required AlbumGroup album,
    required String albumName,
    required List<String> albumArtists,
    required String year,
    required bool removeCover,
    String? coverFilePath,
    Uint8List? coverBytes,
    String? coverMime,
  }) async {
    final granted = await AppStorageGuard.ensureFullAccess();
    if (!granted) {
      return (
        success: false,
        updatedCount: 0,
        deferredCount: 0,
        failedCount: 0,
        newAlbumKey: null,
        error: 'All Files Access permission is required to edit metadata.',
      );
    }

    final cleanAlbum =
        albumName.trim().isNotEmpty ? albumName.trim() : album.albumName;
    final cleanAlbumArtists = albumArtists
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList(growable: false);
    final resolvedAlbumArtists = cleanAlbumArtists.isNotEmpty
        ? cleanAlbumArtists
        : const ['Unknown Artist'];
    final cleanYear = year.trim();

    String? unifiedCoverPath;
    bool nextHasArt = false;
    final bool hasNewCoverSource = !removeCover &&
        ((coverFilePath != null && File(coverFilePath).existsSync()) ||
            (coverBytes != null && coverBytes.isNotEmpty));

    if (hasNewCoverSource) {
      try {
        final cacheDir = await _db.getArtworkCacheDirectory();
        await Directory(cacheDir).create(recursive: true);
        final ext = coverFilePath != null
            ? p.extension(coverFilePath).toLowerCase()
            : (coverMime == 'image/png'
                ? '.png'
                : (coverMime == 'image/webp' ? '.webp' : '.jpg'));
        final safeExt = (ext == '.png' || ext == '.webp') ? ext : '.jpg';
        final dest = File(
          p.join(
            cacheDir,
            'album_${DateTime.now().millisecondsSinceEpoch}_${cleanAlbum.hashCode.abs()}$safeExt',
          ),
        );
        if (coverFilePath != null && File(coverFilePath).existsSync()) {
          await File(coverFilePath).copy(dest.path);
        } else if (coverBytes != null) {
          await dest.writeAsBytes(coverBytes, flush: true);
        }
        unifiedCoverPath = dest.path;
        nextHasArt = true;
      } catch (_) {
        unifiedCoverPath = coverFilePath;
        nextHasArt = unifiedCoverPath != null;
      }
    }

    final shouldUpdateCover = removeCover || hasNewCoverSource;
    final activePath = ref.read(playbackStateProvider).currentTrackPath;

    final patch = MetadataPatch(
      album: cleanAlbum,
      albumArtists: resolvedAlbumArtists,
      year: cleanYear,
      updateCover: shouldUpdateCover,
      removeCover: removeCover,
      coverFilePath: unifiedCoverPath,
      coverMime: coverMime,
    );

    var deferredCount = 0;
    var failedCount = 0;
    final committedTracks = <Track>[];
    final committedByPath = <String, Track>{};
    final oldArtworkPaths = <String>{};

    // 1. Write supported non-playing tracks to disk FIRST (via Isolate.run)
    // and defer currently playing tracks, so failed writes never desync SQLite.
    for (final t in album.tracks) {
      final candidate = t.copyWith(
        album: cleanAlbum,
        albumArtists: resolvedAlbumArtists,
        year: cleanYear,
        hasEmbeddedArt: shouldUpdateCover ? nextHasArt : t.hasEmbeddedArt,
        artworkPath: shouldUpdateCover
            ? () => unifiedCoverPath
            : () => t.artworkPath,
        isMetadataUserEdited: true,
      );

      if (!EmbeddedMetadataWriter.isSupportedPath(t.path)) {
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(candidate);
        committedByPath[t.path] = candidate;
        continue;
      }

      final isPlaying = activePath != null && _pathsEqual(activePath, t.path);
      if (isPlaying) {
        await PendingTagWriteService.enqueue(_db, t.path, patch);
        deferredCount++;
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(candidate);
        committedByPath[t.path] = candidate;
        continue;
      }

      markPathUpdating(t.path);
      try {
        await EmbeddedMetadataWriter.writeAsync(File(t.path), patch);
        var synced = candidate;
        try {
          final stat = await File(t.path).stat();
          synced = candidate.copyWith(
            fileMtimeMs: () => stat.modified.millisecondsSinceEpoch,
            fileSize: () => stat.size,
          );
        } catch (_) {}
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          oldArtworkPaths.add(t.artworkPath!);
        }
        committedTracks.add(synced);
        committedByPath[t.path] = synced;
      } catch (_) {
        failedCount++;
      } finally {
        unmarkPathUpdating(t.path);
      }
    }

    // 2. Persist only succeeded/deferred tracks in SQLite & refresh UI state.
    if (committedTracks.isNotEmpty) {
      evictAmbientColorCache(album.albumKey);
      for (final t in committedTracks) {
        MetadataScanner.evictArtworkCache(
          trackPath: t.path,
          artworkPath: t.artworkPath,
        );
      }
      final newAlbumKey = committedTracks.first.albumKey;
      evictAmbientColorCache(newAlbumKey);

      await _db.upsertTracks(committedTracks);
      final nextStateTracks = state.tracks
          .map((t) => committedByPath[t.path] ?? t)
          .toList(growable: false);
      state = state.copyWith(tracks: nextStateTracks);

      // 3. Delete old cached cover files no longer referenced by ANY remaining track.
      if (shouldUpdateCover) {
        for (final oldPath in oldArtworkPaths) {
          if (oldPath == unifiedCoverPath) continue;
          final stillUsed = nextStateTracks.any((t) => t.artworkPath == oldPath);
          if (!stillUsed) {
            try {
              final f = File(oldPath);
              if (await f.exists()) await f.delete();
            } catch (_) {}
          }
        }
      }
    } else if (unifiedCoverPath != null && hasNewCoverSource) {
      try {
        final f = File(unifiedCoverPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }

    final newAlbumKey = committedTracks.isNotEmpty
        ? committedTracks.first.albumKey
        : album.albumKey;

    return (
      success: failedCount == 0,
      updatedCount: committedTracks.length,
      deferredCount: deferredCount,
      failedCount: failedCount,
      newAlbumKey: newAlbumKey,
      error: failedCount > 0
          ? 'Could not write tags for $failedCount track(s).'
          : null,
    );
  }
}
