import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

/// Partial metadata/artwork/lyrics patch applied via strict Read-Modify-Write
/// so untouched tags, cover art, and embedded lyrics are always preserved.
class MetadataPatch {
  final String? title;
  final List<String>? artists;
  final String? album;
  final List<String>? albumArtists;
  final List<String>? genres;
  final String? year;
  final bool updateTrackNumber;
  final int? trackNumber;
  final bool updateDiscNumber;
  final int? discNumber;
  final bool updateCover;
  final bool removeCover;
  final String? coverFilePath;
  final String? coverMime;
  final bool updateEmbeddedLyrics;
  final String? embeddedLyrics;

  const MetadataPatch({
    this.title,
    this.artists,
    this.album,
    this.albumArtists,
    this.genres,
    this.year,
    this.updateTrackNumber = false,
    this.trackNumber,
    this.updateDiscNumber = false,
    this.discNumber,
    this.updateCover = false,
    this.removeCover = false,
    this.coverFilePath,
    this.coverMime,
    this.updateEmbeddedLyrics = false,
    this.embeddedLyrics,
  });

  bool get hasMetadataEdits =>
      title != null ||
      artists != null ||
      album != null ||
      albumArtists != null ||
      genres != null ||
      year != null ||
      updateTrackNumber ||
      updateDiscNumber ||
      updateCover;

  MetadataPatch merge(MetadataPatch newer) {
    return MetadataPatch(
      title: newer.title ?? title,
      artists: newer.artists ?? artists,
      album: newer.album ?? album,
      albumArtists: newer.albumArtists ?? albumArtists,
      genres: newer.genres ?? genres,
      year: newer.year ?? year,
      updateTrackNumber: newer.updateTrackNumber || updateTrackNumber,
      trackNumber: newer.updateTrackNumber ? newer.trackNumber : trackNumber,
      updateDiscNumber: newer.updateDiscNumber || updateDiscNumber,
      discNumber: newer.updateDiscNumber ? newer.discNumber : discNumber,
      updateCover: newer.updateCover || updateCover,
      removeCover: newer.updateCover ? newer.removeCover : removeCover,
      coverFilePath: newer.updateCover ? newer.coverFilePath : coverFilePath,
      coverMime: newer.updateCover ? newer.coverMime : coverMime,
      updateEmbeddedLyrics:
          newer.updateEmbeddedLyrics || updateEmbeddedLyrics,
      embeddedLyrics:
          newer.updateEmbeddedLyrics ? newer.embeddedLyrics : embeddedLyrics,
    );
  }

  Map<String, dynamic> toJson() => {
        if (title != null) 'title': title,
        if (artists != null) 'artists': artists,
        if (album != null) 'album': album,
        if (albumArtists != null) 'albumArtists': albumArtists,
        if (genres != null) 'genres': genres,
        if (year != null) 'year': year,
        'updateTrackNumber': updateTrackNumber,
        if (trackNumber != null) 'trackNumber': trackNumber,
        'updateDiscNumber': updateDiscNumber,
        if (discNumber != null) 'discNumber': discNumber,
        'updateCover': updateCover,
        'removeCover': removeCover,
        if (coverFilePath != null) 'coverFilePath': coverFilePath,
        if (coverMime != null) 'coverMime': coverMime,
        'updateEmbeddedLyrics': updateEmbeddedLyrics,
        if (embeddedLyrics != null) 'embeddedLyrics': embeddedLyrics,
      };

  factory MetadataPatch.fromJson(Map<String, dynamic> map) {
    List<String>? listOf(String k) {
      final raw = map[k];
      if (raw is List) {
        return raw.map((e) => e.toString()).toList();
      }
      return null;
    }

    return MetadataPatch(
      title: map['title'] as String?,
      artists: listOf('artists'),
      album: map['album'] as String?,
      albumArtists: listOf('albumArtists'),
      genres: listOf('genres'),
      year: map['year'] as String?,
      updateTrackNumber: (map['updateTrackNumber'] as bool?) ?? false,
      trackNumber: (map['trackNumber'] as num?)?.toInt(),
      updateDiscNumber: (map['updateDiscNumber'] as bool?) ?? false,
      discNumber: (map['discNumber'] as num?)?.toInt(),
      updateCover: (map['updateCover'] as bool?) ?? false,
      removeCover: (map['removeCover'] as bool?) ?? false,
      coverFilePath: map['coverFilePath'] as String?,
      coverMime: map['coverMime'] as String?,
      updateEmbeddedLyrics: (map['updateEmbeddedLyrics'] as bool?) ?? false,
      embeddedLyrics: map['embeddedLyrics'] as String?,
    );
  }
}

/// Pure-Dart, cross-platform Read-Modify-Write audio tag writer for `.flac`,
/// `.mp3`, and `.m4a`/`.mp4`/`.aac`.
///
/// Preserves every untouched tag frame, Vorbis comment, cover picture, and
/// embedded lyrics block byte-for-byte.
class EmbeddedMetadataWriter {
  EmbeddedMetadataWriter._();

  static const Set<String> kSupportedExtensions = {
    '.mp3',
    '.flac',
    '.m4a',
    '.mp4',
    '.aac',
  };

  static bool isSupportedPath(String path) =>
      kSupportedExtensions.contains(p.extension(path).toLowerCase());

  /// Offloads binary Read-Modify-Write tag patching to a background isolate so
  /// large FLAC/MP3/M4A file rewrites never block the UI thread.
  static Future<void> writeAsync(File file, MetadataPatch patch) {
    final path = file.path;
    return Isolate.run(() => write(File(path), patch));
  }

  static void write(File file, MetadataPatch patch) {
    final ext = p.extension(file.path).toLowerCase();
    Uint8List? coverBytes;
    if (patch.updateCover && !patch.removeCover && patch.coverFilePath != null) {
      final f = File(patch.coverFilePath!);
      if (f.existsSync()) {
        coverBytes = f.readAsBytesSync();
      }
    }
    final coverMime = patch.coverMime ?? _inferMime(patch.coverFilePath);

    switch (ext) {
      case '.flac':
        _writeFlac(file, patch, coverBytes: coverBytes, coverMime: coverMime);
      case '.mp3':
        _writeMp3(file, patch, coverBytes: coverBytes, coverMime: coverMime);
      case '.m4a':
      case '.mp4':
      case '.aac':
        _writeMp4(file, patch, coverBytes: coverBytes, coverMime: coverMime);
      default:
        throw UnsupportedError('Unsupported container for tag writing: $ext');
    }

    if (patch.updateCover && patch.removeCover) {
      try {
        final verified = readMetadata(file, getImage: true);
        if (verified.pictures.isNotEmpty) {
          throw StateError(
            'Failed to strip embedded cover art from ${p.basename(file.path)}.',
          );
        }
      } catch (e) {
        if (e is StateError) rethrow;
      }
    }
  }

  static String _inferMime(String? path) {
    if (path == null) return 'image/jpeg';
    final ext = p.extension(path).toLowerCase();
    if (ext == '.png') return 'image/png';
    if (ext == '.webp') return 'image/webp';
    return 'image/jpeg';
  }

  // ---------------------------------------------------------------------------
  // MP4 / M4A / AAC
  // ---------------------------------------------------------------------------
  static void _writeMp4(
    File file,
    MetadataPatch patch, {
    Uint8List? coverBytes,
    required String coverMime,
  }) {
    updateMetadata(file, (meta) {
      if (patch.title != null) meta.setTitle(patch.title);
      if (patch.artists != null) {
        meta.setArtist(
          patch.artists!.isEmpty ? null : patch.artists!.join('; '),
        );
      }
      if (patch.album != null) meta.setAlbum(patch.album);
      if (patch.genres != null) {
        meta.setGenres(
          patch.genres!.isEmpty ? const [] : [patch.genres!.join('; ')],
        );
      }
      if (patch.year != null) {
        final yr = int.tryParse(patch.year!.trim());
        meta.setYear(yr != null && yr > 0 ? DateTime(yr) : null);
      }
      if (patch.updateTrackNumber) {
        meta.setTrackNumber(patch.trackNumber);
      }
      if (patch.updateDiscNumber) {
        meta.setCD(patch.discNumber, null);
      }
      if (patch.updateCover) {
        if (patch.removeCover || coverBytes == null) {
          meta.setPictures(const []);
        } else {
          meta.setPictures([
            Picture(coverBytes, coverMime, PictureType.coverFront),
          ]);
        }
      }
      if (patch.updateEmbeddedLyrics) {
        final cleaned = (patch.embeddedLyrics == null ||
                patch.embeddedLyrics!.trim().isEmpty)
            ? null
            : patch.embeddedLyrics;
        meta.setLyrics(cleaned);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // FLAC (Preserves all blocks & untouched Vorbis comments byte-for-byte)
  // ---------------------------------------------------------------------------
  static void _writeFlac(
    File file,
    MetadataPatch patch, {
    Uint8List? coverBytes,
    required String coverMime,
  }) {
    final bytes = file.readAsBytesSync();
    if (bytes.length < 8 ||
        bytes[0] != 0x66 ||
        bytes[1] != 0x4C ||
        bytes[2] != 0x61 ||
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

    // Patch Vorbis Comment block (type 4)
    final commentIdx = blocks.indexWhere((b) => b.type == 4);
    final updatedComments = _patchVorbisComments(
      commentIdx >= 0 ? blocks[commentIdx].data : null,
      patch,
    );
    if (commentIdx >= 0) {
      blocks[commentIdx] = (type: 4, data: updatedComments);
    } else if (blocks.isNotEmpty) {
      blocks.insert(1, (type: 4, data: updatedComments));
    } else {
      blocks.add((type: 4, data: updatedComments));
    }

    // Patch Picture block (type 6) only if updateCover is true
    if (patch.updateCover) {
      blocks.removeWhere((b) => b.type == 6);
      if (!patch.removeCover && coverBytes != null && coverBytes.isNotEmpty) {
        final picBlock = _buildFlacPictureBlock(coverBytes, coverMime);
        final insertAt = blocks.length > 1 ? 2 : blocks.length;
        blocks.insert(insertAt, (type: 6, data: picBlock));
      }
    }

    final out = BytesBuilder(copy: false);
    out.add(const [0x66, 0x4C, 0x61, 0x43]);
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

  static Uint8List _patchVorbisComments(
    Uint8List? existing,
    MetadataPatch patch,
  ) {
    final replaceKeys = <String>{
      if (patch.title != null) 'TITLE',
      if (patch.artists != null) 'ARTIST',
      if (patch.album != null) 'ALBUM',
      if (patch.albumArtists != null) ...['ALBUMARTIST', 'ALBUM ARTIST'],
      if (patch.genres != null) 'GENRE',
      if (patch.year != null) ...['DATE', 'YEAR'],
      if (patch.updateTrackNumber) 'TRACKNUMBER',
      if (patch.updateDiscNumber) 'DISCNUMBER',
      if (patch.updateEmbeddedLyrics) ...['LYRICS', 'UNSYNCEDLYRICS'],
      if (patch.updateCover && patch.removeCover) ...[
        'METADATA_BLOCK_PICTURE',
        'COVERART',
      ],
    };

    Uint8List vendorBytes = Uint8List.fromList(utf8.encode('AuraPlayer'));
    final kept = <Uint8List>[];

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
          final raw = Uint8List.sublistView(existing, pos, pos + len);
          pos += len;
          final decoded = utf8.decode(raw, allowMalformed: true);
          final eq = decoded.indexOf('=');
          final key = eq > 0 ? decoded.substring(0, eq).trim().toUpperCase() : '';
          if (replaceKeys.contains(key)) continue;
          kept.add(raw);
        }
      }
    }

    void addComment(String key, String? val) {
      if (val == null || val.trim().isEmpty) return;
      kept.add(Uint8List.fromList(utf8.encode('$key=$val')));
    }

    if (patch.title != null) addComment('TITLE', patch.title);
    if (patch.artists != null && patch.artists!.isNotEmpty) {
      addComment('ARTIST', patch.artists!.join('; '));
    }
    if (patch.album != null) addComment('ALBUM', patch.album);
    if (patch.albumArtists != null && patch.albumArtists!.isNotEmpty) {
      addComment('ALBUMARTIST', patch.albumArtists!.join('; '));
    }
    if (patch.genres != null && patch.genres!.isNotEmpty) {
      addComment('GENRE', patch.genres!.join('; '));
    }
    if (patch.year != null && patch.year!.trim().isNotEmpty) {
      addComment('DATE', patch.year!.trim());
    }
    if (patch.updateTrackNumber &&
        patch.trackNumber != null &&
        patch.trackNumber! > 0) {
      addComment('TRACKNUMBER', patch.trackNumber.toString());
    }
    if (patch.updateDiscNumber &&
        patch.discNumber != null &&
        patch.discNumber! > 0) {
      addComment('DISCNUMBER', patch.discNumber.toString());
    }
    if (patch.updateEmbeddedLyrics) {
      final lyr = patch.embeddedLyrics;
      if (lyr != null && lyr.trim().isNotEmpty) {
        addComment('LYRICS', lyr);
      }
    }

    final out = BytesBuilder(copy: false);
    out.add(_uint32LE(vendorBytes.length));
    out.add(vendorBytes);
    out.add(_uint32LE(kept.length));
    for (final c in kept) {
      out.add(_uint32LE(c.length));
      out.add(c);
    }
    return out.takeBytes();
  }

  static Uint8List _buildFlacPictureBlock(Uint8List imageBytes, String mime) {
    final mimeBytes = ascii.encode(mime);
    final b = BytesBuilder(copy: false);
    b.add(_uint32BE(3)); // Front Cover
    b.add(_uint32BE(mimeBytes.length));
    b.add(mimeBytes);
    b.add(_uint32BE(0)); // description len
    b.add(_uint32BE(0)); // width
    b.add(_uint32BE(0)); // height
    b.add(_uint32BE(0)); // depth
    b.add(_uint32BE(0)); // indexed colors
    b.add(_uint32BE(imageBytes.length));
    b.add(imageBytes);
    return b.takeBytes();
  }

  // ---------------------------------------------------------------------------
  // MP3 (ID3v2.3 / ID3v2.4 — preserves all untouched frames byte-for-byte)
  // ---------------------------------------------------------------------------
  static void _writeMp3(
    File file,
    MetadataPatch patch, {
    Uint8List? coverBytes,
    required String coverMime,
  }) {
    final bytes = file.readAsBytesSync();
    if (bytes.isEmpty) throw const FormatException('Empty MP3 file.');

    final replaceIds = <String>{
      if (patch.title != null) 'TIT2',
      if (patch.artists != null) 'TPE1',
      if (patch.album != null) 'TALB',
      if (patch.albumArtists != null) 'TPE2',
      if (patch.genres != null) 'TCON',
      if (patch.year != null) ...['TYER', 'TDRC', 'TDAT'],
      if (patch.updateTrackNumber) 'TRCK',
      if (patch.updateDiscNumber) 'TPOS',
      if (patch.updateCover) 'APIC',
      if (patch.updateEmbeddedLyrics) 'USLT',
    };

    var majorVersion = 4;
    final keptFrames = <Uint8List>[];
    var audioOffset = 0;

    if (bytes.length >= 10 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33 &&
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
          if (bytes[pos] == 0x00) break;
          final frameId = String.fromCharCodes(bytes.sublist(pos, pos + 4));
          final frameSize = majorVersion == 4
              ? _readSyncSafe(bytes, pos + 4)
              : _readUint32BE(bytes, pos + 4);
          if (frameSize <= 0 || pos + 10 + frameSize > tagEnd) break;
          if (!replaceIds.contains(frameId)) {
            keptFrames.add(
              Uint8List.sublistView(bytes, pos, pos + 10 + frameSize),
            );
          }
          pos += 10 + frameSize;
        }
        audioOffset = tagEnd + (hasFooter ? 10 : 0);
      }
    }

    final frames = BytesBuilder(copy: false);
    for (final f in keptFrames) {
      frames.add(f);
    }

    void addText(String id, String? val) {
      if (val == null || val.trim().isEmpty) return;
      frames.add(_buildTextFrame(id, val, majorVersion: majorVersion));
    }

    if (patch.title != null) addText('TIT2', patch.title);
    if (patch.artists != null && patch.artists!.isNotEmpty) {
      addText('TPE1', patch.artists!.join('; '));
    }
    if (patch.album != null) addText('TALB', patch.album);
    if (patch.albumArtists != null && patch.albumArtists!.isNotEmpty) {
      addText('TPE2', patch.albumArtists!.join('; '));
    }
    if (patch.genres != null && patch.genres!.isNotEmpty) {
      addText('TCON', patch.genres!.join('; '));
    }
    if (patch.year != null && patch.year!.trim().isNotEmpty) {
      addText(majorVersion == 4 ? 'TDRC' : 'TYER', patch.year!.trim());
    }
    if (patch.updateTrackNumber &&
        patch.trackNumber != null &&
        patch.trackNumber! > 0) {
      addText('TRCK', patch.trackNumber.toString());
    }
    if (patch.updateDiscNumber &&
        patch.discNumber != null &&
        patch.discNumber! > 0) {
      addText('TPOS', patch.discNumber.toString());
    }
    if (patch.updateCover &&
        !patch.removeCover &&
        coverBytes != null &&
        coverBytes.isNotEmpty) {
      frames.add(
        _buildApicFrame(coverBytes, coverMime, majorVersion: majorVersion),
      );
    }
    if (patch.updateEmbeddedLyrics &&
        patch.embeddedLyrics != null &&
        patch.embeddedLyrics!.trim().isNotEmpty) {
      frames.add(
        _buildUsltFrame(patch.embeddedLyrics!, majorVersion: majorVersion),
      );
    }

    final payload = frames.takeBytes();
    final out = BytesBuilder(copy: false);
    if (payload.isNotEmpty) {
      out.add([0x49, 0x44, 0x33, majorVersion, 0x00, 0x00]);
      out.add(_encodeSyncSafe(payload.length));
      out.add(payload);
    }
    out.add(Uint8List.sublistView(bytes, audioOffset));
    _atomicReplace(file, out.takeBytes());
  }

  static Uint8List _buildTextFrame(
    String id,
    String text, {
    required int majorVersion,
  }) {
    final body = BytesBuilder(copy: false);
    if (majorVersion == 4) {
      body.addByte(0x03); // UTF-8
      body.add(utf8.encode(text));
    } else {
      body.addByte(0x01); // UTF-16LE with BOM (universal in ID3v2.3)
      body.add(const [0xFF, 0xFE]);
      for (final u in text.codeUnits) {
        body.addByte(u & 0xFF);
        body.addByte((u >> 8) & 0xFF);
      }
    }
    final b = body.takeBytes();
    final frame = BytesBuilder(copy: false);
    frame.add(id.codeUnits);
    frame.add(
      majorVersion == 4 ? _encodeSyncSafe(b.length) : _uint32BE(b.length),
    );
    frame.add(const [0x00, 0x00]);
    frame.add(b);
    return frame.takeBytes();
  }

  static Uint8List _buildApicFrame(
    Uint8List imageBytes,
    String mime, {
    required int majorVersion,
  }) {
    final body = BytesBuilder(copy: false);
    body.addByte(0x00); // Latin-1 encoding for mime/description
    body.add(ascii.encode(mime));
    body.addByte(0x00); // mime terminator
    body.addByte(0x03); // Picture type: Front Cover
    body.addByte(0x00); // empty description terminator
    body.add(imageBytes);
    final b = body.takeBytes();

    final frame = BytesBuilder(copy: false);
    frame.add(const [0x41, 0x50, 0x49, 0x43]); // 'APIC'
    frame.add(
      majorVersion == 4 ? _encodeSyncSafe(b.length) : _uint32BE(b.length),
    );
    frame.add(const [0x00, 0x00]);
    frame.add(b);
    return frame.takeBytes();
  }

  static Uint8List _buildUsltFrame(String lyrics, {required int majorVersion}) {
    final body = BytesBuilder(copy: false);
    if (majorVersion == 4) {
      body.addByte(0x03);
      body.add(const [0x65, 0x6E, 0x67]);
      body.addByte(0x00);
      body.add(utf8.encode(lyrics));
    } else {
      body.addByte(0x01);
      body.add(const [0x65, 0x6E, 0x67]);
      body.add(const [0x00, 0x00]);
      body.add(const [0xFF, 0xFE]);
      for (final u in lyrics.codeUnits) {
        body.addByte(u & 0xFF);
        body.addByte((u >> 8) & 0xFF);
      }
    }
    final b = body.takeBytes();
    final frame = BytesBuilder(copy: false);
    frame.add(const [0x55, 0x53, 0x4C, 0x54]);
    frame.add(
      majorVersion == 4 ? _encodeSyncSafe(b.length) : _uint32BE(b.length),
    );
    frame.add(const [0x00, 0x00]);
    frame.add(b);
    return frame.takeBytes();
  }

  static void _atomicReplace(File target, Uint8List data) {
    final tmp = File('${target.path}.aura_tag_tmp');
    try {
      tmp.writeAsBytesSync(data, flush: true);
      if (target.existsSync()) {
        target.deleteSync();
      }
      tmp.renameSync(target.path);
    } catch (_) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      target.writeAsBytesSync(data, flush: true);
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
