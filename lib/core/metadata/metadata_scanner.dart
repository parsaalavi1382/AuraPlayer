import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../models/track.dart';
import '../artist_splitter.dart';
import '../database/app_database.dart';


part 'tag_fallback_extractor.dart';
/// Progress callback invoked as each file is processed during folder scanning:
/// `(currentIndex, totalFiles, currentFilename)`.
typedef ScanProgressCallback = void Function(
  int currentIndex,
  int totalCount,
  String currentFilename,
);

/// Result summary returned after scanning one or more music directories.
class ScanSummary {
  final int added;
  final int updated;
  final int skipped;
  final List<String> missingPaths;
  final int totalFound;

  const ScanSummary({
    required this.added,
    required this.updated,
    required this.skipped,
    required this.missingPaths,
    required this.totalFound,
  });
}

/// Pure Dart audio folder scanner and metadata/artwork extractor.
///
/// Mirrors `python/core/scanner.py` and `python/core/metadata_reader.py`
/// with zero Flutter UI dependencies.
class MetadataScanner {
  /// Small bounded LRU cache for on-demand raw artwork byte lookups.
  static final LinkedHashMap<String, Uint8List?> _artBytesCache =
      LinkedHashMap<String, Uint8List?>();
  static const int _maxMemoryArtEntries = 64;

  /// Recursively discovers supported audio files under [folderPath].
  ///
  /// Handles permission errors on restricted subdirectories gracefully so a
  /// single unreadable subfolder never aborts scanning.
  static Future<List<String>> findAudioFiles(String folderPath) async {
    final dir = Directory(folderPath);
    if (!await dir.exists()) return const [];

    final found = <String>[];
    final stream = dir
        .list(recursive: true, followLinks: false)
        .handleError((Object _) {});

    await for (final entity in stream) {
      if (entity is File) {
        final ext = p.extension(entity.path).toLowerCase();
        if (isAudioExtensionSupportedOnPlatform(ext, isIos: Platform.isIOS)) {
          found.add(p.normalize(entity.path));
        }
      }
    }
    found.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return found;
  }

  /// Parses tags and optionally caches embedded cover art to [artworkCacheDir].
  ///
  /// Uses `readAllMetadata` from `audio_metadata_reader` to preserve:
  /// - MP3 `TPE1` (`leadPerformer`) vs `TPE2` (`bandOrOrchestra` album artist)
  /// - Vorbis (`FLAC`/`OGG`) multi-value `ARTIST` and `ALBUMARTIST` tag lists
  /// - MP4 (`M4A`), RIFF (`WAV`), and APE tags
  ///
  /// Corrupt or untagged files never abort scanning—returns a fallback [Track]
  /// matching `python/core/metadata_reader.py`.
  static Future<Track> readTrackMetadata(
    String filePath, {
    required String sourceFolder,
    required List<String> artistSeparators,
    String? artworkCacheDir,
    Track? previousTrack,
  }) async {
    final normalizedPath = p.normalize(filePath);
    final file = File(normalizedPath);
    final filenameStem = p.basenameWithoutExtension(normalizedPath);

    int? mtimeMs;
    int? fileSize;
    try {
      final stat = await file.stat();
      mtimeMs = stat.modified.millisecondsSinceEpoch;
      fileSize = stat.size;
    } catch (_) {}

    String? rawTitle;
    Object? rawArtists;
    String? rawAlbum;
    Object? rawAlbumArtists;
    String year = '';
    List<String> genres = const [];
    double durationSeconds = 0.0;
    int discNumber = 0;
    int? trackNumber;
    String? embeddedLyrics;
    Picture? chosenPicture;
    Uint8List? fallbackPictureBytes;
    String? fallbackPictureMime;
    bool primaryFailed = false;

    try {
      final tag = await Isolate.run(
        () => readAllMetadata(File(normalizedPath), getImage: true),
      );
      switch (tag) {
        case Mp3Metadata m:
          rawTitle = _nonEmptyOrNull(m.songName);
          final multiTpe1 = await _extractId3v2MultiValueTpe1(file);
          final artistItems = <String>[
            if (multiTpe1.isNotEmpty)
              ...multiTpe1
            else if (_nonEmptyOrNull(m.leadPerformer) != null)
              m.leadPerformer!,
            if (m.customMetadata['GUEST ARTIST'] != null)
              m.customMetadata['GUEST ARTIST']!,
          ];
          rawArtists = artistItems.isNotEmpty
              ? artistItems
              : _nonEmptyOrNull(m.originalArtist);
          rawAlbum = _nonEmptyOrNull(m.album);
          rawAlbumArtists = _nonEmptyOrNull(m.bandOrOrchestra);
          final yr = m.originalReleaseYear ?? m.year;
          if (yr != null && yr > 0) {
            year = yr.toString();
          } else if (_nonEmptyOrNull(m.date) != null) {
            year = m.date!.trim();
          }
          genres = m.genres;
          durationSeconds = _durationToSeconds(m.duration);
          discNumber = m.discNumber ?? _parseSlashNumber(m.partOfSet) ?? 0;
          trackNumber = m.trackNumber;
          embeddedLyrics = _nonEmptyOrNull(m.lyric);
          chosenPicture = _pickBestPicture(m.pictures);

        case VorbisMetadata m:
          rawTitle = _nonEmptyOrNull(m.title.firstOrNull);
          rawArtists = m.artist.isNotEmpty ? m.artist : m.performer;
          rawAlbum = _nonEmptyOrNull(m.album.firstOrNull);
          rawAlbumArtists = m.albumArtist.isNotEmpty ? m.albumArtist : null;
          if (m.date.isNotEmpty && m.date.first.year > 0) {
            year = m.date.first.year.toString();
          }
          genres = m.genres;
          durationSeconds = _durationToSeconds(m.duration);
          discNumber = m.discNumber ?? 0;
          trackNumber = m.trackNumber.firstOrNull;
          embeddedLyrics = _nonEmptyOrNull(m.lyric);
          chosenPicture = _pickBestPicture(m.pictures);

        case Mp4Metadata m:
          rawTitle = _nonEmptyOrNull(m.title);
          rawArtists = _nonEmptyOrNull(m.artist);
          rawAlbum = _nonEmptyOrNull(m.album);
          rawAlbumArtists = null;
          if (m.year != null && m.year!.year > 0) {
            year = m.year!.year.toString();
          }
          genres = _nonEmptyOrNull(m.genre) != null ? [m.genre!] : const [];
          durationSeconds = _durationToSeconds(m.duration);
          discNumber = m.discNumber ?? 0;
          trackNumber = (m.trackNumber != null && m.trackNumber! > 0)
              ? m.trackNumber
              : null;
          embeddedLyrics = _nonEmptyOrNull(m.lyrics);
          chosenPicture = m.picture;

        case RiffMetadata m:
          rawTitle = _nonEmptyOrNull(m.title);
          rawArtists = _nonEmptyOrNull(m.artist);
          rawAlbum = _nonEmptyOrNull(m.album);
          if (m.year != null && m.year!.year > 0) {
            year = m.year!.year.toString();
          }
          genres = _nonEmptyOrNull(m.genre) != null ? [m.genre!] : const [];
          durationSeconds = _durationToSeconds(m.duration);
          trackNumber = m.trackNumber;
          chosenPicture = _pickBestPicture(m.pictures);

        case ApeMetadata m:
          rawTitle = _nonEmptyOrNull(m.title);
          rawArtists = _nonEmptyOrNull(m.artist) ?? m.performer;
          rawAlbum = _nonEmptyOrNull(m.album);
          rawAlbumArtists = _nonEmptyOrNull(m.albumArtist);
          if (m.date != null && m.date!.year > 0) {
            year = m.date!.year.toString();
          }
          genres = m.genres;
          durationSeconds = _durationToSeconds(m.duration);
          discNumber = m.discNumber ?? 0;
          trackNumber = m.trackNumber;
          embeddedLyrics = _nonEmptyOrNull(m.lyric);
          chosenPicture = _pickBestPicture(m.pictures);
      }
    } catch (_) {
      primaryFailed = true;
    }

    // Secondary Dart fallback (ID3v2.2 / v2.3 / v2.4, MP4 `ftyp` even when
    // misnamed as `.mp3`, and ID3v1) whenever primary parser fails or misses tags.
    if (primaryFailed || rawTitle == null || rawArtists == null) {
      final dartFallback = await _parseFallbackMetadata(file);
      if (dartFallback != null) {
        rawTitle ??= dartFallback.title;
        rawArtists ??= dartFallback.artists;
        rawAlbum ??= dartFallback.album;
        rawAlbumArtists ??= dartFallback.albumArtists;
        if (year.isEmpty && dartFallback.year.isNotEmpty) {
          year = dartFallback.year;
        }
        if (genres.isEmpty && dartFallback.genres.isNotEmpty) {
          genres = dartFallback.genres;
        }
        if (durationSeconds <= 0 && dartFallback.durationSeconds > 0) {
          durationSeconds = dartFallback.durationSeconds;
        }
        trackNumber ??= dartFallback.trackNumber;
        embeddedLyrics ??= dartFallback.lyrics;
        if (chosenPicture == null && dartFallback.pictureBytes != null) {
          fallbackPictureBytes = dartFallback.pictureBytes;
          fallbackPictureMime = dartFallback.pictureMime;
        }
      }
    }

    // Tertiary OS native / ffprobe fallback if title, artist, or duration
    // is still missing.
    if (rawTitle == null || rawArtists == null || durationSeconds <= 0) {
      final osFallback = await _extractNativeOrFfprobeMetadata(normalizedPath);
      if (osFallback != null) {
        rawTitle ??= osFallback.title;
        rawArtists ??= osFallback.artists;
        rawAlbum ??= osFallback.album;
        rawAlbumArtists ??= osFallback.albumArtists;
        if (year.isEmpty && osFallback.year.isNotEmpty) {
          year = osFallback.year;
        }
        if (genres.isEmpty && osFallback.genres.isNotEmpty) {
          genres = osFallback.genres;
        }
        if (durationSeconds <= 0 && osFallback.durationSeconds > 0) {
          durationSeconds = osFallback.durationSeconds;
        }
        trackNumber ??= osFallback.trackNumber;
        if (chosenPicture == null &&
            fallbackPictureBytes == null &&
            osFallback.pictureBytes != null) {
          fallbackPictureBytes = osFallback.pictureBytes;
          fallbackPictureMime = osFallback.pictureMime;
        }
      }
    }

    final isUserEdited = previousTrack?.isMetadataUserEdited ?? false;
    final title = rawTitle ?? filenameStem;
    final artists = rawArtists != null
        ? splitArtists(rawArtists, artistSeparators, userEdited: isUserEdited)
        : const ['Unknown Artist'];
    final album = rawAlbum ?? 'Unknown Album';
    final albumArtists = rawAlbumArtists != null
        ? splitArtists(
            rawAlbumArtists,
            artistSeparators,
            userEdited: isUserEdited,
          )
        : artists;
    final hasSemicolonGenre =
        isUserEdited || genres.any((g) => g.contains(';'));
    final genreStr = genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .join(hasSemicolonGenre ? '; ' : ', ');

    final picBytes = chosenPicture?.bytes ?? fallbackPictureBytes;
    final hasArt = picBytes != null && picBytes.isNotEmpty;
    String? artworkPath;
    if (hasArt && artworkCacheDir != null) {
      artworkPath = await _persistArtworkBytes(
        picBytes,
        chosenPicture?.mimetype ?? fallbackPictureMime ?? 'image/jpeg',
        artworkCacheDir,
      );
    }

    // Check sidecar lyrics presence (ttml > json > lrc > txt > embedded).
    String? lyricsSource;
    final baseNoExt = p.withoutExtension(normalizedPath);
    if (await File('$baseNoExt.ttml').exists()) {
      lyricsSource = 'ttml';
    } else if (await File('$baseNoExt.json').exists()) {
      lyricsSource = 'json';
    } else if (await File('$baseNoExt.lrc').exists()) {
      lyricsSource = 'lrc';
    } else if (await File('$baseNoExt.txt').exists()) {
      lyricsSource = 'txt';
    } else if (embeddedLyrics != null) {
      lyricsSource = 'embedded';
    }

    return Track(
      path: normalizedPath,
      title: title,
      artists: artists,
      album: album,
      albumArtists: albumArtists,
      year: year,
      genre: genreStr,
      duration: durationSeconds,
      discNumber: discNumber < 0 ? 0 : discNumber,
      trackNumber: (trackNumber != null && trackNumber > 0)
          ? trackNumber
          : null,
      hasEmbeddedArt: hasArt,
      artworkPath: artworkPath,
      sourceFolder: sourceFolder,
      fileMissing: false,
      lyricsSource: lyricsSource,
      lastPlayed: previousTrack?.lastPlayed,
      playCount: previousTrack?.playCount ?? 0,
      fileMtimeMs: mtimeMs,
      fileSize: fileSize,
      isMetadataUserEdited: isUserEdited,
    );
  }

  static String _normKey(String path) {
    final norm = p.normalize(path);
    return Platform.isWindows ? norm.toLowerCase() : norm;
  }

  /// Scans [folders], deduplicating unchanged files via mtime + size,
  /// persisting new/modified tracks into [database], and flagging vanished
  /// files in scanned folders.
  static Future<ScanSummary> scanFolders({
    required AppDatabase database,
    required List<String> folders,
    required List<String> activeSeparators,
    required String artworkCacheDir,
    bool forceFullRescan = false,
    ScanProgressCallback? onProgress,
  }) async {
    final existingTracks = await database.getAllTracks();
    final existingByPath = <String, Track>{
      for (final t in existingTracks) _normKey(t.path): t,
    };

    final allFiles = <String>[];
    final folderOfFile = <String, String>{};
    final validScannedFolders = <String>{};

    for (final rawFolder in folders) {
      final folder = p.normalize(rawFolder);
      if (!await Directory(folder).exists()) continue;
      validScannedFolders.add(folder);
      final files = await findAudioFiles(folder);
      for (final f in files) {
        if (!folderOfFile.containsKey(f)) {
          allFiles.add(f);
          folderOfFile[f] = folder;
        }
      }
    }

    final total = allFiles.length;
    var added = 0;
    var updated = 0;
    var skipped = 0;
    final batchToUpsert = <Track>[];
    final reopenedPresentPaths = <String>{};

    for (var i = 0; i < total; i++) {
      final filePath = allFiles[i];
      onProgress?.call(i + 1, total, p.basename(filePath));

      // Yield briefly every 15 files so UI frames stay smooth during large scans.
      if (i % 15 == 0) {
        await Future<void>.delayed(Duration.zero);
      }

      final existing = existingByPath[_normKey(filePath)];
      if (!forceFullRescan && existing != null) {
        try {
          final stat = await File(filePath).stat();
          final sameMtime =
              existing.fileMtimeMs == stat.modified.millisecondsSinceEpoch;
          final sameSize = existing.fileSize == stat.size;
          final artStillValid =
              !existing.hasEmbeddedArt ||
              (existing.artworkPath != null &&
                  await File(existing.artworkPath!).exists());
          final hadUnreadableTag =
              existing.title.endsWith(' (unreadable metadata)');
          if (sameMtime && sameSize && artStillValid && !hadUnreadableTag) {
            skipped++;
            if (existing.fileMissing) {
              reopenedPresentPaths.add(existing.path);
            }
            continue;
          }
        } catch (_) {}
      }

      final track = await readTrackMetadata(
        filePath,
        sourceFolder: folderOfFile[filePath]!,
        artistSeparators: activeSeparators,
        artworkCacheDir: artworkCacheDir,
        previousTrack: existing,
      );
      batchToUpsert.add(track);
      if (existing == null) {
        added++;
      } else {
        updated++;
      }

      if (batchToUpsert.length >= 40) {
        await database.upsertTracks(batchToUpsert);
        batchToUpsert.clear();
      }
    }

    if (batchToUpsert.isNotEmpty) {
      await database.upsertTracks(batchToUpsert);
    }

    // Flag tracks whose source folder was scanned, yet whose file vanished.
    final validFolderKeys = validScannedFolders.map(_normKey).toSet();
    final discoveredKeys = allFiles.map(_normKey).toSet();
    final newlyMissing = <String>{};
    for (final track in existingTracks) {
      final normFolder = _normKey(track.sourceFolder);
      final normPath = _normKey(track.path);
      if (validFolderKeys.contains(normFolder) &&
          !discoveredKeys.contains(normPath)) {
        newlyMissing.add(track.path);
      }
    }

    await database.setTrackMissingFlags(
      missingPaths: newlyMissing,
      presentPaths: reopenedPresentPaths,
    );

    return ScanSummary(
      added: added,
      updated: updated,
      skipped: skipped,
      missingPaths: newlyMissing.toList(),
      totalFound: total,
    );
  }

  /// Extracts raw artwork bytes on demand for [track], falling back to sibling
  /// tracks in the same album if [track] itself has no embedded cover.
  static Future<Uint8List?> loadTrackArtworkBytes(
    Track track, {
    Iterable<Track>? libraryTracks,
  }) async {
    // 1. Fast path: read cached cover image file from disk.
    if (track.artworkPath != null && track.artworkPath!.isNotEmpty) {
      final cached = _artBytesCache[track.artworkPath!];
      if (cached != null) return cached;
      final artFile = File(track.artworkPath!);
      if (await artFile.exists()) {
        final bytes = await artFile.readAsBytes();
        _putArtCache(track.artworkPath!, bytes);
        return bytes;
      }
    }

    // 2. Direct extraction from audio file if flagged with embedded art.
    if (track.hasEmbeddedArt) {
      final direct = await extractRawArtworkFromAudioFile(track.path);
      if (direct != null) return direct;
    }

    // 3. Album-sibling fallback (`get_track_album_art` in `metadata_reader.py`).
    if (libraryTracks != null) {
      final targetAlbumKey = track.albumKey;
      for (final sibling in libraryTracks) {
        if (sibling.path == track.path || sibling.albumKey != targetAlbumKey) {
          continue;
        }
        if (sibling.artworkPath != null && sibling.artworkPath!.isNotEmpty) {
          final artFile = File(sibling.artworkPath!);
          if (await artFile.exists()) {
            final bytes = await artFile.readAsBytes();
            _putArtCache(sibling.artworkPath!, bytes);
            return bytes;
          }
        }
        if (sibling.hasEmbeddedArt) {
          final bytes = await extractRawArtworkFromAudioFile(sibling.path);
          if (bytes != null) return bytes;
        }
      }
    }

    return null;
  }

  /// Reads embedded picture bytes directly from an audio file.
  static Future<Uint8List?> extractRawArtworkFromAudioFile(
    String filePath,
  ) async {
    if (_artBytesCache.containsKey(filePath)) {
      return _artBytesCache[filePath];
    }
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final meta = readMetadata(file, getImage: true);
      final pic = _pickBestPicture(meta.pictures);
      final bytes = (pic != null && pic.bytes.isNotEmpty) ? pic.bytes : null;
      _putArtCache(filePath, bytes);
      return bytes;
    } catch (_) {
      _putArtCache(filePath, null);
      return null;
    }
  }

  /// Evicts cached artwork bytes and Flutter's in-memory [ImageCache] entries
  /// for [trackPath] and/or [artworkPath] after metadata/cover edits.
  static void evictArtworkCache({
    String? trackPath,
    String? artworkPath,
  }) {
    if (trackPath != null && trackPath.isNotEmpty) {
      _artBytesCache.remove(trackPath);
    }
    if (artworkPath != null && artworkPath.isNotEmpty) {
      _artBytesCache.remove(artworkPath);
      try {
        FileImage(File(artworkPath)).evict();
      } catch (_) {}
    }
  }

  static void _putArtCache(String key, Uint8List? bytes) {
    _artBytesCache.remove(key);
    _artBytesCache[key] = bytes;
    while (_artBytesCache.length > _maxMemoryArtEntries) {
      _artBytesCache.remove(_artBytesCache.keys.first);
    }
  }

  static Picture? _pickBestPicture(List<Picture> pictures) {
    if (pictures.isEmpty) return null;
    for (final pic in pictures) {
      if (pic.pictureType == PictureType.coverFront && pic.bytes.isNotEmpty) {
        return pic;
      }
    }
    for (final pic in pictures) {
      if (pic.bytes.isNotEmpty) return pic;
    }
    return null;
  }

  static Future<String?> _persistArtworkBytes(
    Uint8List bytes,
    String mimeType,
    String artworkCacheDir,
  ) async {
    try {
      final digest = _contentHashHex(bytes);
      final ext = mimeType.toLowerCase().contains('png') ? '.png' : '.jpg';
      final outPath = p.join(artworkCacheDir, '$digest$ext');
      final outFile = File(outPath);
      if (!await outFile.exists()) {
        await outFile.writeAsBytes(bytes, flush: true);
      }
      return outPath;
    } catch (_) {
      return null;
    }
  }

  /// Deterministic SHA-1 content fingerprint so identical album covers across
  /// tracks share a single cached file on disk with zero 32-bit collisions.
  static String _contentHashHex(Uint8List bytes) =>
      sha1.convert(bytes).toString();

}
