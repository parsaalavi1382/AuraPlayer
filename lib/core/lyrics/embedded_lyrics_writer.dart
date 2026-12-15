import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

/// Pure-Dart, cross-platform embedded lyrics writer for `.flac`, `.mp3`, and
/// `.m4a`/`.mp4` files.
///
/// Unlike destructive full-tag rebuilders, the FLAC and MP3 patchers preserve
/// every existing metadata block, Vorbis comment, ID3 frame, and embedded cover
/// artwork byte-for-byte while updating only the lyrics tag (`LYRICS` / `USLT`).
class EmbeddedLyricsWriter {
  EmbeddedLyricsWriter._();

  /// Offloads binary embedded lyrics patching to a background isolate so large
  /// audio file rewrites never block the UI thread.
  static Future<void> writeAsync(File file, String? lyrics) {
    final path = file.path;
    return Isolate.run(() => write(File(path), lyrics));
  }

  /// Writes [lyrics] (or removes the lyrics tag when `lyrics == null ||
  /// lyrics.trim().isEmpty`) into [file] atomically.
  static void write(File file, String? lyrics) {
    final ext = p.extension(file.path).toLowerCase();
    final cleaned = (lyrics == null || lyrics.trim().isEmpty) ? null : lyrics;

    switch (ext) {
      case '.flac':
        _writeFlacLyrics(file, cleaned);
      case '.mp3':
        _writeMp3Lyrics(file, cleaned);
      case '.m4a':
      case '.mp4':
      case '.aac':
        updateMetadata(file, (meta) => meta.setLyrics(cleaned));
      default:
        throw UnsupportedError('Unsupported container for embedded tags: $ext');
    }
  }

  // ---------------------------------------------------------------------------
  // FLAC (Vorbis Comment block type 4: LYRICS=...)
  // ---------------------------------------------------------------------------
  static void _writeFlacLyrics(File file, String? lyrics) {
    final bytes = file.readAsBytesSync();
    if (bytes.length < 8 ||
        bytes[0] != 0x66 || // 'f'
        bytes[1] != 0x4C || // 'L'
        bytes[2] != 0x61 || // 'a'
        bytes[3] != 0x43) {
      throw const FormatException('Not a valid FLAC file.');
    }

    final blocks = <({int type, Uint8List data})>[];
    var offset = 4;
    var isLast = false;

    while (!isLast && offset + 4 <= bytes.length) {
      final header0 = bytes[offset];
      isLast = (header0 & 0x80) != 0;
      final type = header0 & 0x7F;
      final length = (bytes[offset + 1] << 16) |
          (bytes[offset + 2] << 8) |
          bytes[offset + 3];
      offset += 4;
      if (offset + length > bytes.length) {
        throw const FormatException('Corrupt FLAC metadata block length.');
      }
      blocks.add((
        type: type,
        data: Uint8List.sublistView(bytes, offset, offset + length),
      ));
      offset += length;
    }

    final audioData = Uint8List.sublistView(bytes, offset);

    // Locate existing Vorbis comment block (type 4), if any.
    final commentIdx = blocks.indexWhere((b) => b.type == 4);
    final updatedCommentData = _patchVorbisCommentBlock(
      commentIdx >= 0 ? blocks[commentIdx].data : null,
      lyrics,
    );

    if (commentIdx >= 0) {
      blocks[commentIdx] = (type: 4, data: updatedCommentData);
    } else if (blocks.isNotEmpty) {
      // Insert immediately after STREAMINFO (index 0).
      blocks.insert(1, (type: 4, data: updatedCommentData));
    } else {
      blocks.add((type: 4, data: updatedCommentData));
    }

    final out = BytesBuilder(copy: false);
    out.add(const [0x66, 0x4C, 0x61, 0x43]); // 'fLaC'
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final lastFlag = i == blocks.length - 1 ? 0x80 : 0x00;
      out.addByte(lastFlag | (b.type & 0x7F));
      out.addByte((b.data.length >> 16) & 0xFF);
      out.addByte((b.data.length >> 8) & 0xFF);
      out.addByte(b.data.length & 0xFF);
      out.add(b.data);
    }
    out.add(audioData);

    _atomicReplace(file, out.takeBytes());
  }

  static Uint8List _patchVorbisCommentBlock(
    Uint8List? existing,
    String? lyrics,
  ) {
    Uint8List vendorBytes = Uint8List.fromList(utf8.encode('AuraPlayer'));
    final keptComments = <Uint8List>[];

    if (existing != null && existing.length >= 8) {
      final bd = ByteData.sublistView(existing);
      var pos = 0;
      final vendorLen = bd.getUint32(pos, Endian.little);
      pos += 4;
      if (pos + vendorLen + 4 <= existing.length) {
        vendorBytes = Uint8List.sublistView(existing, pos, pos + vendorLen);
        pos += vendorLen;
        final count = bd.getUint32(pos, Endian.little);
        pos += 4;
        for (var i = 0; i < count && pos + 4 <= existing.length; i++) {
          final len = bd.getUint32(pos, Endian.little);
          pos += 4;
          if (pos + len > existing.length) break;
          final rawComment = Uint8List.sublistView(existing, pos, pos + len);
          pos += len;

          final decoded = utf8.decode(rawComment, allowMalformed: true);
          final eqIdx = decoded.indexOf('=');
          final key =
              eqIdx > 0 ? decoded.substring(0, eqIdx).trim().toUpperCase() : '';
          if (key == 'LYRICS' || key == 'UNSYNCEDLYRICS') {
            continue; // Replace existing lyrics comment(s).
          }
          keptComments.add(rawComment);
        }
      }
    }

    if (lyrics != null) {
      keptComments.add(Uint8List.fromList(utf8.encode('LYRICS=$lyrics')));
    }

    final out = BytesBuilder(copy: false);
    out.add(_uint32LE(vendorBytes.length));
    out.add(vendorBytes);
    out.add(_uint32LE(keptComments.length));
    for (final c in keptComments) {
      out.add(_uint32LE(c.length));
      out.add(c);
    }
    return out.takeBytes();
  }

  // ---------------------------------------------------------------------------
  // MP3 (ID3v2.3 / ID3v2.4 USLT frame)
  // ---------------------------------------------------------------------------
  static void _writeMp3Lyrics(File file, String? lyrics) {
    final bytes = file.readAsBytesSync();
    if (bytes.isEmpty) {
      throw const FormatException('Empty MP3 file.');
    }

    var majorVersion = 4; // Default to ID3v2.4 if creating a new tag.
    final keptFrames = <Uint8List>[];
    var audioOffset = 0;

    if (bytes.length >= 10 &&
        bytes[0] == 0x49 && // 'I'
        bytes[1] == 0x44 && // 'D'
        bytes[2] == 0x33 && // '3'
        (bytes[3] == 3 || bytes[3] == 4)) {
      majorVersion = bytes[3];
      final flags = bytes[5];
      final hasExtHeader = (flags & 0x40) != 0;
      final hasFooter = majorVersion == 4 && (flags & 0x10) != 0;
      final tagSize = _readSyncSafe(bytes, 6);
      final tagEnd = 10 + tagSize;

      if (tagEnd <= bytes.length) {
        var pos = 10;
        if (hasExtHeader && pos + 4 <= tagEnd) {
          final extSize = majorVersion == 4
              ? _readSyncSafe(bytes, pos)
              : _readUint32BE(bytes, pos) + 4;
          pos += extSize;
        }

        while (pos + 10 <= tagEnd) {
          // Padding reached.
          if (bytes[pos] == 0x00) break;
          final frameId = String.fromCharCodes(bytes.sublist(pos, pos + 4));
          final frameSize = majorVersion == 4
              ? _readSyncSafe(bytes, pos + 4)
              : _readUint32BE(bytes, pos + 4);
          if (frameSize <= 0 || pos + 10 + frameSize > tagEnd) break;

          if (frameId != 'USLT') {
            keptFrames.add(
              Uint8List.sublistView(bytes, pos, pos + 10 + frameSize),
            );
          }
          pos += 10 + frameSize;
        }
        audioOffset = tagEnd + (hasFooter ? 10 : 0);
      }
    }

    final framesBuilder = BytesBuilder(copy: false);
    for (final frame in keptFrames) {
      framesBuilder.add(frame);
    }

    if (lyrics != null) {
      framesBuilder.add(_buildUsltFrame(lyrics, majorVersion: majorVersion));
    }

    final payload = framesBuilder.takeBytes();
    final out = BytesBuilder(copy: false);

    if (payload.isNotEmpty) {
      // ID3v2 header: 'ID3', majorVersion, 0x00, flags=0x00, sync-safe size.
      out.add([0x49, 0x44, 0x33, majorVersion, 0x00, 0x00]);
      out.add(_encodeSyncSafe(payload.length));
      out.add(payload);
    }

    out.add(Uint8List.sublistView(bytes, audioOffset));
    _atomicReplace(file, out.takeBytes());
  }

  static Uint8List _buildUsltFrame(String lyrics, {required int majorVersion}) {
    final body = BytesBuilder(copy: false);
    if (majorVersion == 4) {
      // Encoding 0x03 = UTF-8 (native to ID3v2.4)
      body.addByte(0x03);
      body.add(const [0x65, 0x6E, 0x67]); // 'eng'
      body.addByte(0x00); // Empty content descriptor terminator
      body.add(utf8.encode(lyrics));
    } else {
      // Encoding 0x01 = UTF-16 with BOM (universal in ID3v2.3)
      body.addByte(0x01);
      body.add(const [0x65, 0x6E, 0x67]); // 'eng'
      body.add(const [0x00, 0x00]); // Empty UTF-16 descriptor terminator
      body.add(const [0xFF, 0xFE]); // UTF-16LE BOM
      for (final unit in lyrics.codeUnits) {
        body.addByte(unit & 0xFF);
        body.addByte((unit >> 8) & 0xFF);
      }
    }
    final bodyBytes = body.takeBytes();

    final frame = BytesBuilder(copy: false);
    frame.add(const [0x55, 0x53, 0x4C, 0x54]); // 'USLT'
    frame.add(
      majorVersion == 4
          ? _encodeSyncSafe(bodyBytes.length)
          : _uint32BE(bodyBytes.length),
    );
    frame.add(const [0x00, 0x00]); // Frame flags
    frame.add(bodyBytes);
    return frame.takeBytes();
  }

  // ---------------------------------------------------------------------------
  // Binary & Atomic File Helpers
  // ---------------------------------------------------------------------------
  static void _atomicReplace(File target, Uint8List data) {
    final tmp = File('${target.path}.aura_tag_tmp');
    final bak = File('${target.path}.aura_bak');
    var movedToBackup = false;
    try {
      tmp.writeAsBytesSync(data, flush: true);
      if (bak.existsSync()) {
        bak.deleteSync();
      }
      if (target.existsSync()) {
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
        if (movedToBackup && !target.existsSync() && bak.existsSync()) {
          bak.renameSync(target.path);
        }
      } catch (_) {}
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      rethrow;
    }
  }

  static int _readSyncSafe(Uint8List b, int o) =>
      ((b[o] & 0x7F) << 21) |
      ((b[o + 1] & 0x7F) << 14) |
      ((b[o + 2] & 0x7F) << 7) |
      (b[o + 3] & 0x7F);

  static Uint8List _encodeSyncSafe(int v) => Uint8List.fromList([
        (v >> 21) & 0x7F,
        (v >> 14) & 0x7F,
        (v >> 7) & 0x7F,
        v & 0x7F,
      ]);

  static int _readUint32BE(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static Uint8List _uint32BE(int v) => Uint8List.fromList([
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ]);

  static Uint8List _uint32LE(int v) => Uint8List.fromList([
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ]);
}
