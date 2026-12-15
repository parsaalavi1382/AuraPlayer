part of 'metadata_scanner.dart';

/// Extracts null-byte (`\x00`) separated multi-value `TPE1` artists from
/// ID3v2.3/v2.4 MP3 headers (which `audio_metadata_reader` truncates at the
/// first `\x00`).
Future<List<String>> _extractId3v2MultiValueTpe1(File file) async {
  try {
    final raf = await file.open();
    try {
      final header = await raf.read(10);
      if (header.length < 10 ||
          header[0] != 0x49 ||
          header[1] != 0x44 ||
          header[2] != 0x33) {
        return const [];
      }
      final majorVersion = header[3];
      if (majorVersion < 3 || majorVersion > 4) return const [];

      final tagSize = ((header[6] & 0x7F) << 21) |
          ((header[7] & 0x7F) << 14) |
          ((header[8] & 0x7F) << 7) |
          (header[9] & 0x7F);
      final readLen = tagSize.clamp(0, 256 * 1024);
      if (readLen <= 0) return const [];

      final tagBytes = await raf.read(readLen);
      var pos = 0;
      while (pos + 10 <= tagBytes.length) {
        if (tagBytes[pos] == 0) break;
        final frameId = String.fromCharCodes(tagBytes, pos, pos + 4);
        final frameSize = majorVersion == 4
            ? ((tagBytes[pos + 4] & 0x7F) << 21) |
                  ((tagBytes[pos + 5] & 0x7F) << 14) |
                  ((tagBytes[pos + 6] & 0x7F) << 7) |
                  (tagBytes[pos + 7] & 0x7F)
            : (tagBytes[pos + 4] << 24) |
                  (tagBytes[pos + 5] << 16) |
                  (tagBytes[pos + 6] << 8) |
                  tagBytes[pos + 7];
        pos += 10;
        if (frameSize <= 0 || pos + frameSize > tagBytes.length) break;

        if (frameId == 'TPE1') {
          final encoding = tagBytes[pos];
          final payload = tagBytes.sublist(pos + 1, pos + frameSize);
          if (encoding == 0x03 || encoding == 0x00) {
            final decoded = encoding == 0x03
                ? utf8.decode(payload, allowMalformed: true)
                : latin1.decode(payload);
            final parts = decoded
                .split('\u0000')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList();
            if (parts.length > 1) return parts;
          }
          return const [];
        }
        pos += frameSize;
      }
    } finally {
      await raf.close();
    }
  } catch (_) {}
  return const [];
}

/// Reads the standard MP4 `aART` (Album Artist) atom from
/// `moov -> udta -> meta -> ilst`, which `audio_metadata_reader`'s
/// `Mp4Metadata` does not expose separately from `©ART`.
Future<String?> _extractMp4AlbumArtist(File file) async {
  try {
    final raf = await file.open();
    try {
      final fileLen = await raf.length();
      var pos = 0;
      while (pos + 8 <= fileLen) {
        await raf.setPosition(pos);
        final hdr = await raf.read(8);
        if (hdr.length < 8) break;
        final size = (hdr[0] << 24) | (hdr[1] << 16) | (hdr[2] << 8) | hdr[3];
        final name = String.fromCharCodes(hdr, 4, 8);
        var boxEnd = size == 0 ? fileLen : pos + size;
        if (size == 1 && pos + 16 <= fileLen) {
          final ext = await raf.read(8);
          if (ext.length < 8) break;
          final hi = (ext[0] << 24) | (ext[1] << 16) | (ext[2] << 8) | ext[3];
          final lo = (ext[4] << 24) | (ext[5] << 16) | (ext[6] << 8) | ext[7];
          boxEnd = pos + (hi * 0x100000000 + lo);
        }
        if (boxEnd <= pos || boxEnd > fileLen) break;
        if (name == 'moov') {
          final moovLen = (boxEnd - pos).clamp(0, 8 * 1024 * 1024);
          await raf.setPosition(pos);
          final moovBytes = await raf.read(moovLen);
          return _findAartInMoov(moovBytes);
        }
        pos = boxEnd;
      }
    } finally {
      await raf.close();
    }
  } catch (_) {}
  return null;
}

String? _findAartInMoov(Uint8List data) {
  int readU32(int o) =>
      (data[o] << 24) | (data[o + 1] << 16) | (data[o + 2] << 8) | data[o + 3];

  ({int start, int end})? findBox(int from, int to, String type) {
    var pos = from;
    while (pos + 8 <= to) {
      final size = readU32(pos);
      final name = String.fromCharCodes(data, pos + 4, pos + 8);
      final end = size == 0 ? to : pos + size;
      if (end <= pos || end > to) break;
      if (name == type) return (start: pos, end: end);
      pos = end;
    }
    return null;
  }

  final udta = findBox(8, data.length, 'udta');
  if (udta == null) return null;
  final meta = findBox(udta.start + 8, udta.end, 'meta');
  if (meta == null || meta.end - meta.start < 12) return null;
  final ilst = findBox(meta.start + 12, meta.end, 'ilst');
  if (ilst == null) return null;

  final aart = findBox(ilst.start + 8, ilst.end, 'aART');
  if (aart == null) return null;
  final dataBox = findBox(aart.start + 8, aart.end, 'data');
  if (dataBox == null || dataBox.end - dataBox.start <= 16) return null;
  final raw = Uint8List.sublistView(data, dataBox.start + 16, dataBox.end);
  return _nonEmptyOrNull(utf8.decode(raw, allowMalformed: true));
}

const MethodChannel _nativeMetadataChannel = MethodChannel(
  'com.auraplayer/metadata',
);

Future<_FallbackMetadata?> _parseFallbackMetadata(File file) async {
  try {
    final raf = await file.open();
    Uint8List head;
    int fileLen;
    try {
      fileLen = await raf.length();
      head = await raf.read(16);
    } finally {
      await raf.close();
    }
    if (head.length < 10) return null;

    // 1. MP4/M4A `ftyp` container (even if saved with a `.mp3` extension).
    if (head[4] == 0x66 &&
        head[5] == 0x74 &&
        head[6] == 0x79 &&
        head[7] == 0x70) {
      final tempDir = Directory.systemTemp;
      final tmpFile = File(
        p.join(
          tempDir.path,
          'aura_probe_${DateTime.now().microsecondsSinceEpoch}.m4a',
        ),
      );
      try {
        await file.copy(tmpFile.path);
        final tag = readAllMetadata(tmpFile, getImage: true);
        if (tag is Mp4Metadata) {
          final pic = tag.picture;
          final aart = await _extractMp4AlbumArtist(tmpFile);
          return _FallbackMetadata(
            title: _nonEmptyOrNull(tag.title),
            artists: _nonEmptyOrNull(tag.artist),
            album: _nonEmptyOrNull(tag.album),
            albumArtists: aart,
            year: (tag.year != null && tag.year!.year > 0)
                ? tag.year!.year.toString()
                : '',
            genres: _nonEmptyOrNull(tag.genre) != null
                ? [tag.genre!]
                : const [],
            durationSeconds: _durationToSeconds(tag.duration),
            trackNumber: (tag.trackNumber != null && tag.trackNumber! > 0)
                ? tag.trackNumber
                : null,
            lyrics: _nonEmptyOrNull(tag.lyrics),
            pictureBytes: pic?.bytes,
            pictureMime: pic?.mimetype,
          );
        }
      } catch (_) {
      } finally {
        try {
          if (await tmpFile.exists()) await tmpFile.delete();
        } catch (_) {}
      }
    }

    // 2. ID3v2.2 / v2.3 / v2.4 parser (handles UTF-16LE/BE, UTF-8, Latin-1,
    //    null-separated multi-value artists, and ID3v2.2 3-char frames).
    if (head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
      final major = head[3];
      if (major >= 2 && major <= 4) {
        final tagSize = ((head[6] & 0x7F) << 21) |
            ((head[7] & 0x7F) << 14) |
            ((head[8] & 0x7F) << 7) |
            (head[9] & 0x7F);
        final readLen = tagSize.clamp(0, 4 * 1024 * 1024);
        final raf2 = await file.open();
        Uint8List tagBytes;
        try {
          await raf2.setPosition(10);
          tagBytes = await raf2.read(readLen);
        } finally {
          await raf2.close();
        }
        final parsed = _parseId3v2Frames(tagBytes, major);
        if (parsed != null) return parsed;
      }
    }

    // 3. ID3v1 tail (`TAG` in last 128 bytes).
    if (fileLen >= 128) {
      final raf3 = await file.open();
      Uint8List tail;
      try {
        await raf3.setPosition(fileLen - 128);
        tail = await raf3.read(128);
      } finally {
        await raf3.close();
      }
      if (tail.length == 128 &&
          tail[0] == 0x54 &&
          tail[1] == 0x41 &&
          tail[2] == 0x47) {
        String readLatin(int s, int e) => latin1
            .decode(tail.sublist(s, e))
            .replaceAll('\u0000', '')
            .trim();
        final title = _nonEmptyOrNull(readLatin(3, 33));
        final artist = _nonEmptyOrNull(readLatin(33, 63));
        final album = _nonEmptyOrNull(readLatin(63, 93));
        final year = readLatin(93, 97);
        if (title != null || artist != null) {
          return _FallbackMetadata(
            title: title,
            artists: artist,
            album: album,
            year: year,
          );
        }
      }
    }
  } catch (_) {}
  return null;
}

_FallbackMetadata? _parseId3v2Frames(
  Uint8List tagBytes,
  int majorVersion,
) {
  String? title;
  List<String>? artists;
  String? album;
  String? albumArtist;
  String year = '';
  List<String> genres = const [];
  int? trackNum;
  String? lyrics;
  Uint8List? picBytes;
  String? picMime;

  var pos = 0;
  final isV22 = majorVersion == 2;
  final headerLen = isV22 ? 6 : 10;

  while (pos + headerLen <= tagBytes.length) {
    if (tagBytes[pos] == 0) break;
    final frameId = String.fromCharCodes(
      tagBytes,
      pos,
      pos + (isV22 ? 3 : 4),
    );
    int frameSize;
    if (isV22) {
      frameSize = (tagBytes[pos + 3] << 16) |
          (tagBytes[pos + 4] << 8) |
          tagBytes[pos + 5];
    } else if (majorVersion == 4) {
      frameSize = ((tagBytes[pos + 4] & 0x7F) << 21) |
          ((tagBytes[pos + 5] & 0x7F) << 14) |
          ((tagBytes[pos + 6] & 0x7F) << 7) |
          (tagBytes[pos + 7] & 0x7F);
    } else {
      frameSize = (tagBytes[pos + 4] << 24) |
          (tagBytes[pos + 5] << 16) |
          (tagBytes[pos + 6] << 8) |
          tagBytes[pos + 7];
    }
    pos += headerLen;
    if (frameSize <= 0 || pos + frameSize > tagBytes.length) break;

    final frame = Uint8List.sublistView(tagBytes, pos, pos + frameSize);
    pos += frameSize;

    if (frameId == 'TIT2' || frameId == 'TT2') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) title ??= parts.first;
    } else if (frameId == 'TPE1' || frameId == 'TP1') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) artists = parts;
    } else if (frameId == 'TALB' || frameId == 'TAL') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) album ??= parts.first;
    } else if (frameId == 'TPE2' || frameId == 'TP2') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) albumArtist ??= parts.first;
    } else if (frameId == 'TYER' || frameId == 'TDRC' || frameId == 'TYE') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty && year.isEmpty) year = parts.first;
    } else if (frameId == 'TCON' || frameId == 'TCO') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) genres = parts;
    } else if (frameId == 'TRCK' || frameId == 'TRK') {
      final parts = _decodeId3TextFrame(frame);
      if (parts.isNotEmpty) trackNum ??= _parseSlashNumber(parts.first);
    } else if ((frameId == 'APIC' || frameId == 'PIC') &&
        picBytes == null &&
        frame.length > 6) {
      final pic = _decodeId3PictureFrame(frame, isV22: isV22);
      if (pic != null) {
        picBytes = pic.$1;
        picMime = pic.$2;
      }
    }
  }

  if (title == null && artists == null && album == null && picBytes == null) {
    return null;
  }
  return _FallbackMetadata(
    title: title,
    artists: artists,
    album: album,
    albumArtists: albumArtist,
    year: year,
    genres: genres,
    trackNumber: trackNum,
    lyrics: lyrics,
    pictureBytes: picBytes,
    pictureMime: picMime,
  );
}

List<String> _decodeId3TextFrame(Uint8List frame) {
  if (frame.length < 2) return const [];
  final enc = frame[0];
  final payload = Uint8List.sublistView(frame, 1);
  String decoded;
  if (enc == 0x03) {
    decoded = utf8.decode(payload, allowMalformed: true);
  } else if (enc == 0x01 || enc == 0x02) {
    decoded = _decodeUtf16(payload, bigEndianDefault: enc == 0x02);
  } else {
    decoded = latin1.decode(payload);
  }
  return decoded
      .split('\u0000')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

String _decodeUtf16(
  Uint8List bytes, {
  required bool bigEndianDefault,
}) {
  if (bytes.length < 2) return '';
  var offset = 0;
  var littleEndian = !bigEndianDefault;
  if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
    littleEndian = true;
    offset = 2;
  } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
    littleEndian = false;
    offset = 2;
  }
  final units = <int>[];
  for (var i = offset; i + 1 < bytes.length; i += 2) {
    final u = littleEndian
        ? (bytes[i] | (bytes[i + 1] << 8))
        : ((bytes[i] << 8) | bytes[i + 1]);
    units.add(u);
  }
  return String.fromCharCodes(units);
}

(Uint8List, String)? _decodeId3PictureFrame(
  Uint8List frame, {
  required bool isV22,
}) {
  if (frame.length < 6) return null;
  final enc = frame[0];
  var pos = 1;
  String mime = 'image/jpeg';

  if (isV22) {
    if (pos + 3 >= frame.length) return null;
    final fmt = String.fromCharCodes(frame, pos, pos + 3).toUpperCase();
    mime = fmt == 'PNG' ? 'image/png' : 'image/jpeg';
    pos += 3;
  } else {
    final zeroIdx = frame.indexOf(0, pos);
    if (zeroIdx < 0) return null;
    mime = latin1.decode(frame.sublist(pos, zeroIdx)).trim();
    pos = zeroIdx + 1;
  }

  if (pos >= frame.length) return null;
  pos += 1; // skip picture type byte

  // Skip null-terminated description (1 or 2 bytes depending on encoding).
  if (enc == 0x01 || enc == 0x02) {
    while (pos + 1 < frame.length) {
      if (frame[pos] == 0 && frame[pos + 1] == 0) {
        pos += 2;
        break;
      }
      pos += 2;
    }
  } else {
    while (pos < frame.length) {
      if (frame[pos] == 0) {
        pos += 1;
        break;
      }
      pos += 1;
    }
  }

  if (pos >= frame.length) return null;
  return (Uint8List.sublistView(frame, pos), mime);
}

Future<_FallbackMetadata?> _extractNativeOrFfprobeMetadata(
  String filePath,
) async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final raw = await _nativeMetadataChannel
          .invokeMapMethod<String, dynamic>('extractMetadata', {
        'path': filePath,
      });
      if (raw != null) {
        final durMs = (raw['durationMs'] as num?)?.toDouble() ?? 0.0;
        final art = raw['artwork'] as Uint8List?;
        return _FallbackMetadata(
          title: _nonEmptyOrNull(raw['title']?.toString()),
          artists: _nonEmptyOrNull(raw['artist']?.toString()),
          album: _nonEmptyOrNull(raw['album']?.toString()),
          albumArtists: _nonEmptyOrNull(raw['albumArtist']?.toString()),
          year: raw['year']?.toString() ?? '',
          genres: _nonEmptyOrNull(raw['genre']?.toString()) != null
              ? [raw['genre'].toString()]
              : const [],
          durationSeconds: durMs > 0 ? durMs / 1000.0 : 0.0,
          trackNumber: _parseSlashNumber(raw['trackNumber']?.toString()),
          pictureBytes: art,
        );
      }
    } catch (_) {}
    return null;
  }

  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    try {
      final res = await Process.run(
        'ffprobe',
        [
          '-v',
          'quiet',
          '-print_format',
          'json',
          '-show_format',
          filePath,
        ],
      ).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0 && res.stdout is String) {
        final decoded = jsonDecode(res.stdout as String);
        if (decoded is Map<String, dynamic>) {
          final format = decoded['format'] as Map<String, dynamic>?;
          final tags = format?['tags'] as Map<String, dynamic>?;
          final durStr = format?['duration']?.toString();
          final durSec = double.tryParse(durStr ?? '') ?? 0.0;
          String? tagVal(String k) => _nonEmptyOrNull(
            (tags?[k] ?? tags?[k.toUpperCase()] ?? tags?[k.toLowerCase()])
                ?.toString(),
          );
          return _FallbackMetadata(
            title: tagVal('title'),
            artists: tagVal('artist'),
            album: tagVal('album'),
            albumArtists: tagVal('album_artist'),
            year: tagVal('date') ?? '',
            genres: tagVal('genre') != null ? [tagVal('genre')!] : const [],
            durationSeconds: durSec,
            trackNumber: _parseSlashNumber(tagVal('track')),
          );
        }
      }
    } catch (_) {}
  }
  return null;
}

String? _nonEmptyOrNull(String? value) {
  if (value == null) return null;
  final cleaned = value.replaceAll('\u0000', '').trim();
  return cleaned.isEmpty ? null : cleaned;
}

double _durationToSeconds(Duration? duration) {
  if (duration == null) return 0.0;
  return duration.inMilliseconds / 1000.0;
}

int? _parseSlashNumber(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final head = raw.split('/').first.trim();
  return int.tryParse(head);
}

class _FallbackMetadata {
  final String? title;
  final Object? artists;
  final String? album;
  final Object? albumArtists;
  final String year;
  final List<String> genres;
  final double durationSeconds;
  final int? trackNumber;
  final String? lyrics;
  final Uint8List? pictureBytes;
  final String? pictureMime;

  const _FallbackMetadata({
    this.title,
    this.artists,
    this.album,
    this.albumArtists,
    this.year = '',
    this.genres = const [],
    this.durationSeconds = 0.0,
    this.trackNumber,
    this.lyrics,
    this.pictureBytes,
    this.pictureMime,
  });
}
