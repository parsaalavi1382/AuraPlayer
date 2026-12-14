import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/metadata_scanner.dart';
import '../../../models/track.dart';

final Map<String, Color> _ambientColorCache = <String, Color>{};

/// Returns the cached dominant color for [cacheKey], if previously extracted.
Color? getCachedAmbientColor(String cacheKey) => _ambientColorCache[cacheKey];

/// Evicts any cached dominant color for [cacheKey] so cover edits recompute
/// live.
void evictAmbientColorCache(String cacheKey) {
  _ambientColorCache.remove(cacheKey);
}

/// Extracts and caches a saturated mid-tone dominant color from a local image
/// file at [filePath]. Returns `null` if the file is missing or unreadable.
Future<Color?> extractDominantColorFromFile({
  required String cacheKey,
  required String filePath,
}) async {
  final cached = _ambientColorCache[cacheKey];
  if (cached != null) return cached;
  try {
    final file = File(filePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    final extracted = await _extractDominantColor(bytes);
    if (extracted == null) return null;
    _ambientColorCache[cacheKey] = extracted;
    return extracted;
  } catch (_) {
    return null;
  }
}

/// Extracts and caches a saturated mid-tone dominant color from [artTrack]'s
/// cached or embedded cover artwork. Returns `null` if no artwork is available.
Future<Color?> extractDominantColorFromTrack({
  required String cacheKey,
  required Track? artTrack,
  required List<Track> libraryTracks,
}) async {
  final cached = _ambientColorCache[cacheKey];
  if (cached != null) return cached;
  if (artTrack == null) return null;

  Uint8List? bytes;
  try {
    final path = artTrack.artworkPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) {
        bytes = await file.readAsBytes();
      }
    }
    if ((bytes == null || bytes.isEmpty) && artTrack.hasEmbeddedArt) {
      bytes = await MetadataScanner.loadTrackArtworkBytes(
        artTrack,
        libraryTracks: libraryTracks,
      );
    }
  } catch (_) {
    return null;
  }

  if (bytes == null || bytes.isEmpty) return null;

  final extracted = await _extractDominantColor(bytes);
  if (extracted == null) return null;
  _ambientColorCache[cacheKey] = extracted;
  return extracted;
}

Future<Color?> _extractDominantColor(Uint8List bytes) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 24,
      targetHeight: 24,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final byteData = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (byteData == null) return null;

    final data = byteData.buffer.asUint8List();
    double sumR = 0;
    double sumG = 0;
    double sumB = 0;
    double totalWeight = 0;

    for (var i = 0; i + 3 < data.length; i += 4) {
      final a = data[i + 3];
      if (a < 128) continue;
      final r = data[i];
      final g = data[i + 1];
      final b = data[i + 2];

      final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
      final luma = 0.299 * r + 0.587 * g + 0.114 * b;
      if (luma < 18 || luma > 240) continue;
      final saturation = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
      final weight = 0.35 + saturation * 2.0;

      sumR += r * weight;
      sumG += g * weight;
      sumB += b * weight;
      totalWeight += weight;
    }

    if (totalWeight <= 0) return null;
    return Color.fromARGB(
      255,
      (sumR / totalWeight).round().clamp(0, 255),
      (sumG / totalWeight).round().clamp(0, 255),
      (sumB / totalWeight).round().clamp(0, 255),
    );
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
