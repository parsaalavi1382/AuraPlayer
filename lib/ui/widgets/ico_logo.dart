import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Renders `assets/logo.ico` crisply on all platforms by extracting the
/// highest-resolution PNG-encoded frame from the `.ico` container.
class AuraIcoLogo extends StatefulWidget {
  final double size;

  const AuraIcoLogo({super.key, required this.size});

  @override
  State<AuraIcoLogo> createState() => _AuraIcoLogoState();
}

class _AuraIcoLogoState extends State<AuraIcoLogo> {
  static Future<Uint8List?>? _cachedPngFuture;

  @override
  void initState() {
    super.initState();
    _cachedPngFuture ??= _loadBestIcoPng();
  }

  static Future<Uint8List?> _loadBestIcoPng() async {
    try {
      final data = await rootBundle.load('assets/logo.ico');
      final bytes = data.buffer.asUint8List();
      if (bytes.length < 6) return null;

      final bd = ByteData.sublistView(bytes);
      final count = bd.getUint16(4, Endian.little);
      Uint8List? bestPng;
      var bestArea = -1;

      for (var i = 0; i < count; i++) {
        final entryOffset = 6 + i * 16;
        if (entryOffset + 16 > bytes.length) break;
        final wRaw = bytes[entryOffset];
        final hRaw = bytes[entryOffset + 1];
        final w = wRaw == 0 ? 256 : wRaw;
        final h = hRaw == 0 ? 256 : hRaw;
        final sizeInBytes = bd.getUint32(entryOffset + 8, Endian.little);
        final imageOffset = bd.getUint32(entryOffset + 12, Endian.little);

        if (imageOffset + sizeInBytes > bytes.length || sizeInBytes < 8) {
          continue;
        }
        // Check PNG signature: 89 50 4E 47
        if (bytes[imageOffset] == 0x89 &&
            bytes[imageOffset + 1] == 0x50 &&
            bytes[imageOffset + 2] == 0x4E &&
            bytes[imageOffset + 3] == 0x47) {
          final area = w * h;
          if (area > bestArea) {
            bestArea = area;
            bestPng = Uint8List.sublistView(
              bytes,
              imageOffset,
              imageOffset + sizeInBytes,
            );
          }
        }
      }
      return bestPng;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _cachedPngFuture,
      builder: (context, snapshot) {
        final png = snapshot.data;
        if (png != null) {
          return Image.memory(
            png,
            width: widget.size,
            height: widget.size,
            filterQuality: FilterQuality.high,
          );
        }
        return SizedBox(width: widget.size, height: widget.size);
      },
    );
  }
}
