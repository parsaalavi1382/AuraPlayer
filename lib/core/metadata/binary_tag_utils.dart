import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Shared binary tag-patching and safe backup-based atomic file replacement
/// utilities used by `EmbeddedMetadataWriter` and `EmbeddedLyricsWriter`.

/// Atomically replaces [target] with [data] using a temp file and backup:
/// 1. Writes [data] to `${target.path}.aura_tag_tmp` with `flush: true`.
/// 2. If [target] exists, renames it to `${target.path}.aura_bak`.
/// 3. Renames `tmp` to [target].
/// 4. Deletes the backup only after `tmp.renameSync` succeeds; restores the
///    backup on any failure so the original audio file is never lost.
void atomicReplaceFile(File target, Uint8List data) {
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

/// Builds an ID3v2.3 or ID3v2.4 `USLT` (Unsynchronised Lyrics) frame.
Uint8List buildId3UsltFrame(String lyrics, {required int majorVersion}) {
  final body = BytesBuilder(copy: false);
  if (majorVersion == 4) {
    // Encoding 0x03 = UTF-8
    body.addByte(0x03);
    body.add(const [0x65, 0x6E, 0x67]); // 'eng'
    body.addByte(0x00); // Empty UTF-8 content descriptor terminator
    body.add(utf8.encode(lyrics));
  } else {
    // Encoding 0x01 = UTF-16LE with BOM (universal in ID3v2.3)
    body.addByte(0x01);
    body.add(const [0x65, 0x6E, 0x67]); // 'eng'
    body.add(const [0x00, 0x00]); // Empty UTF-16 descriptor terminator
    body.add(const [0xFF, 0xFE]); // UTF-16LE BOM
    for (final unit in lyrics.codeUnits) {
      body.addByte(unit & 0xFF);
      body.addByte((unit >> 8) & 0xFF);
    }
  }
  final b = body.takeBytes();
  final frame = BytesBuilder(copy: false);
  frame.add(const [0x55, 0x53, 0x4C, 0x54]); // 'USLT'
  frame.add(
    majorVersion == 4 ? encodeId3SyncSafe(b.length) : encodeUint32BE(b.length),
  );
  frame.add(const [0x00, 0x00]); // Frame flags
  frame.add(b);
  return frame.takeBytes();
}

int readId3SyncSafe(Uint8List b, int o) =>
    ((b[o] & 0x7F) << 21) |
    ((b[o + 1] & 0x7F) << 14) |
    ((b[o + 2] & 0x7F) << 7) |
    (b[o + 3] & 0x7F);

Uint8List encodeId3SyncSafe(int v) => Uint8List.fromList([
      (v >> 21) & 0x7F,
      (v >> 14) & 0x7F,
      (v >> 7) & 0x7F,
      v & 0x7F,
    ]);

int readUint32BE(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

Uint8List encodeUint32BE(int v) => Uint8List.fromList([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);

Uint8List encodeUint32LE(int v) => Uint8List.fromList([
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);
