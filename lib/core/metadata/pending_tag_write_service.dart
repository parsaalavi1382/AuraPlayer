import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../storage/app_storage_guard.dart';
import 'embedded_metadata_writer.dart';

/// Manages persistent deferred tag writes (`pending_tag_writes`) for tracks
/// edited while currently loaded/playing so playback is never interrupted by
/// OS file locks (especially Windows `libmpv`).
///
/// Covers BOTH **Edit Metadata** (tags + cover art) AND **Edit Embedded Lyrics**
/// through one unified Read-Modify-Write pipeline.
class PendingTagWriteService {
  PendingTagWriteService._();

  /// In-memory mirror of pending embedded lyrics keyed by normalized path so
  /// `LyricsStorageService` and `loadLyricsForTrack` reflect deferred edits
  /// immediately on screen before the disk flush runs.
  static final Map<String, String?> _pendingEmbeddedLyrics =
      <String, String?>{};

  static String _norm(String path) {
    final n = p.normalize(path);
    return Platform.isWindows ? n.toLowerCase() : n;
  }

  /// Returns `true` if [trackPath] currently has a deferred embedded lyrics
  /// edit queued in memory.
  static bool hasPendingEmbeddedLyrics(String trackPath) =>
      _pendingEmbeddedLyrics.containsKey(_norm(trackPath));

  /// Returns the pending embedded lyrics string (or `null` if cleared) for
  /// [trackPath]. Call [hasPendingEmbeddedLyrics] first to distinguish
  /// "cleared to null" from "no pending edit".
  static String? getPendingEmbeddedLyrics(String trackPath) =>
      _pendingEmbeddedLyrics[_norm(trackPath)];

  /// Clears in-memory state (useful in tests).
  static void clearMemoryCache() => _pendingEmbeddedLyrics.clear();

  /// Enqueues (or merges into an existing) pending disk write for [trackPath].
  static Future<void> enqueue(
    AppDatabase db,
    String trackPath,
    MetadataPatch patch,
  ) async {
    final existingJson = await db.getPendingTagWrite(trackPath);
    final merged = existingJson != null
        ? MetadataPatch.fromJson(existingJson).merge(patch)
        : patch;

    await db.upsertPendingTagWrite(trackPath, merged.toJson());
    if (merged.updateEmbeddedLyrics) {
      final cleaned = (merged.embeddedLyrics == null ||
              merged.embeddedLyrics!.trim().isEmpty)
          ? null
          : merged.embeddedLyrics;
      _pendingEmbeddedLyrics[_norm(trackPath)] = cleaned;
    }
  }

  /// Flushes a single track's pending write to disk if one exists.
  ///
  /// Returns `true` if a pending write was flushed (or cleaned up because the
  /// target file no longer exists), or `false` if none existed or flushing
  /// failed (leaving the row queued for a later retry).
  static Future<bool> flushPath(
    AppDatabase db,
    String trackPath, {
    void Function(String path)? markPathUpdating,
    void Function(String path)? unmarkPathUpdating,
  }) async {
    final raw = await db.getPendingTagWrite(trackPath);
    if (raw == null) return false;

    final file = File(trackPath);
    if (!file.existsSync()) {
      // Keep the pending write queued in SQLite in case a removable USB/SD
      // volume is temporarily unmounted; retry on a later trigger/startup.
      return false;
    }

    final patch = MetadataPatch.fromJson(raw);
    markPathUpdating?.call(trackPath);
    try {
      final hasAccess = await AppStorageGuard.hasAllFilesAccess();
      if (!hasAccess) return false;
      await EmbeddedMetadataWriter.writeAsync(file, patch);

      await db.deletePendingTagWrite(trackPath);
      _pendingEmbeddedLyrics.remove(_norm(trackPath));

      // Update cached file mtime & size in SQLite so the next incremental scan
      // treats the freshly written file as up-to-date.
      try {
        final stat = file.statSync();
        final existing = await db.getTrack(trackPath);
        if (existing != null) {
          await db.upsertTracks([
            existing.copyWith(
              fileMtimeMs: () => stat.modified.millisecondsSinceEpoch,
              fileSize: () => stat.size,
            ),
          ]);
        }
      } catch (_) {}

      return true;
    } catch (_) {
      // Keep the pending write in SQLite so it retries on next trigger/startup.
      return false;
    } finally {
      unmarkPathUpdating?.call(trackPath);
    }
  }

  /// Flushes all pending tag writes in SQLite (optionally skipping
  /// [excludeActivePath] while that track is still loaded in the audio player).
  static Future<int> flushAll(
    AppDatabase db, {
    String? excludeActivePath,
    void Function(String path)? markPathUpdating,
    void Function(String path)? unmarkPathUpdating,
  }) async {
    final all = await db.getAllPendingTagWrites();
    if (all.isEmpty) return 0;

    final excludedNorm =
        excludeActivePath != null ? _norm(excludeActivePath) : null;
    var flushedCount = 0;

    for (final entry in all.entries) {
      if (excludedNorm != null && _norm(entry.key) == excludedNorm) {
        continue;
      }
      final ok = await flushPath(
        db,
        entry.key,
        markPathUpdating: markPathUpdating,
        unmarkPathUpdating: unmarkPathUpdating,
      );
      if (ok) flushedCount++;
    }
    return flushedCount;
  }
}
