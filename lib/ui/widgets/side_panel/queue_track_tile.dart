import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/playback_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../common/artist_links_text.dart';
import '../common/hoverable_link_text.dart';
import '../tracks/desktop_track_context_menu.dart';

/// Individual reorderable track row inside [QueuePanelTab].
class QueueTrackTile extends ConsumerStatefulWidget {
  final int index;
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final ValueChanged<Track> onNavigateToAlbum;
  final ValueChanged<String>? onNavigateToArtist;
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
    this.onNavigateToArtist,
    this.showMobileAlbumMenu = false,
  });

  @override
  ConsumerState<QueueTrackTile> createState() => _QueueTrackTileState();
}

class _QueueTrackTileState extends ConsumerState<QueueTrackTile> {
  bool _hovered = false;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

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
    final showEq = widget.isCurrent;
    final showHoverPlay = _isDesktop && _hovered && !showEq;

    final cover = ArtworkWidget(
      track: widget.track,
      size: 36,
      borderRadius: 6,
      isPlayingOverlay: showEq,
      isPlaying: widget.isPlaying,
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
                isBroken
                    ? Icons.error_outline_rounded
                    : Icons.drag_indicator_rounded,
                size: 18,
                color: isBroken
                    ? errorColor
                    : palette.textSecondary.withValues(alpha: 0.7),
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
                    color: titleColor,
                    fontWeight:
                        widget.isCurrent ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                ArtistLinksText(
                  artists: widget.track.artists,
                  userEdited: widget.track.isMetadataUserEdited,
                  interactive: _isDesktop,
                  onArtistTap: widget.onNavigateToArtist,
                  style: TextStyle(
                    color: subtitleColor,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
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
            onSecondaryTapUp: (details) => showDesktopTrackContextMenu(
              context: context,
              ref: ref,
              track: widget.track,
              globalPosition: details.globalPosition,
              onPlay: widget.onPlay,
              showGoToAlbum: false,
              showGoToArtist: false,
              showGoToGenre: true,
              onOpenAlbum: () => widget.onNavigateToAlbum(widget.track),
            ),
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
