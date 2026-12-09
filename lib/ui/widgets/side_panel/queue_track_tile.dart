import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../common/hoverable_link_text.dart';

/// Individual reorderable track row inside [QueuePanelTab].
class QueueTrackTile extends StatefulWidget {
  final int index;
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final ValueChanged<Track> onNavigateToAlbum;
  final bool showMobileAlbumMenu;

  const QueueTrackTile({
    super.key,
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onRemove,
    required this.onNavigateToAlbum,
    this.showMobileAlbumMenu = false,
  });

  @override
  State<QueueTrackTile> createState() => _QueueTrackTileState();
}

class _QueueTrackTileState extends State<QueueTrackTile> {
  bool _hovered = false;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final showEq = widget.isCurrent && widget.isPlaying;
    final showHoverPlay = _isDesktop && _hovered && !showEq;

    final cover = ArtworkWidget(
      track: widget.track,
      size: 36,
      borderRadius: 6,
      isPlayingOverlay: showEq,
      isHoverPlayOverlay: showHoverPlay,
    );

    final rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: widget.index,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 18,
                color: palette.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
          if (_isDesktop)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: widget.onPlay,
                child: cover,
              ),
            )
          else
            cover,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HoverableLinkText(
                  text: widget.track.title,
                  enableHover: _isDesktop,
                  onTap: _isDesktop
                      ? () => widget.onNavigateToAlbum(widget.track)
                      : null,
                  style: TextStyle(
                    color:
                        widget.isCurrent ? palette.accent : palette.textPrimary,
                    fontWeight:
                        widget.isCurrent ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                Text(
                  widget.track.artistsDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (!_isDesktop && widget.showMobileAlbumMenu)
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              iconSize: 18,
              icon: Icon(
                Icons.more_vert_rounded,
                color: palette.textSecondary,
              ),
              onSelected: (action) {
                if (action == 'go_to_album') {
                  widget.onNavigateToAlbum(widget.track);
                } else if (action == 'remove') {
                  widget.onRemove();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'go_to_album',
                  child: Text('Go to Album'),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text('Remove from Queue'),
                ),
              ],
            )
          else
            IconButton(
              style: IconButton.styleFrom(
                enabledMouseCursor: SystemMouseCursors.click,
              ),
              icon: Icon(
                Icons.close_rounded,
                size: 16,
                color: palette.textSecondary,
              ),
              tooltip: 'Remove from queue',
              onPressed: widget.onRemove,
            ),
        ],
      ),
    );

    if (_isDesktop) {
      return MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: _hovered
              ? palette.surfaceHover.withValues(alpha: 0.45)
              : Colors.transparent,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onDoubleTap: widget.onPlay,
            child: rowBody,
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onPlay,
        child: rowBody,
      ),
    );
  }
}
