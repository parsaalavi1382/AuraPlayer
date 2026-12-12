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

/// Desktop track row for `PlaylistTrackSection`:
/// - Optional leading 6-dot drag handle (`ReorderableDragStartListener`) for
///   Category 2 (`Favorites`) and Category 3 (`Custom Playlists`).
/// - Title + leading single-click play artwork + `ArtistLinksText`, `Album`,
///   `Genre`, `Duration`, trailing Favorite heart + vertical `⋮` context menu.
/// - Right-clicking anywhere on the row opens the same `showDesktopTrackContextMenu`.
class DesktopPlaylistTrackRow extends ConsumerStatefulWidget {
  final Track track;
  final int rowIndex;
  final bool showDragHandle;
  final double dragHandleWidth;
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
  final bool hideFavoriteToggleInMenu;
  final String? removeFromPlaylistLabel;
  final VoidCallback? onRemoveFromPlaylist;
  final VoidCallback onSelect;
  final VoidCallback onPlay;
  final VoidCallback onAlbumTap;
  final VoidCallback onToggleFavorite;

  const DesktopPlaylistTrackRow({
    super.key,
    required this.track,
    required this.rowIndex,
    required this.showDragHandle,
    required this.dragHandleWidth,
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
    this.hideFavoriteToggleInMenu = false,
    this.removeFromPlaylistLabel,
    this.onRemoveFromPlaylist,
    required this.onSelect,
    required this.onPlay,
    required this.onAlbumTap,
    required this.onToggleFavorite,
  });

  @override
  ConsumerState<DesktopPlaylistTrackRow> createState() =>
      _DesktopPlaylistTrackRowState();
}

class _DesktopPlaylistTrackRowState
    extends ConsumerState<DesktopPlaylistTrackRow> {
  bool _hovered = false;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) {
    return showDesktopTrackContextMenu(
      context: context,
      ref: ref,
      track: widget.track,
      globalPosition: globalPosition,
      onPlay: widget.onPlay,
      showGoToAlbum: false,
      hideFavoriteToggle: widget.hideFavoriteToggleInMenu,
      removeFromPlaylistLabel: widget.removeFromPlaylistLabel,
      onRemoveFromPlaylist: widget.onRemoveFromPlaylist,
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

    return Material(
      color: bgColor,
      child: MouseRegion(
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
              : (details) {
                  widget.onSelect();
                  _showContextMenu(context, details.globalPosition);
                },
          child: Container(
            height: 56,
            padding: const EdgeInsets.fromLTRB(20, 0, 30, 0),
            child: Row(
              children: [
                if (widget.showDragHandle)
                  SizedBox(
                    width: widget.dragHandleWidth,
                    child: MultiSelectInteractionLock(
                      locked: widget.isMultiSelectMode,
                      lockedOpacity: 0.3,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: ReorderableDragStartListener(
                          key: Key('playlist_drag_handle_${widget.track.path}'),
                          index: widget.rowIndex,
                          enabled: !widget.isMultiSelectMode,
                          child: Center(
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              size: 18,
                              color: _hovered
                                  ? palette.textSecondary
                                  : palette.textSecondary
                                      .withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  width: widget.titleWidth,
                  child: Row(
                    children: [
                      DesktopTrackLeadingPlayTrigger(
                        key: Key(
                          'desktop_playlist_cover_play_${widget.track.path}',
                        ),
                        enabled: !widget.isMultiSelectMode,
                        onPlay: widget.onPlay,
                        child: ArtworkWidget(
                          track: widget.track,
                          size: kDesktopTrackThumbnailSize,
                          borderRadius: kDesktopTrackThumbnailRadius,
                          isPlayingOverlay: widget.isPlaying,
                          isHoverPlayOverlay: _hovered &&
                              !widget.isPlaying &&
                              !widget.isMultiSelectMode,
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
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: widget.isFavorited
                              ? 'Remove from Favorites'
                              : 'Add to Favorites',
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 32,
                            height: 32,
                          ),
                          icon: Icon(
                            widget.isFavorited
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 18,
                            color: widget.isFavorited
                                ? palette.danger
                                : (_hovered
                                    ? palette.textSecondary
                                    : palette.textSecondary
                                        .withValues(alpha: 0.45)),
                          ),
                          onPressed: widget.onToggleFavorite,
                        ),
                        const SizedBox(width: 2),
                        Builder(
                          builder: (btnCtx) => IconButton(
                            key: Key('playlist_row_more_${widget.track.path}'),
                            tooltip: 'More options',
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 30,
                              height: 32,
                            ),
                            icon: Icon(
                              Icons.more_vert_rounded,
                              size: 18,
                              color: _hovered
                                  ? palette.textSecondary
                                  : palette.textSecondary
                                      .withValues(alpha: 0.5),
                            ),
                            onPressed: () {
                              final box =
                                  btnCtx.findRenderObject() as RenderBox?;
                              if (box == null) return;
                              final pos = box.localToGlobal(
                                Offset(0, box.size.height),
                              );
                              _showContextMenu(btnCtx, pos);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mobile track row for `PlaylistTrackSection`:
/// - Normal mode: artwork, title, `Artist • Duration`, Heart toggle, `⋮` sheet.
/// - Manual Reorder Mode ([isReorderMode]): reveals 6-dot drag handle on the
///   left (shifting artwork right), hides Heart & `⋮`, and disables tap &
///   long-press so long-pressing never triggers multi-select.
class MobilePlaylistTrackRow extends ConsumerWidget {
  final Track track;
  final int rowIndex;
  final bool isReorderMode;
  final bool isCurrent;
  final bool isPlaying;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isFavorited;
  final bool hideFavoriteToggleInMenu;
  final String? removeFromPlaylistLabel;
  final VoidCallback? onRemoveFromPlaylist;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;
  final VoidCallback onAlbumTap;

  const MobilePlaylistTrackRow({
    super.key,
    required this.track,
    required this.rowIndex,
    required this.isReorderMode,
    required this.isCurrent,
    required this.isPlaying,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isFavorited,
    this.hideFavoriteToggleInMenu = false,
    this.removeFromPlaylistLabel,
    this.onRemoveFromPlaylist,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
    required this.onAlbumTap,
  });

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
        onTap: isReorderMode ? null : onTap,
        onLongPress: isReorderMode ? null : onLongPress,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
            child: Row(
              children: [
                if (isReorderMode)
                  ReorderableDragStartListener(
                    key: Key('playlist_mobile_drag_handle_${track.path}'),
                    index: rowIndex,
                    child: SizedBox(
                      width: 34,
                      height: 48,
                      child: Center(
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 20,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 4),
                ArtworkWidget(
                  track: track,
                  size: 44,
                  borderRadius: 6,
                  isPlayingOverlay: isPlaying,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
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
                        '${track.artistsDisplay} • ${formatTrackDuration(track.duration)}',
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
                if (!isReorderMode)
                  MultiSelectInteractionLock(
                    locked: isMultiSelectMode,
                    lockedOpacity: 0.35,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: Key('playlist_mobile_heart_${track.path}'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 36,
                            height: 36,
                          ),
                          icon: Icon(
                            isFavorited
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 19,
                            color: isFavorited
                                ? palette.danger
                                : palette.textSecondary,
                          ),
                          onPressed: onToggleFavorite,
                        ),
                        IconButton(
                          key: Key('playlist_mobile_more_${track.path}'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 36,
                            height: 36,
                          ),
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 19,
                            color: palette.textSecondary,
                          ),
                          onPressed: () => showMobileTrackActionSheet(
                            context: context,
                            ref: ref,
                            track: track,
                            showGoToAlbum: true,
                            hideFavoriteToggle: hideFavoriteToggleInMenu,
                            removeFromPlaylistLabel: removeFromPlaylistLabel,
                            onRemoveFromPlaylist: onRemoveFromPlaylist,
                            onOpenAlbum: onAlbumTap,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
