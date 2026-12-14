import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/album_cover_collector.dart';
import '../../../models/library_groups.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';

/// Cover preview, Change/Remove controls, strictly formatted album `FILE INFO`,
/// and persistent `Existing Covers in Album` selector shared between Desktop
/// and Mobile layouts of `showAlbumMetadataEditorModal`.
class AlbumMetadataCoverPanel extends StatelessWidget {
  final AlbumGroup album;
  final String? pickedCoverPath;
  final UniqueAlbumCover? selectedExistingCover;
  final bool coverRemoved;
  final String? resolutionLabel;
  final List<UniqueAlbumCover> existingCovers;
  final bool showExistingStrip;
  final bool isMobile;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;
  final ValueChanged<UniqueAlbumCover> onSelectExistingCover;

  const AlbumMetadataCoverPanel({
    super.key,
    required this.album,
    required this.pickedCoverPath,
    required this.selectedExistingCover,
    required this.coverRemoved,
    required this.resolutionLabel,
    required this.existingCovers,
    required this.showExistingStrip,
    required this.isMobile,
    required this.onPickCover,
    required this.onRemoveCover,
    required this.onSelectExistingCover,
  });

  static String formatTotalDuration(double totalSeconds) {
    final secs = totalSeconds.round().clamp(0, 86400 * 10);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  bool get _hasActiveCover {
    if (coverRemoved) return false;
    if (pickedCoverPath != null && File(pickedCoverPath!).existsSync()) {
      return true;
    }
    if (selectedExistingCover != null) return true;
    return album.hasArt;
  }

  Widget _buildCoverBox(AuraPalette palette, double size) {
    final hasPicked = !coverRemoved &&
        pickedCoverPath != null &&
        File(pickedCoverPath!).existsSync();

    Widget art;
    if (coverRemoved) {
      art = DefaultDiscPlaceholder(
        key: const Key('album_metadata_cover_placeholder'),
        size: size,
        palette: palette,
        borderRadius: 12,
      );
    } else if (hasPicked) {
      art = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(pickedCoverPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    } else if (selectedExistingCover != null) {
      art = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(
          selectedExistingCover!.bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    } else if (album.hasArt) {
      art = ArtworkWidget(
        track: album.representativeArtworkTrack,
        size: size,
        borderRadius: 12,
      );
    } else {
      art = DefaultDiscPlaceholder(
        key: const Key('album_metadata_cover_placeholder'),
        size: size,
        palette: palette,
        borderRadius: 12,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const Key('album_metadata_cover_preview'),
        onTap: onPickCover,
        child: art,
      ),
    );
  }

  Widget _buildActionButtons(AuraPalette palette) {
    final hasAnyCover = _hasActiveCover;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 8);

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('album_metadata_change_cover_button'),
            style: OutlinedButton.styleFrom(
              padding: buttonPadding,
              minimumSize: const Size(0, 36),
              shape: buttonShape,
              side: BorderSide(color: palette.border),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onPickCover,
            icon: const Icon(Icons.image_outlined, size: 15),
            label: const Text(
              'Change Cover',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          key: const Key('album_metadata_remove_cover_button'),
          style: OutlinedButton.styleFrom(
            foregroundColor: hasAnyCover
                ? palette.danger
                : palette.textSecondary.withValues(alpha: 0.45),
            disabledForegroundColor:
                palette.textSecondary.withValues(alpha: 0.45),
            padding: buttonPadding,
            minimumSize: const Size(0, 36),
            shape: buttonShape,
            side: BorderSide(
              color: hasAnyCover
                  ? palette.danger.withValues(alpha: 0.45)
                  : palette.border.withValues(alpha: 0.5),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: hasAnyCover ? onRemoveCover : null,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 15,
            color: hasAnyCover
                ? palette.danger
                : palette.textSecondary.withValues(alpha: 0.45),
          ),
          label: const Text(
            'Remove',
            maxLines: 1,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildFileInfo(AuraPalette palette) {
    final trackCount = album.tracks.length;
    final countLabel = '$trackCount ${trackCount == 1 ? 'track' : 'tracks'}';
    final durationLabel = formatTotalDuration(album.totalDuration);

    final metricStyle = TextStyle(
      color: palette.textSecondary,
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
    );
    final dotStyle = TextStyle(
      color: palette.textSecondary.withValues(alpha: 0.55),
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          key: const Key('album_metadata_file_metrics_wrap'),
          spacing: 0,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(countLabel, style: metricStyle),
                Text(' • ', style: dotStyle),
              ],
            ),
            Text(durationLabel, style: metricStyle),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          'Cover Size: ${resolutionLabel ?? 'None'}',
          key: const Key('album_metadata_cover_size_label'),
          style: resolutionLabel != null ? metricStyle : dotStyle,
        ),
      ],
    );
  }

  /// Persistent strip of unique embedded covers found in the album.
  /// Stays visible even after tapping `Remove` so the user can re-select an
  /// original cover before confirming `Save`.
  Widget buildExistingCoversSection(AuraPalette palette) {
    if (!showExistingStrip || existingCovers.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      key: const Key('album_metadata_existing_covers_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'EXISTING COVERS IN ALBUM',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Select one to unify across all tracks',
          style: TextStyle(
            color: palette.textSecondary.withValues(alpha: 0.75),
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 86,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: existingCovers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final cover = existingCovers[index];
              final isSelected = !coverRemoved &&
                  pickedCoverPath == null &&
                  selectedExistingCover?.hash == cover.hash;

              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: Key('album_existing_cover_$index'),
                  onTap: () => onSelectExistingCover(cover),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? palette.accent
                                    : palette.border,
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6.5),
                              child: Image.memory(
                                cover.bytes,
                                width: 62,
                                height: 62,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Positioned(
                              right: -4,
                              top: -4,
                              child: Container(
                                key: Key('album_existing_cover_check_$index'),
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: palette.accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: palette.surface,
                                    width: 1.5,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        cover.resolutionLabel,
                        style: TextStyle(
                          color: isSelected
                              ? palette.accent
                              : palette.textSecondary,
                          fontSize: 10,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.bg.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCoverBox(palette, 110),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'FILE INFO',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _buildFileInfo(palette),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildActionButtons(palette),
          ],
        ),
      );
    }

    // Desktop left column (220px)
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: _buildCoverBox(palette, 220)),
          const SizedBox(height: 10),
          _buildActionButtons(palette),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.border),
          const SizedBox(height: 10),
          Text(
            'FILE INFO',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 6),
          _buildFileInfo(palette),
          if (showExistingStrip && existingCovers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: 10),
            buildExistingCoversSection(palette),
          ],
        ],
      ),
    );
  }
}
