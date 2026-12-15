part of '../../views/tracks_view.dart';

/// Desktop track row matching `python/ui/views/tracks_view.py`:
/// - Hovering the row blurs/dims the cover thumbnail and overlays a Play icon.
/// - Playback triggers ONLY on cover single-click OR row double-click.
class _DesktopTrackRowTile extends ConsumerStatefulWidget {
  final Track track;
  final double titleWidth;
  final double albumWidth;
  final double genreWidth;
  final double durationWidth;
  final double dividerWidth;
  final double actionsWidth;
  final bool isCurrent;
  final bool isSelected;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isPlaying;
  final bool isFavorited;
  final VoidCallback onSelect;
  final VoidCallback onPlay;

  const _DesktopTrackRowTile({
    required this.track,
    required this.titleWidth,
    required this.albumWidth,
    required this.genreWidth,
    required this.durationWidth,
    required this.dividerWidth,
    required this.actionsWidth,
    required this.isCurrent,
    required this.isSelected,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isPlaying,
    required this.isFavorited,
    required this.onSelect,
    required this.onPlay,
  });

  @override
  ConsumerState<_DesktopTrackRowTile> createState() =>
      _DesktopTrackRowTileState();
}

class _DesktopTrackRowTileState extends ConsumerState<_DesktopTrackRowTile> {
  bool _rowHovered = false;

  Future<void> _showDesktopContextMenu(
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
    final isUnplayable = ref.watch(
      playbackStateProvider.select(
        (s) => s.isTrackUnplayable(widget.track.path),
      ),
    );
    final isBroken = widget.track.fileMissing || isUnplayable;
    final errorColor = Theme.of(context).colorScheme.error;
    final titleColor = isBroken
        ? errorColor
        : (widget.isCurrent ? palette.accent : palette.textPrimary);
    final subtitleColor =
        isBroken ? errorColor.withValues(alpha: 0.85) : palette.textSecondary;

    final bgColor = widget.isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (widget.isSelected
            ? palette.surfaceHover
            : (_rowHovered
                ? palette.surfaceHover.withValues(alpha: 0.7)
                : Colors.transparent));

    return MouseRegion(
      cursor: widget.isMultiSelectMode
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _rowHovered = true),
      onExit: (_) => setState(() => _rowHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onDoubleTap: widget.isMultiSelectMode ? null : widget.onPlay,
        onSecondaryTapDown: widget.isMultiSelectMode
            ? null
            : (details) =>
                _showDesktopContextMenu(context, details.globalPosition),
        child: Container(
          color: bgColor,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              // Merged Cover + Title + Artist column
              SizedBox(
                width: widget.titleWidth,
                child: Row(
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: Key('desktop_cover_play_${widget.track.path}'),
                        onTap: widget.onPlay,
                        child: ArtworkWidget(
                          track: widget.track,
                          size: kDesktopTrackThumbnailSize,
                          borderRadius: kDesktopTrackThumbnailRadius,
                          isPlayingOverlay: widget.isCurrent,
                          isPlaying: widget.isPlaying,
                          isHoverPlayOverlay:
                              !widget.isMultiSelectMode && _rowHovered,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (isBroken) ...[
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 14,
                                  color: errorColor,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Expanded(
                                child: Text(
                                  widget.track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: titleColor,
                                    fontWeight: widget.isCurrent
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          ArtistLinksText(
                            artists: widget.track.artists,
                            userEdited: widget.track.isMetadataUserEdited,
                            interactive: !widget.isMultiSelectMode,
                            style: TextStyle(
                              color: subtitleColor,
                              fontSize: 12,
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
                    style:
                        TextStyle(color: palette.textSecondary, fontSize: 13),
                    onTap: widget.isMultiSelectMode
                        ? null
                        : () => ref
                            .read(detailNavigationProvider.notifier)
                            .openAlbum(widget.track.albumKey),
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
                    userEdited: widget.track.isMetadataUserEdited,
                    interactive: !widget.isMultiSelectMode,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.durationWidth,
                child: Text(
                  formatTrackDuration(widget.track.duration),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12.5),
                ),
              ),
              SizedBox(
                width: widget.actionsWidth,
                child: IgnorePointer(
                  ignoring: widget.isMultiSelectMode,
                  child: Opacity(
                    opacity: widget.isMultiSelectMode ? 0.35 : 1.0,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AuraFavoriteHeartButton(
                        isFavorited: widget.isFavorited,
                        identityKey: widget.track.path,
                        size: 26,
                        buttonSize: 36,
                        tooltip: 'Favorite',
                        onPressed: () => ref
                            .read(libraryProvider.notifier)
                            .toggleFavorite(widget.track.path),
                      ),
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

class _MobileTrackRowTile extends ConsumerWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorited;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final VoidCallback onLongPress;
  final VoidCallback onTap;

  const _MobileTrackRowTile({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorited,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.onLongPress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final isUnplayable = ref.watch(
      playbackStateProvider.select((s) => s.isTrackUnplayable(track.path)),
    );
    final isBroken = track.fileMissing || isUnplayable;
    final errorColor = Theme.of(context).colorScheme.error;
    final titleColor = isBroken
        ? errorColor
        : (isCurrent ? palette.accent : palette.textPrimary);
    final subtitleColor =
        isBroken ? errorColor.withValues(alpha: 0.85) : palette.textSecondary;

    final rowBg = isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : Colors.transparent;

    return Material(
      color: rowBg,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              ArtworkWidget(
                track: track,
                size: 46,
                borderRadius: 6,
                isPlayingOverlay: isCurrent,
                isPlaying: isPlaying,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isBroken) ...[
                          Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: errorColor,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: titleColor,
                              fontWeight:
                                  isCurrent ? FontWeight.w600 : FontWeight.w500,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.artistsDisplay} • ${formatTrackDuration(track.duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: subtitleColor,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IgnorePointer(
                ignoring: isMultiSelectMode,
                child: Opacity(
                  opacity: isMultiSelectMode ? 0.35 : 1.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AuraFavoriteHeartButton(
                        isFavorited: isFavorited,
                        identityKey: track.path,
                        size: 26,
                        buttonSize: 36,
                        onPressed: () => ref
                            .read(libraryProvider.notifier)
                            .toggleFavorite(track.path),
                      ),
                      _TrackContextMenuButton(track: track),
                    ],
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

