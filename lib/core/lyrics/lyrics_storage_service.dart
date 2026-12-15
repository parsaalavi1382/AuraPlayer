import 'dart:convert';
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import '../metadata/pending_tag_write_service.dart';
import '../storage/app_storage_guard.dart';
import '../utils/path_utils.dart';
import 'embedded_lyrics_writer.dart';

/// Supported lyrics storage sources in resolution priority order.
enum LyricsFormat {
  ttml('TTML', 'ttml'),
  json('JSON', 'json'),
  lrc('LRC', 'lrc'),
  txt('TXT', 'txt'),
  embedded('Embedded', 'embedded');

  final String label;
  final String ext;

  const LyricsFormat(this.label, this.ext);

  bool get isSidecar => this != LyricsFormat.embedded;

  static LyricsFormat? fromSource(String? source) {
    return switch (source) {
      'ttml' => LyricsFormat.ttml,
      'json' => LyricsFormat.json,
      'lrc' => LyricsFormat.lrc,
      'txt' => LyricsFormat.txt,
      'embedded' => LyricsFormat.embedded,
      _ => null,
    };
  }
}

/// Snapshot of all 5 lyrics slots for a single audio track.
class TrackLyricsSnapshot {
  final Map<LyricsFormat, String> rawByFormat;
  final LyricsFormat? activeFormat;

  const TrackLyricsSnapshot({
    required this.rawByFormat,
    required this.activeFormat,
  });

  bool hasContent(LyricsFormat format) =>
      (rawByFormat[format]?.trim().isNotEmpty ?? false);
}

/// Outcome of saving or deleting lyrics for a specific [LyricsFormat].
class LyricsOperationResult {
  final bool success;
  final bool usedFallback;
  final bool embeddedUnavailable;
  final String? savedPath;
  final String? message;
  final String? error;

  const LyricsOperationResult({
    required this.success,
    this.usedFallback = false,
    this.embeddedUnavailable = false,
    this.savedPath,
    this.message,
    this.error,
  });
}

/// Format auto-detection result used by the editor's live badge and banner.
class LyricsFormatDetection {
  final LyricsFormat? suggestedFormat;
  final String badgeLabel;
  final bool hasOutOfOrderTimestamps;

  const LyricsFormatDetection({
    required this.suggestedFormat,
    required this.badgeLabel,
    this.hasOutOfOrderTimestamps = false,
  });
}

/// Cross-platform resilient lyrics storage, format detection, and validation.
class LyricsStorageService {
  LyricsStorageService._();

  /// Audio container extensions supported by [EmbeddedLyricsWriter] for
  /// embedded lyrics across all 5 OS platforms.
  static const Set<String> kEmbeddedTagWritableExtensions = {
    '.mp3',
    '.flac',
    '.m4a',
    '.mp4',
    '.aac',
  };

  /// Optional test hook to override the fallback documents directory.
  static Future<Directory?> Function()? fallbackRootOverride;

  /// Optional test hook to override `audiotags` embedded tag read/write.
  static Future<void> Function(String trackPath, String? lyrics)?
      embeddedTagWriterOverride;

  static final RegExp _lineTimestampRe = RegExp(
    r'\[\s*(?:(\d+)\s*:\s*)?(\d+)\s*:\s*(\d+(?:[.:]\d+)?)\s*\]',
  );
  static final RegExp _wordTimestampRe = RegExp(
    r'<\s*(?:\d+\s*:\s*)?\d+\s*:\s*\d+(?:[.:]\d+)?\s*>',
  );
  static final RegExp _appleDuetOrBgRe = RegExp(
    r'(?:^|\s)v\d+\s*:|\[bg\s*:',
    caseSensitive: false,
    multiLine: true,
  );

  /// Primary sidecar path next to the audio file: `<track_base>.<ext>`.
  static File primarySidecarFile(String trackPath, LyricsFormat format) {
    assert(format.isSidecar);
    return File('${p.withoutExtension(trackPath)}.${format.ext}');
  }

  /// App-managed fallback path when OS permissions block writing next to the
  /// audio file: `<ApplicationDocumentsDirectory>/lyrics/<sha1>.<ext>`.
  static Future<File?> fallbackSidecarFile(
    String trackPath,
    LyricsFormat format,
  ) async {
    assert(format.isSidecar);
    final root = await _resolveFallbackRoot();
    if (root == null) return null;
    final hash =
        sha1.convert(utf8.encode(normalizePathKey(trackPath))).toString();
    return File(p.join(root.path, 'lyrics', '$hash.${format.ext}'));
  }

  static Future<Directory?> _resolveFallbackRoot() async {
    if (fallbackRootOverride != null) {
      return fallbackRootOverride!();
    }
    try {
      return await getApplicationDocumentsDirectory();
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Reads raw sidecar text for [format], checking both primary and fallback
  /// paths. If both exist, prefers whichever was modified more recently.
  static Future<String?> readSidecarRaw(
    String trackPath,
    LyricsFormat format,
  ) async {
    if (!format.isSidecar || trackPath.isEmpty) return null;
    final primary = primarySidecarFile(trackPath, format);
    final fallback = await fallbackSidecarFile(trackPath, format);

    final primaryExists = await _safeExists(primary);
    final fallbackExists =
        fallback != null ? await _safeExists(fallback) : false;

    if (!primaryExists && !fallbackExists) return null;

    File chosen;
    if (primaryExists && fallbackExists) {
      final pMod = await _safeLastModified(primary);
      final fMod = await _safeLastModified(fallback);
      chosen = fMod.isAfter(pMod) ? fallback : primary;
    } else {
      chosen = primaryExists ? primary : fallback!;
    }

    try {
      return chosen.readAsStringSync();
    } catch (_) {
      if (chosen.path == primary.path && fallbackExists) {
        try {
          return fallback.readAsStringSync();
        } catch (_) {}
      }
      return null;
    }
  }

  static Future<bool> _safeExists(File f) async {
    try {
      return f.existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<DateTime> _safeLastModified(File f) async {
    try {
      return f.lastModifiedSync();
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  /// Reads embedded lyrics from the audio file via `audio_metadata_reader`
  /// (checking [PendingTagWriteService] first so deferred edits on the active
  /// playing track appear immediately).
  static Future<String?> readEmbeddedRaw(String trackPath) async {
    if (trackPath.isEmpty) return null;
    if (PendingTagWriteService.hasPendingEmbeddedLyrics(trackPath)) {
      return PendingTagWriteService.getPendingEmbeddedLyrics(trackPath);
    }
    try {
      final trackFile = File(trackPath);
      if (!trackFile.existsSync()) return null;
      if (trackFile.lengthSync() < 128) return null;
      final meta = readMetadata(trackFile, getImage: false);
      final raw = meta.lyrics;
      if (raw != null && raw.trim().isNotEmpty) {
        return raw;
      }
    } catch (_) {}
    return null;
  }

  /// Loads raw content for all 5 lyrics formats and determines which format
  /// currently wins resolution priority (honoring [preferredSource] when set
  /// and non-empty, otherwise falling back to `ttml > json > lrc > txt > embedded`).
  static Future<TrackLyricsSnapshot> loadAllFormats(
    String trackPath, {
    String? preferredSource,
  }) async {
    final results = await Future.wait(
      LyricsFormat.values.map((format) async {
        final raw = format.isSidecar
            ? await readSidecarRaw(trackPath, format)
            : await readEmbeddedRaw(trackPath);
        return (format, raw);
      }),
    );

    final rawByFormat = <LyricsFormat, String>{};
    LyricsFormat? defaultActive;

    for (final (format, raw) in results) {
      if (raw != null && raw.trim().isNotEmpty) {
        rawByFormat[format] = raw;
        defaultActive ??= format;
      }
    }

    final preferredFormat =
        (preferredSource != null && preferredSource != 'auto')
            ? LyricsFormat.fromSource(preferredSource)
            : null;
    final activeFormat = (preferredFormat != null &&
            (rawByFormat[preferredFormat]?.trim().isNotEmpty ?? false))
        ? preferredFormat
        : defaultActive;

    return TrackLyricsSnapshot(
      rawByFormat: rawByFormat,
      activeFormat: activeFormat,
    );
  }

  /// Atomically writes [content] to the primary sidecar path, transparently
  /// falling back to `<AppDocs>/lyrics/<sha1>.<ext>` on permission errors.
  static Future<LyricsOperationResult> writeSidecarLyrics(
    String trackPath,
    LyricsFormat format,
    String content,
  ) {
    assert(format.isSidecar);
    return AppStorageGuard.runWithWriteAccess(
      onDenied: () => const LyricsOperationResult(
        success: false,
        error: 'All Files Access permission is required to save lyrics.',
      ),
      action: () async {
        final primary = primarySidecarFile(trackPath, format);
        final fallback = await fallbackSidecarFile(trackPath, format);

        try {
          await _atomicWrite(primary, content);
          // Clean up any stale fallback copy so primary stays authoritative.
          if (fallback != null && await _safeExists(fallback)) {
            try {
              await fallback.delete();
            } catch (_) {}
          }
          return LyricsOperationResult(
            success: true,
            usedFallback: false,
            savedPath: primary.path,
            message: 'Saved ${format.label} lyrics',
          );
        } on FileSystemException {
          // Seamless fallback to app-managed lyrics directory.
          if (fallback == null) {
            return const LyricsOperationResult(
              success: false,
              error:
                  'Could not write sidecar file and no fallback storage is available.',
            );
          }
          try {
            await fallback.parent.create(recursive: true);
            await _atomicWrite(fallback, content);
            return LyricsOperationResult(
              success: true,
              usedFallback: true,
              savedPath: fallback.path,
              message: 'Saved ${format.label} lyrics (app storage fallback)',
            );
          } catch (e) {
            return LyricsOperationResult(
              success: false,
              error: 'Failed to save ${format.label} lyrics: $e',
            );
          }
        } catch (e) {
          return LyricsOperationResult(
            success: false,
            error: 'Failed to save ${format.label} lyrics: $e',
          );
        }
      },
    );
  }

  static Future<void> _atomicWrite(File target, String content) async {
    final tmp = File('${target.path}.aura_tmp');
    final bak = File('${target.path}.aura_bak');
    var movedToBackup = false;
    try {
      tmp.writeAsStringSync(content, flush: true);
      if (target.existsSync()) {
        if (bak.existsSync()) {
          bak.deleteSync();
        }
        target.renameSync(bak.path);
        movedToBackup = true;
      }
      tmp.renameSync(target.path);
      if (movedToBackup && bak.existsSync()) {
        try {
          bak.deleteSync();
        } catch (_) {}
      }
    } catch (_) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      if (movedToBackup && bak.existsSync() && !target.existsSync()) {
        try {
          bak.renameSync(target.path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Removes whichever sidecar copy (primary and/or fallback) exists.
  static Future<LyricsOperationResult> deleteSidecarLyrics(
    String trackPath,
    LyricsFormat format,
  ) {
    assert(format.isSidecar);
    return AppStorageGuard.runWithWriteAccess(
      onDenied: () => const LyricsOperationResult(
        success: false,
        error: 'All Files Access permission is required to delete lyrics.',
      ),
      action: () async {
        var deletedAny = false;
        String? lastError;

        final primary = primarySidecarFile(trackPath, format);
        if (await _safeExists(primary)) {
          try {
            await primary.delete();
            deletedAny = true;
          } catch (e) {
            lastError = '$e';
          }
        }

        final fallback = await fallbackSidecarFile(trackPath, format);
        if (fallback != null && await _safeExists(fallback)) {
          try {
            await fallback.delete();
            deletedAny = true;
          } catch (e) {
            lastError ??= '$e';
          }
        }

        if (deletedAny || lastError == null) {
          return LyricsOperationResult(
            success: true,
            message: 'Deleted ${format.label} lyrics',
          );
        }
        return LyricsOperationResult(
          success: false,
          error: 'Could not delete ${format.label} file: $lastError',
        );
      },
    );
  }

  /// Writes (or clears when [content] is empty) embedded lyrics in the audio
  /// file via `audiotags`, preserving all existing metadata & cover artwork.
  ///
  /// Pass [runUnlocked] (from `PlaybackController.runWithFileUnlocked`) so
  /// Windows/Desktop file locks on the currently playing track are safely
  /// released before writing and seamlessly restored at the exact position.
  static Future<LyricsOperationResult> writeEmbeddedLyrics(
    String trackPath,
    String content, {
    Future<T> Function<T>(Future<T> Function() action)? runUnlocked,
  }) async {
    final ext = p.extension(trackPath).toLowerCase();
    if (!kEmbeddedTagWritableExtensions.contains(ext)) {
      return LyricsOperationResult(
        success: false,
        embeddedUnavailable: true,
        error:
            'Direct embedded tag writing is not supported for $ext files. Save as a sidecar .lrc or .txt file instead.',
      );
    }

    final file = File(trackPath);
    if (!await _safeExists(file)) {
      return const LyricsOperationResult(
        success: false,
        embeddedUnavailable: true,
        error: 'Audio file could not be found on disk.',
      );
    }

    final trimmed = content.trim();
    final String? nextLyrics = trimmed.isEmpty ? null : content;

    Future<LyricsOperationResult> performWrite() async {
      try {
        if (embeddedTagWriterOverride != null) {
          await embeddedTagWriterOverride!(trackPath, nextLyrics);
        } else {
          await EmbeddedLyricsWriter.writeAsync(file, nextLyrics);

          // Post-write verification: read back embedded lyrics from disk to
          // confirm the tag actually persisted before reporting success.
          final verifiedMeta = readMetadata(file, getImage: false);
          final actualTrimmed = verifiedMeta.lyrics?.trim() ?? '';
          final expectedTrimmed = nextLyrics?.trim() ?? '';
          if (actualTrimmed != expectedTrimmed) {
            return const LyricsOperationResult(
              success: false,
              embeddedUnavailable: true,
              error:
                  'Embedded lyrics tag write could not be verified on disk. Save as a sidecar .lrc or .txt file instead.',
            );
          }
        }

        return LyricsOperationResult(
          success: true,
          savedPath: trackPath,
          message: nextLyrics == null
              ? 'Cleared embedded lyrics'
              : 'Saved embedded lyrics',
        );
      } on FileSystemException catch (e) {
        return LyricsOperationResult(
          success: false,
          embeddedUnavailable: true,
          error:
              'Direct tag writing is blocked by OS permissions (${e.message}). Save as a sidecar .lrc or .txt file instead.',
        );
      } on NoMetadataParserException catch (e) {
        return LyricsOperationResult(
          success: false,
          embeddedUnavailable: true,
          error:
              'Unable to write embedded lyrics tag ($e). Save as a sidecar .lrc or .txt file instead.',
        );
      } on MetadataParserException catch (e) {
        return LyricsOperationResult(
          success: false,
          embeddedUnavailable: true,
          error:
              'Unable to write embedded lyrics tag ($e). Save as a sidecar .lrc or .txt file instead.',
        );
      } catch (e) {
        return LyricsOperationResult(
          success: false,
          embeddedUnavailable: true,
          error:
              'Direct tag writing is unavailable on this file/OS ($e). Save as a sidecar .lrc or .txt file instead.',
        );
      }
    }

    return AppStorageGuard.runWithWriteAccess(
      onDenied: () => const LyricsOperationResult(
        success: false,
        error:
            'All Files Access permission is required to write embedded lyrics.',
      ),
      action: () {
        if (runUnlocked != null) {
          return runUnlocked(performWrite);
        }
        return performWrite();
      },
    );
  }

  /// Inspects [raw] text to power the live `"Detected: ..."` badge, out-of-order
  /// timestamp warning, and the `"Move to <Tab>"` mismatch banner.
  static LyricsFormatDetection detectFormat(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const LyricsFormatDetection(
        suggestedFormat: null,
        badgeLabel: 'Empty',
      );
    }

    if (trimmed.startsWith('<?xml') ||
        trimmed.startsWith('<tt') ||
        (trimmed.contains('<p') && trimmed.contains('<span begin='))) {
      return const LyricsFormatDetection(
        suggestedFormat: LyricsFormat.ttml,
        badgeLabel: 'Word-Synced TTML',
      );
    }

    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map || decoded is List) {
          return const LyricsFormatDetection(
            suggestedFormat: LyricsFormat.json,
            badgeLabel: 'JSON Lyrics',
          );
        }
      } catch (_) {}
    }

    final hasLineTs = _lineTimestampRe.hasMatch(trimmed);
    final hasWordTs = _wordTimestampRe.hasMatch(trimmed);
    final hasAppleMarkers = _appleDuetOrBgRe.hasMatch(trimmed);

    if ((hasLineTs && (hasWordTs || hasAppleMarkers)) || hasWordTs) {
      return LyricsFormatDetection(
        suggestedFormat: LyricsFormat.lrc,
        badgeLabel: 'Apple-Style / Enhanced LRC',
        hasOutOfOrderTimestamps: _hasOutOfOrderLrcTimestamps(trimmed),
      );
    }

    if (hasLineTs) {
      return LyricsFormatDetection(
        suggestedFormat: LyricsFormat.lrc,
        badgeLabel: 'Line-Synced LRC',
        hasOutOfOrderTimestamps: _hasOutOfOrderLrcTimestamps(trimmed),
      );
    }

    return const LyricsFormatDetection(
      suggestedFormat: LyricsFormat.txt,
      badgeLabel: 'Plain Text (Unsynced)',
    );
  }

  static bool _hasOutOfOrderLrcTimestamps(String raw) {
    double? prevSeconds;
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmedLine = line.trim();
      if (trimmedLine.isEmpty) continue;
      final match = _lineTimestampRe.firstMatch(trimmedLine);
      if (match == null || match.start != 0) continue;
      final hours = match.group(1) != null ? int.tryParse(match.group(1)!) : 0;
      final mins = int.tryParse(match.group(2) ?? '');
      final secs = double.tryParse((match.group(3) ?? '').replaceAll(':', '.'));
      if (hours == null || mins == null || secs == null) continue;
      final total = hours * 3600.0 + mins * 60.0 + secs;
      if (prevSeconds != null && total < prevSeconds - 0.001) {
        return true;
      }
      prevSeconds = total;
    }
    return false;
  }

  /// Validates [raw] before saving to [format]. Returns an error message if
  /// malformed, or `null` if valid.
  static String? validateBeforeSave(LyricsFormat format, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    switch (format) {
      case LyricsFormat.ttml:
        try {
          XmlDocument.parse(trimmed);
          return null;
        } on XmlException catch (e) {
          return 'Malformed TTML XML: ${e.message}';
        } catch (e) {
          return 'Malformed TTML XML: $e';
        }
      case LyricsFormat.json:
        try {
          jsonDecode(trimmed);
          return null;
        } on FormatException catch (e) {
          return 'Malformed JSON: ${e.message}';
        } catch (e) {
          return 'Malformed JSON: $e';
        }
      case LyricsFormat.lrc:
      case LyricsFormat.txt:
      case LyricsFormat.embedded:
        return null;
    }
  }
}
