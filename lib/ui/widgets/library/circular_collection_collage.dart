import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../detail/entity_hero_artwork.dart';

/// Shared circular multi-album collage avatar used by both Artists and Genres:
/// - Optional [customCoverPath] (if non-empty and exists on disk) takes priority.
/// - `N == 0`: capitalized first letter of [fallbackName] centered in a circle.
/// - `N == 1`: single album cover filling the entire circle.
/// - `N == 2` or `3`: vertical 2-half split.
/// - `N >= 4`: 2x2 quadrant grid.
class CircularCollectionCollage extends StatelessWidget {
  final String fallbackName;
  final List<Track> covers;
  final double size;
  final String? customCoverPath;
  final Key? customCoverKey;

  const CircularCollectionCollage({
    super.key,
    required this.fallbackName,
    required this.covers,
    required this.size,
    this.customCoverPath,
    this.customCoverKey,
  });

  Widget _buildCroppedTile(Track track, double tileWidth, double tileHeight) {
    final artSize = tileWidth > tileHeight ? tileWidth : tileHeight;
    return SizedBox(
      width: tileWidth,
      height: tileHeight,
      child: ClipRect(
        child: OverflowBox(
          minWidth: artSize,
          maxWidth: artSize,
          minHeight: artSize,
          maxHeight: artSize,
          child: ArtworkWidget(
            track: track,
            size: artSize,
            borderRadius: 0,
          ),
        ),
      ),
    );
  }

  Widget _buildAutomaticFallback({
    required AuraPalette palette,
    required double side,
  }) {
    final count = covers.length;
    if (count == 0) {
      final trimmed = fallbackName.trim();
      final initial = trimmed.isNotEmpty
          ? trimmed.characters.first.toUpperCase()
          : '?';
      return EntityGeneratedFallback(
        backgroundColor: palette.surfaceSelected,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.accent.withValues(alpha: 0.24),
            palette.surfaceSelected,
          ],
        ),
        child: Text(
          initial,
          style: TextStyle(
            color: palette.accent,
            fontWeight: FontWeight.w700,
            fontSize: 64,
            height: 1.0,
          ),
        ),
      );
    }
    if (count == 1) {
      return ArtworkWidget(
        track: covers[0],
        size: side,
        borderRadius: 0,
      );
    }
    if (count == 2 || count == 3) {
      final halfW = side / 2.0;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCroppedTile(covers[0], halfW, side),
          _buildCroppedTile(covers[1], halfW, side),
        ],
      );
    }
    final half = side / 2.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildCroppedTile(covers[0], half, half),
            _buildCroppedTile(covers[1], half, half),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildCroppedTile(covers[2], half, half),
            _buildCroppedTile(covers[3], half, half),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide.isFinite &&
                    constraints.biggest.shortestSide > 0
                ? constraints.biggest.shortestSide
                : size;
            final customPath = customCoverPath;
            if (customPath != null &&
                customPath.isNotEmpty &&
                File(customPath).existsSync()) {
              return Image.file(
                File(customPath),
                key: customCoverKey,
                width: side,
                height: side,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _buildAutomaticFallback(
                  palette: palette,
                  side: side,
                ),
              );
            }
            return _buildAutomaticFallback(palette: palette, side: side);
          },
        ),
      ),
    );
  }
}
