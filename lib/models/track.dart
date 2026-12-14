import 'dart:convert';

/// Supported local audio file extensions (lowercase, leading dot).
/// Includes standard and lossless/hi-res formats supported by `media_kit` / ExoPlayer.
const Set<String> kSupportedAudioExtensions = {
  '.mp3',
  '.flac',
  '.m4a',
  '.wav',
  '.ogg',
  '.opus',
  '.aac',
  '.aiff',
  '.aif',
  '.wv',
  '.ape',
  '.dsf',
  '.dff',
};

/// Subset of [kSupportedAudioExtensions] natively supported by iOS `AVPlayer`.
const Set<String> kIosSupportedAudioExtensions = {
  '.mp3',
  '.flac',
  '.m4a',
  '.wav',
  '.aac',
  '.aiff',
  '.aif',
};

/// Returns whether a lowercase file extension (including leading `.`) is
/// supported on the target platform.
bool isAudioExtensionSupportedOnPlatform(
  String extensionLower, {
  required bool isIos,
}) {
  return isIos
      ? kIosSupportedAudioExtensions.contains(extensionLower)
      : kSupportedAudioExtensions.contains(extensionLower);
}

/// Formats a duration in seconds as `m:ss` (or `--:--` when non-positive).
String formatTrackDuration(double seconds) {
  if (seconds <= 0 || seconds.isNaN || seconds.isInfinite) {
    return '--:--';
  }
  final totalSeconds = seconds.floor();
  final minutes = totalSeconds ~/ 60;
  final remSeconds = totalSeconds % 60;
  return '$minutes:${remSeconds.toString().padLeft(2, '0')}';
}

/// Normalized representation of a single local audio track and its metadata.
///
/// Pure Dart model (no Flutter widget dependencies).
class Track {
  /// Canonical file path used as the unique primary key.
  final String path;
  final String title;
  final List<String> artists;
  final String album;
  final List<String> albumArtists;
  final String year;
  final String genre;

  /// Duration in seconds.
  final double duration;

  /// Disc number (`0` = untagged, sorts first per AuraPlayer spec).
  final int discNumber;

  /// Track number within disc (`null` = untagged, displayed as `-`).
  final int? trackNumber;

  final bool hasEmbeddedArt;

  /// Optional path to cached extracted cover artwork on disk.
  final String? artworkPath;

  /// Root music folder from which this file was discovered.
  final String sourceFolder;

  /// True when the file was missing on disk during the latest scan.
  final bool fileMissing;

  /// `"lrc"` | `"embedded"` | `"manual"` | `null`
  final String? lyricsSource;

  final DateTime? lastPlayed;
  final int playCount;
  final int? fileMtimeMs;
  final int? fileSize;
  final bool isMetadataUserEdited;

  const Track({
    required this.path,
    this.title = 'Unknown Title',
    this.artists = const ['Unknown Artist'],
    this.album = 'Unknown Album',
    this.albumArtists = const ['Unknown Artist'],
    this.year = '',
    this.genre = '',
    this.duration = 0.0,
    this.discNumber = 0,
    this.trackNumber,
    this.hasEmbeddedArt = false,
    this.artworkPath,
    this.sourceFolder = '',
    this.fileMissing = false,
    this.lyricsSource,
    this.lastPlayed,
    this.playCount = 0,
    this.fileMtimeMs,
    this.fileSize,
    this.isMetadataUserEdited = false,
  });

  /// Group key for albums: `album::primaryAlbumArtist`.
  ///
  /// Prevents unrelated albums sharing a generic title (e.g. "Greatest Hits")
  /// from merging across different artists.
  String get albumKey {
    final primary = albumArtists.isNotEmpty
        ? albumArtists.first
        : (artists.isNotEmpty ? artists.first : 'Unknown Artist');
    return '$album::$primary';
  }

  String get primaryArtist =>
      artists.isNotEmpty ? artists.first : 'Unknown Artist';

  String get artistsDisplay =>
      artists.isNotEmpty ? artists.join(', ') : 'Unknown Artist';

  String get albumArtistsDisplay =>
      albumArtists.isNotEmpty ? albumArtists.join(', ') : artistsDisplay;

  String get formattedDuration => formatTrackDuration(duration);

  /// Basename of the audio file (e.g. `"01 - Song.flac"`).
  String get fileName {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  Track copyWith({
    String? path,
    String? title,
    List<String>? artists,
    String? album,
    List<String>? albumArtists,
    String? year,
    String? genre,
    double? duration,
    int? discNumber,
    int? Function()? trackNumber,
    bool? hasEmbeddedArt,
    String? Function()? artworkPath,
    String? sourceFolder,
    bool? fileMissing,
    String? Function()? lyricsSource,
    DateTime? Function()? lastPlayed,
    int? playCount,
    int? Function()? fileMtimeMs,
    int? Function()? fileSize,
    bool? isMetadataUserEdited,
  }) {
    return Track(
      path: path ?? this.path,
      title: title ?? this.title,
      artists: artists ?? this.artists,
      album: album ?? this.album,
      albumArtists: albumArtists ?? this.albumArtists,
      year: year ?? this.year,
      genre: genre ?? this.genre,
      duration: duration ?? this.duration,
      discNumber: discNumber ?? this.discNumber,
      trackNumber: trackNumber != null ? trackNumber() : this.trackNumber,
      hasEmbeddedArt: hasEmbeddedArt ?? this.hasEmbeddedArt,
      artworkPath: artworkPath != null ? artworkPath() : this.artworkPath,
      sourceFolder: sourceFolder ?? this.sourceFolder,
      fileMissing: fileMissing ?? this.fileMissing,
      lyricsSource: lyricsSource != null ? lyricsSource() : this.lyricsSource,
      lastPlayed: lastPlayed != null ? lastPlayed() : this.lastPlayed,
      playCount: playCount ?? this.playCount,
      fileMtimeMs: fileMtimeMs != null ? fileMtimeMs() : this.fileMtimeMs,
      fileSize: fileSize != null ? fileSize() : this.fileSize,
      isMetadataUserEdited: isMetadataUserEdited ?? this.isMetadataUserEdited,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      'path': path,
      'title': title,
      'artists_json': jsonEncode(artists),
      'album': album,
      'album_artists_json': jsonEncode(albumArtists),
      'year': year,
      'genre': genre,
      'duration': duration,
      'disc_number': discNumber,
      'track_number': trackNumber,
      'has_embedded_art': hasEmbeddedArt ? 1 : 0,
      'artwork_path': artworkPath,
      'source_folder': sourceFolder,
      'file_missing': fileMissing ? 1 : 0,
      'lyrics_source': lyricsSource,
      'last_played': lastPlayed?.toIso8601String(),
      'play_count': playCount,
      'file_mtime_ms': fileMtimeMs,
      'file_size': fileSize,
      'is_metadata_user_edited': isMetadataUserEdited ? 1 : 0,
    };
  }

  factory Track.fromDbMap(Map<String, Object?> map) {
    List<String> decodeList(Object? raw, List<String> fallback) {
      if (raw is String && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final items = decoded
                .map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toList();
            if (items.isNotEmpty) return items;
          }
        } catch (_) {}
      }
      return fallback;
    }

    DateTime? parsedLastPlayed;
    final rawLastPlayed = map['last_played'];
    if (rawLastPlayed is String && rawLastPlayed.isNotEmpty) {
      parsedLastPlayed = DateTime.tryParse(rawLastPlayed);
    }

    final artists = decodeList(map['artists_json'], const ['Unknown Artist']);
    final albumArtists = decodeList(map['album_artists_json'], artists);

    return Track(
      path: (map['path'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'Unknown Title',
      artists: artists,
      album: (map['album'] as String?) ?? 'Unknown Album',
      albumArtists: albumArtists,
      year: (map['year'] as String?) ?? '',
      genre: (map['genre'] as String?) ?? '',
      duration: (map['duration'] as num?)?.toDouble() ?? 0.0,
      discNumber: (map['disc_number'] as num?)?.toInt() ?? 0,
      trackNumber: (map['track_number'] as num?)?.toInt(),
      hasEmbeddedArt: ((map['has_embedded_art'] as num?)?.toInt() ?? 0) != 0,
      artworkPath: map['artwork_path'] as String?,
      sourceFolder: (map['source_folder'] as String?) ?? '',
      fileMissing: ((map['file_missing'] as num?)?.toInt() ?? 0) != 0,
      lyricsSource: map['lyrics_source'] as String?,
      lastPlayed: parsedLastPlayed,
      playCount: (map['play_count'] as num?)?.toInt() ?? 0,
      fileMtimeMs: (map['file_mtime_ms'] as num?)?.toInt(),
      fileSize: (map['file_size'] as num?)?.toInt(),
      isMetadataUserEdited:
          ((map['is_metadata_user_edited'] as num?)?.toInt() ?? 0) != 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          runtimeType == other.runtimeType &&
          path == other.path &&
          title == other.title &&
          artistsDisplay == other.artistsDisplay &&
          album == other.album &&
          albumArtistsDisplay == other.albumArtistsDisplay &&
          year == other.year &&
          genre == other.genre &&
          discNumber == other.discNumber &&
          trackNumber == other.trackNumber &&
          hasEmbeddedArt == other.hasEmbeddedArt &&
          artworkPath == other.artworkPath &&
          fileMissing == other.fileMissing &&
          playCount == other.playCount &&
          lastPlayed == other.lastPlayed &&
          isMetadataUserEdited == other.isMetadataUserEdited;

  @override
  int get hashCode => Object.hash(
        path,
        title,
        artistsDisplay,
        album,
        albumArtistsDisplay,
        year,
        genre,
        discNumber,
        trackNumber,
        hasEmbeddedArt,
        artworkPath,
        fileMissing,
        playCount,
        lastPlayed,
        isMetadataUserEdited,
      );
}
