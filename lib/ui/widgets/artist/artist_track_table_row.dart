import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../common/artist_links_text.dart';
import '../common/genre_links_text.dart';
import '../common/hoverable_link_text.dart';
import '../detail/desktop_track_leading_play_trigger.dart';
import '../detail/multi_select_lock.dart';
import '../tracks/desktop_track_context_menu.dart';
import '../tracks/mobile_track_action_sheet.dart';

/// Desktop track row for `ArtistTrackTable`:
/// small album cover, Title + artist subtitle, clickable Album link, Genre,
/// Duration, trailing Favorite heart, right-click context menu, and
/// highlight-only multi-select styling.
class DesktopArtistTrackRow extends ConsumerStatefulWidget {
  final Track track;
  final double titleWidth;
  final double albumWidth;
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
  final VoidCallback onAlbumTap;
  final VoidCallback onToggleFavorite;

  const DesktopArtistTrackRow({
    super.key,
    required this.track,
    required this.titleWidth,
    required this.albumWidth,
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
    required this.onAlbumTap,
    required this.onToggleFavorite,
  });

  @override
  ConsumerState<DesktopArtistTrackRow> createState() =>
      _DesktopArtistTrackRowState();
}

class _DesktopArtistTrackRowState extends ConsumerState<DesktopArtistTrackRow> {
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
          height: 56,
          color: bgColor,
          padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
          child: Row(
            children: [
              SizedBox(
                width: widget.titleWidth,
                child: Row(
                  children: [
                    DesktopTrackLeadingPlayTrigger(
                      key: Key('desktop_entity_cover_play_${widget.track.path}'),
                      enabled: !widget.isMultiSelectMode,
                      onPlay: widget.onPlay,
                      child: ArtworkWidget(
                        track: widget.track,
                        size: kDesktopTrackThumbnailSize,
                        borderRadius: kDesktopTrackThumbnailRadius,
                        isPlayingOverlay: widget.isPlaying,
                        isHoverPlayOverlay:
                            _hovered && !widget.isPlaying && !widget.isMultiSelectMode,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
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
                    ),
                  ],
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.albumWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: HoverableLinkText(
                    text: widget.track.album,
                    enableHover: !widget.isMultiSelectMode,
                    onTap: widget.isMultiSelectMode ? null : widget.onAlbumTap,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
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
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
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
              ),
              SizedBox(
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
                      constraints:
                          const BoxConstraints.tightFor(width: 32, height: 32),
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mobile track row for `ArtistTrackTable`:
/// small cover, Title, artist name(s) subtitle, Heart toggle, and `...`
/// context menu (`showModalBottomSheet` leaving `BottomNavBar` unaffected).
class MobileArtistTrackRow extends ConsumerWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isFavorited;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;
  final VoidCallback onAlbumTap;

  const MobileArtistTrackRow({
    super.key,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isFavorited,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
    required this.onAlbumTap,
  });

  void _openMoreSheet(BuildContext context, WidgetRef ref) {
    showMobileTrackActionSheet(
      context: context,
      ref: ref,
      track: track,
      showGoToAlbum: true,
      onOpenAlbum: onAlbumTap,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final titleColor = track.fileMissing
        ? palette.danger
        : (isCurrent ? palette.accent : palette.textPrimary);
    final bgColor = isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (isCurrent ? palette.surfaceSelected : Colors.transparent);

    return Material(
      color: bgColor,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              ArtworkWidget(
                track: track,
                size: 44,
                borderRadius: 6,
                isPlayingOverlay: isPlaying,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artistsDisplay,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              MultiSelectInteractionLock(
                locked: isMultiSelectMode,
                lockedOpacity: 0.35,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      icon: Icon(
                        isFavorited
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 19,
                        color: isFavorited ? palette.danger : palette.textSecondary,
                      ),
                      onPressed: onToggleFavorite,
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 19,
                        color: palette.textSecondary,
                      ),
                      onPressed: () => _openMoreSheet(context, ref),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
