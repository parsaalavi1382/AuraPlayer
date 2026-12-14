import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import '../../models/library_groups.dart';
import 'metadata_scanner.dart';

/// A deduplicated cover image found across tracks of an album.
class UniqueAlbumCover {
  final String hash;
  final Uint8List bytes;
  final String mime;
  final int width;
  final int height;

  const UniqueAlbumCover({
    required this.hash,
    required this.bytes,
    required this.mime,
    required this.width,
    required this.height,
  });

  String get resolutionLabel =>
      (width > 0 && height > 0) ? '$width × $height' : 'Unknown';
}

/// Result of scanning all tracks in an [AlbumGroup] for unique cover images.
class AlbumCoverScanResult {
  final List<UniqueAlbumCover> covers;
  final bool hasCoverlessTracks;

  const AlbumCoverScanResult({
    required this.covers,
    required this.hasCoverlessTracks,
  });

  /// Show the "Existing Covers in Album" selector when the album has multiple
  /// unique covers OR at least one cover alongside coverless tracks.
  bool get shouldShowExistingStrip =>
      covers.length > 1 || (covers.isNotEmpty && hasCoverlessTracks);
}

/// Infers MIME type from image magic bytes.
String inferImageMimeFromBytes(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/jpeg';
}

/// Decodes pixel dimensions of [bytes] without keeping the image in memory.
Future<({int width, int height})> decodeImageDimensions(Uint8List bytes) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    return (width: image.width, height: image.height);
  } catch (_) {
    return (width: 0, height: 0);
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// Scans every track in [album] and collects all unique embedded/cached cover
/// images deduplicated by SHA-1 content hash.
Future<AlbumCoverScanResult> collectUniqueAlbumCovers(AlbumGroup album) async {
  final seenHashes = <String>{};
  final covers = <UniqueAlbumCover>[];
  var hasCoverlessTracks = false;

  for (final track in album.tracks) {
    Uint8List? bytes;
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      final f = File(track.artworkPath!);
      if (await f.exists()) {
        try {
          bytes = await f.readAsBytes();
        } catch (_) {}
      }
    }
    if ((bytes == null || bytes.isEmpty) && track.hasEmbeddedArt) {
      bytes = await MetadataScanner.extractRawArtworkFromAudioFile(track.path);
    }

    if (bytes == null || bytes.isEmpty) {
      hasCoverlessTracks = true;
      continue;
    }

    final hash = sha1.convert(bytes).toString();
    if (!seenHashes.add(hash)) continue;

    final dims = await decodeImageDimensions(bytes);
    covers.add(
      UniqueAlbumCover(
        hash: hash,
        bytes: bytes,
        mime: inferImageMimeFromBytes(bytes),
        width: dims.width,
        height: dims.height,
      ),
    );
  }

  return AlbumCoverScanResult(
    covers: covers,
    hasCoverlessTracks: hasCoverlessTracks,
  );
}
