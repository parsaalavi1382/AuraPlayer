import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../common/artist_links_text.dart';
import '../common/genre_links_text.dart';
import '../detail/desktop_track_leading_play_trigger.dart';
import '../detail/multi_select_lock.dart';
import '../tracks/desktop_track_context_menu.dart';

/// Disc section divider header (`Disc 1`, `Disc 2`, ...) rendered above each
/// disc group in both Desktop and Mobile `AlbumDetailView` track lists.
class DiscSectionDivider extends StatelessWidget {
  final int discNumber;
  final bool isDesktop;

  const DiscSectionDivider({
    super.key,
    required this.discNumber,
    required this.isDesktop,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 20 : 16,
        16,
        16,
        6,
      ),
      child: Row(
        children: [
          Icon(
            Icons.album_outlined,
            size: 16,
            color: palette.textSecondary,
          ),
          const SizedBox(width: 8),
          Text(
            'Disc $discNumber',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Divider(
              height: 1,
              color: palette.border.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// Individual Desktop track row inside `AlbumTrackTable` with centered `#`
/// column (playing equalizer / hover play / track number), Title + Artist
/// column, Genre column, Duration column, trailing Favorite heart, and
/// right-click context menu.
class DesktopAlbumTrackRow extends ConsumerStatefulWidget {
  final Track track;
  final double numberWidth;
  final double titleWidth;
  final double genreWidth;
  final double durationWidth;
  final double dividerWidth;
  final double trailingWidth;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFocused;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isFavorited;
  final VoidCallback onSelect;
  final VoidCallback onPlay;
  final VoidCallback onToggleFavorite;

  const DesktopAlbumTrackRow({
    super.key,
    required this.track,
    required this.numberWidth,
    required this.titleWidth,
    required this.genreWidth,
    required this.durationWidth,
    required this.dividerWidth,
    required this.trailingWidth,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFocused,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isFavorited,
    required this.onSelect,
    required this.onPlay,
    required this.onToggleFavorite,
  });

  @override
  ConsumerState<DesktopAlbumTrackRow> createState() =>
      _DesktopAlbumTrackRowState();
}

class _DesktopAlbumTrackRowState extends ConsumerState<DesktopAlbumTrackRow> {
  bool _hovered = false;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) {
    widget.onSelect();
    return showDesktopTrackContextMenu(
      context: context,
      ref: ref,
      track: widget.track,
      globalPosition: globalPosition,
      onPlay: widget.onPlay,
      showGoToAlbum: false,
    );
  }

  Widget _buildNumberColumn(AuraPalette palette) {
    Widget indicator;
    if (widget.isPlaying) {
      indicator = PlayingEqualizerBars(color: palette.accent, size: 15);
    } else if (_hovered && !widget.isMultiSelectMode) {
      indicator = Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(
          Icons.play_arrow_rounded,
          size: 19,
          color: palette.accent,
        ),
      );
    } else {
      indicator = Text(
        widget.track.trackNumber != null ? '${widget.track.trackNumber}' : '-',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: widget.isCurrent ? palette.accent : palette.textSecondary,
          fontSize: 13,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    return DesktopTrackLeadingPlayTrigger(
      key: Key('desktop_album_number_play_${widget.track.path}'),
      enabled: !widget.isMultiSelectMode,
      onPlay: widget.onPlay,
      child: SizedBox(
        width: widget.numberWidth,
        height: 44,
        child: Align(alignment: Alignment.center, child: indicator),
      ),
    );
  }

  Widget _buildTitleColumn(AuraPalette palette, Color titleColor) {
    return SizedBox(
      width: widget.titleWidth,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: titleColor,
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 1),
          ArtistLinksText(
            artists: widget.track.artists,
            interactive: !widget.isMultiSelectMode,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenreColumn(AuraPalette palette) {
    return SizedBox(
      width: widget.genreWidth,
      child: Align(
        alignment: Alignment.centerLeft,
        child: GenreLinksText(
          genre: widget.track.genre,
          interactive: !widget.isMultiSelectMode,
          enableHover: !widget.isMultiSelectMode,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _buildDurationColumn(AuraPalette palette) {
    return SizedBox(
      width: widget.durationWidth,
      child: Text(
        formatTrackDuration(widget.track.duration),
        maxLines: 1,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 12.5,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildFavoriteColumn(AuraPalette palette) {
    return SizedBox(
      width: widget.trailingWidth,
      child: MultiSelectInteractionLock(
        locked: widget.isMultiSelectMode,
        lockedOpacity: 0.35,
        child: Center(
          child: IconButton(
            tooltip: widget.isFavorited
                ? 'Remove from Favorites'
                : 'Add to Favorites',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            icon: Icon(
              widget.isFavorited
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 18,
              color: widget.isFavorited
                  ? palette.danger
                  : (_hovered
                      ? palette.textSecondary
                      : palette.textSecondary.withValues(alpha: 0.45)),
            ),
            onPressed: widget.onToggleFavorite,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final titleColor = widget.track.fileMissing
        ? palette.danger
        : (widget.isCurrent ? palette.accent : palette.textPrimary);

    final bgColor = widget.isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (widget.isCurrent
            ? palette.surfaceSelected
            : (widget.isFocused
                ? palette.surfaceHover
                : (_hovered
                    ? palette.surfaceHover.withValues(alpha: 0.7)
                    : Colors.transparent)));

    return MouseRegion(
      cursor: widget.isMultiSelectMode
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onDoubleTap: widget.isMultiSelectMode ? null : widget.onPlay,
        onSecondaryTapDown: widget.isMultiSelectMode
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: Container(
          height: 52,
          color: bgColor,
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
          child: Row(
            children: [
              _buildNumberColumn(palette),
              SizedBox(width: widget.dividerWidth),
              _buildTitleColumn(palette, titleColor),
              SizedBox(width: widget.dividerWidth),
              _buildGenreColumn(palette),
              SizedBox(width: widget.dividerWidth),
              _buildDurationColumn(palette),
              _buildFavoriteColumn(palette),
            ],
          ),
        ),
      ),
    );
  }
}
