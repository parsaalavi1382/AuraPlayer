import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../ui/widgets/detail/ambient_color_extractor.dart';
import '../database/app_database.dart';
import 'album_cover_collector.dart';

/// Persistent local storage service for custom artist cover images.
///
/// Stores images under `<appSupportDir>/artist_covers/` and records their paths
/// in SQLite `artist_metadata` without modifying any audio files. Designed
/// around raw `Uint8List` bytes so both local file picks and future online
/// artwork search results share the exact same pipeline.
class ArtistCoverService {
  ArtistCoverService._();

  static String normalizeKey(String artistName) =>
      artistName.trim().toLowerCase();

  static String _sanitizedPrefix(String normalizedKey) {
    final ascii = normalizedKey
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = ascii.isEmpty
        ? 'artist'
        : (ascii.length > 32 ? ascii.substring(0, 32) : ascii);
    final hash = sha1.convert(utf8.encode(normalizedKey)).toString().substring(0, 8);
    return '${prefix}_$hash';
  }

  static String _extForMime(String mime) {
    if (mime == 'image/png') return '.png';
    if (mime == 'image/webp') return '.webp';
    return '.jpg';
  }

  static void _evictFileImage(String? path) {
    if (path == null || path.isEmpty) return;
    evictAmbientColorCache('artist_cover:$path');
    try {
      FileImage(File(path)).evict();
    } catch (_) {}
  }

  /// Saves [imageBytes] as the custom cover for [artistName] in persistent app
  /// support storage and records it in SQLite `artist_metadata`.
  static Future<String> applyCustomArtistCover(
    AppDatabase db,
    String artistName,
    Uint8List imageBytes,
  ) async {
    final key = normalizeKey(artistName);
    if (key.isEmpty) {
      throw ArgumentError('Artist name cannot be empty.');
    }
    if (imageBytes.isEmpty) {
      throw ArgumentError('Image bytes cannot be empty.');
    }

    final existingPath = await db.getArtistCover(key);
    final dirPath = await db.getArtistCoversDirectory();
    final mime = inferImageMimeFromBytes(imageBytes);
    final ext = _extForMime(mime);
    final fileName =
        '${_sanitizedPrefix(key)}_${DateTime.now().millisecondsSinceEpoch}$ext';
    final destFile = File(p.join(dirPath, fileName));
    await destFile.writeAsBytes(imageBytes, flush: true);

    await db.upsertArtistCover(key, destFile.path);

    if (existingPath != null && existingPath != destFile.path) {
      _evictFileImage(existingPath);
      try {
        final oldFile = File(existingPath);
        if (await oldFile.exists()) {
          await oldFile.delete();
        }
      } catch (_) {}
    }
    _evictFileImage(destFile.path);
    return destFile.path;
  }

  /// Removes any saved custom cover for [artistName] from disk and SQLite,
  /// allowing the artist to revert to automatic album/monogram resolution.
  static Future<void> removeCustomArtistCover(
    AppDatabase db,
    String artistName,
  ) async {
    final key = normalizeKey(artistName);
    if (key.isEmpty) return;

    final existingPath = await db.getArtistCover(key);
    await db.deleteArtistCover(key);

    if (existingPath != null && existingPath.isNotEmpty) {
      _evictFileImage(existingPath);
      try {
        final oldFile = File(existingPath);
        if (await oldFile.exists()) {
          await oldFile.delete();
        }
      } catch (_) {}
    }
  }
}
