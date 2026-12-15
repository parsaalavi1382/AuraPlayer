import 'dart:io';

import 'package:flutter/services.dart';

import '../utils/path_utils.dart';

/// Structured outcome of a cross-platform audio file deletion request.
class FileDeletionResult {
  final List<String> deletedPaths;
  final List<String> failedPaths;
  final bool cancelled;
  final String? errorMessage;

  const FileDeletionResult({
    this.deletedPaths = const [],
    this.failedPaths = const [],
    this.cancelled = false,
    this.errorMessage,
  });

  int get deletedCount => deletedPaths.length;
  int get failedCount => failedPaths.length;
  bool get hasDeleted => deletedPaths.isNotEmpty;
  bool get hasFailures => failedPaths.isNotEmpty;
}

/// Cross-platform audio file deletion service:
/// - **Android:** Uses native `com.auraplayer/file_ops` MethodChannel
///   (`MediaStore` / `ContentResolver` + `File.delete`) so deleted entries
///   never reappear from `MediaStore`.
/// - **Windows / macOS / Linux / iOS:** Deletes directly via `File.delete()`
///   with brief retries on Windows (for audio-engine handle release) and clear
///   error reporting if locked, invalid, or lacking write permissions.
class FileDeletionService {
  static const MethodChannel _channel = MethodChannel('com.auraplayer/file_ops');

  /// Optional test override allowing unit/widget tests to simulate platform
  /// deletion outcomes (including Android user cancellation or locked files).
  static Future<FileDeletionResult> Function(List<String> paths)? testOverride;

  static Future<FileDeletionResult> deleteAudioFiles(List<String> paths) async {
    if (paths.isEmpty) return const FileDeletionResult();
    if (testOverride != null) {
      return testOverride!(paths);
    }

    // Deduplicate paths using platform-aware normalization (case-insensitive on Windows).
    final seen = <String>{};
    final deduped = <String>[];
    for (final raw in paths) {
      if (raw.trim().isEmpty) continue;
      if (seen.add(normalizePathKey(raw))) {
        deduped.add(raw);
      }
    }
    if (deduped.isEmpty) return const FileDeletionResult();

    if (Platform.isAndroid) {
      return _deleteOnAndroid(deduped);
    }
    return _deleteDirectly(deduped);
  }

  static Future<FileDeletionResult> _deleteOnAndroid(List<String> paths) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'deleteAudioFiles',
        {'paths': paths},
      );
      if (raw == null) {
        return FileDeletionResult(
          failedPaths: List<String>.of(paths),
          errorMessage: 'System did not return a deletion result.',
        );
      }
      final cancelled = raw['cancelled'] == true;
      final deleted = (raw['deleted'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const <String>[];
      final failed = (raw['failed'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const <String>[];
      final error = raw['error'] as String?;
      return FileDeletionResult(
        deletedPaths: deleted,
        failedPaths: failed,
        cancelled: cancelled,
        errorMessage: error,
      );
    } on MissingPluginException {
      // Fallback for headless test environments without native Android host.
      return _deleteDirectly(paths);
    } catch (e) {
      return FileDeletionResult(
        failedPaths: List<String>.of(paths),
        errorMessage: 'Failed to delete files: $e',
      );
    }
  }

  static Future<bool> _safeFileExists(File file) async {
    try {
      return await file.exists();
    } catch (_) {
      return false;
    }
  }

  static Future<FileDeletionResult> _deleteDirectly(List<String> paths) async {
    final deleted = <String>[];
    final failed = <String>[];
    String? lastError;

    for (final path in paths) {
      final file = File(path);
      bool exists;
      try {
        exists = await file.exists();
      } on FileSystemException catch (e) {
        lastError = e.osError?.message ?? e.message;
        failed.add(path);
        continue;
      } catch (e) {
        lastError = e.toString();
        failed.add(path);
        continue;
      }

      if (!exists) {
        // Already missing on disk — safe to clean up from database & UI.
        deleted.add(path);
        continue;
      }

      var removed = false;
      final maxAttempts = Platform.isWindows ? 3 : 1;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        try {
          await file.delete();
          removed = !await _safeFileExists(file);
          if (removed) break;
        } on FileSystemException catch (e) {
          lastError = e.osError?.message ?? e.message;
          if (!await _safeFileExists(file)) {
            removed = true;
            break;
          }
          if (Platform.isWindows && attempt < maxAttempts - 1) {
            // Brief wait for Windows media_kit file handle to finish closing.
            await Future<void>.delayed(
              Duration(milliseconds: attempt == 0 ? 120 : 250),
            );
          }
        } catch (e) {
          lastError = e.toString();
          break;
        }
      }

      if (removed) {
        deleted.add(path);
      } else {
        failed.add(path);
      }
    }

    return FileDeletionResult(
      deletedPaths: deleted,
      failedPaths: failed,
      cancelled: false,
      errorMessage: failed.isEmpty
          ? null
          : (lastError != null && lastError.isNotEmpty
              ? 'Could not delete ${failed.length == 1 ? 'file' : '${failed.length} files'}: $lastError'
              : 'Could not delete ${failed.length == 1 ? 'file' : '${failed.length} files'} (file locked or permission denied).'),
    );
  }
}
