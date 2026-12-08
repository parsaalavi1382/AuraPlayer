part of '../../views/tracks_view.dart';

class _CleanSortHeader extends StatefulWidget {
  final String label;
  final bool active;
  final bool ascending;
  final VoidCallback onTap;

  const _CleanSortHeader({
    super.key,
    required this.label,
    required this.active,
    required this.ascending,
    required this.onTap,
  });

  @override
  State<_CleanSortHeader> createState() => _CleanSortHeaderState();
}

class _CleanSortHeaderState extends State<_CleanSortHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final color = widget.active
        ? palette.accent
        : (_hovered ? palette.textPrimary : palette.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            if (widget.active) ...[
              Icon(
                widget.ascending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 13,
                color: palette.accent,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draggable vertical column divider handle between desktop table headers.
class _ColumnResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDragDelta;

  const _ColumnResizeDivider({
    super.key,
    required this.onDragDelta,
  });

  @override
  State<_ColumnResizeDivider> createState() => _ColumnResizeDividerState();
}

class _ColumnResizeDividerState extends State<_ColumnResizeDivider> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        child: SizedBox(
          width: 12,
          height: 20,
          child: Center(
            child: Container(
              width: (_hovered || _dragging) ? 2 : 1,
              height: 14,
              color: (_hovered || _dragging) ? palette.accent : palette.border,
            ),
          ),
        ),
      ),
    );
  }
}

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
  ) async {
    widget.onSelect();
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'play', child: Text('Play')),
        const PopupMenuItem(value: 'play_next', child: Text('Play Next')),
        const PopupMenuItem(value: 'add_queue', child: Text('Add to Queue')),
        PopupMenuItem(
          value: 'favorite',
          child: Text(
            widget.isFavorited ? 'Remove from Favorites' : 'Add to Favorites',
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'details', child: Text('Track Details')),
        const PopupMenuItem(
          value: 'remove',
          child: Text('Remove from Library'),
        ),
      ],
    );

    if (!context.mounted || selected == null) return;
    final ctrl = ref.read(playbackControllerProvider);
    switch (selected) {
      case 'play':
        widget.onPlay();
      case 'play_next':
        ctrl.playNext(widget.track.path);
      case 'add_queue':
        ctrl.addToQueue(widget.track.path);
      case 'favorite':
        ref.read(libraryProvider.notifier).toggleFavorite(widget.track.path);
      case 'details':
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(widget.track.title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Artist: ${widget.track.artistsDisplay}'),
                Text('Album: ${widget.track.album}'),
                if (widget.track.genre.isNotEmpty)
                  Text('Genre: ${widget.track.genre}'),
                Text('Duration: ${formatTrackDuration(widget.track.duration)}'),
                const SizedBox(height: 6),
                Text(
                  widget.track.path,
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      case 'remove':
        ref
            .read(libraryProvider.notifier)
            .removeTrackFromLibrary(widget.track.path);
    }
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
            : (widget.isSelected
                ? palette.surfaceHover
                : (_rowHovered
                    ? palette.surfaceHover.withValues(alpha: 0.7)
                    : Colors.transparent)));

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
                          size: 44,
                          borderRadius: 6,
                          isPlayingOverlay: widget.isPlaying,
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
                          Text(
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
                          const SizedBox(height: 2),
                          Text(
                            widget.track.artistsDisplay,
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
                  ],
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.albumWidth,
                child: Text(
                  widget.track.album,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.genreWidth,
                child: Text(
                  widget.track.genre.isEmpty ? '—' : widget.track.genre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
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
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        icon: Icon(
                          widget.isFavorited
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: widget.isFavorited
                              ? palette.danger
                              : palette.textSecondary,
                        ),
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
    final titleColor = track.fileMissing
        ? palette.danger
        : (isCurrent ? palette.accent : palette.textPrimary);

    final rowBg = isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (isCurrent ? palette.surfaceSelected : Colors.transparent);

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
                isPlayingOverlay: isPlaying,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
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
                    const SizedBox(height: 2),
                    Text(
                      '${track.artistsDisplay} • ${track.album}',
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
              IgnorePointer(
                ignoring: isMultiSelectMode,
                child: Opacity(
                  opacity: isMultiSelectMode ? 0.35 : 1.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 19,
                        icon: Icon(
                          isFavorited
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isFavorited
                              ? palette.danger
                              : palette.textSecondary,
                        ),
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

