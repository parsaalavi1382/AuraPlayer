import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../detail/entity_hero_artwork.dart';

/// Square (`1:1`) rounded playlist cover artwork widget:
/// - `N == 0` eligible cover tracks: styled initial-letter placeholder square
///   matching `Genres` and `Artists` tabs.
/// - `N == 1`: single cover filling the square.
/// - `N == 2` or `3`: 2-half vertical split.
/// - `N >= 4`: 2x2 quadrant collage.
class PlaylistCoverArtwork extends StatelessWidget {
  final Playlist playlist;
  final List<Track> coverTracks;
  final double borderRadius;

  const PlaylistCoverArtwork({
    super.key,
    required this.playlist,
    required this.coverTracks,
    this.borderRadius = 10.0,
  });

  String _initialLetter() {
    final trimmed = playlist.name.trim();
    return trimmed.isEmpty ? 'P' : trimmed[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return AspectRatio(
      aspectRatio: 1.0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide.isFinite &&
                    constraints.biggest.shortestSide > 0
                ? constraints.biggest.shortestSide
                : 120.0;
            final customPath = playlist.coverPath;
            if (customPath != null &&
                customPath.trim().isNotEmpty &&
                File(customPath).existsSync()) {
              return Image.file(
                File(customPath),
                key: ValueKey<String>('pl_custom_cover_$customPath'),
                width: side,
                height: side,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              );
            }
            final n = coverTracks.length;
            if (n == 0) {
              return EntityGeneratedFallback(
                backgroundColor: palette.accent.withValues(alpha: 0.16),
                child: Text(
                  _initialLetter(),
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 100,
                    height: 1.0,
                  ),
                ),
              );
            }
            if (n == 1) {
              return ArtworkWidget(
                track: coverTracks[0],
                size: side,
                borderRadius: 0,
              );
            }
            if (n == 2 || n == 3) {
              final halfW = side / 2.0;
              return Row(
                children: [
                  SizedBox(
                    width: halfW,
                    height: side,
                    child: ArtworkWidget(
                      track: coverTracks[0],
                      size: side,
                      borderRadius: 0,
                    ),
                  ),
                  SizedBox(
                    width: halfW,
                    height: side,
                    child: ArtworkWidget(
                      track: coverTracks[1],
                      size: side,
                      borderRadius: 0,
                    ),
                  ),
                ],
              );
            }
            final half = side / 2.0;
            return Column(
              children: [
                Row(
                  children: [
                    ArtworkWidget(
                      track: coverTracks[0],
                      size: half,
                      borderRadius: 0,
                    ),
                    ArtworkWidget(
                      track: coverTracks[1],
                      size: half,
                      borderRadius: 0,
                    ),
                  ],
                ),
                Row(
                  children: [
                    ArtworkWidget(
                      track: coverTracks[2],
                      size: half,
                      borderRadius: 0,
                    ),
                    ArtworkWidget(
                      track: coverTracks[3],
                      size: half,
                      borderRadius: 0,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Resolves up to 4 distinct cover-bearing tracks from an already-ordered
/// [orderedTracks] list (preserving the current display order for live collage
/// updates when sorting, reordering, or removing tracks).
List<Track> resolvePlaylistCoverTracksFromList(List<Track> orderedTracks) {
  final seenAlbums = <String>{};
  final covers = <Track>[];
  for (final track in orderedTracks) {
    final hasArt =
        (track.artworkPath != null && track.artworkPath!.isNotEmpty) ||
            track.hasEmbeddedArt;
    if (!hasArt) continue;
    if (seenAlbums.add(track.albumKey)) {
      covers.add(track);
      if (covers.length >= 4) break;
    }
  }
  return covers;
}

/// Resolves up to 4 distinct cover-bearing tracks for [playlist] ordered by
/// the persisted track list order (`trackPaths`).
List<Track> resolvePlaylistCoverTracks(
  Playlist playlist,
  Track? Function(String path) trackByPath,
) {
  final orderedPaths = playlist.trackPaths.isNotEmpty
      ? playlist.trackPaths
      : playlist.addedTrackPaths;
  final orderedTracks = <Track>[
    for (final path in orderedPaths)
      if (trackByPath(path) != null) trackByPath(path)!,
  ];
  return resolvePlaylistCoverTracksFromList(orderedTracks);
}
