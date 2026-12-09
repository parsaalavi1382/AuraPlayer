import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../selection_action_bar.dart';

/// Unified Search track row for Desktop and Mobile:
/// - Subtitle displays `Artist Name • MM:SS`
/// - Desktop: trailing Favorite (`Heart`) button + right-click context menu +
///   Ctrl/Shift multi-select
/// - Mobile: trailing `[... button] [Heart button]` (left-to-right) +
///   long-press multi-select
class SearchTrackTile extends ConsumerStatefulWidget {
  final Track track;
  final String query;
  final bool isDesktop;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorited;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final List<String> visibleTrackPaths;
  final VoidCallback onPlay;
  final VoidCallback onOpenAlbum;

  const SearchTrackTile({
    super.key,
    required this.track,
    required this.query,
    required this.isDesktop,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorited,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.visibleTrackPaths,
    required this.onPlay,
    required this.onOpenAlbum,
  });

  @override
  ConsumerState<SearchTrackTile> createState() => _SearchTrackTileState();
}

class _SearchTrackTileState extends ConsumerState<SearchTrackTile> {
  bool _hovered = false;

  Future<void> _handleContextAction(
    BuildContext context,
    String action,
  ) async {
    final ctrl = ref.read(playbackControllerProvider);
    final track = widget.track;
    switch (action) {
      case 'play':
        widget.onPlay();
      case 'play_next':
        await ctrl.playNext(track.path);
      case 'add_queue':
        await ctrl.addToQueue(track.path);
      case 'add_playlist':
        break;
      case 'go_to_album':
        widget.onOpenAlbum();
      case 'favorite':
        await ref.read(libraryProvider.notifier).toggleFavorite(track.path);
      case 'share':
        if (await File(track.path).exists()) {
          await SharePlus.instance.share(
            ShareParams(
              files: [
                XFile(
                  track.path,
                  name: p.basename(track.path),
                  mimeType: resolveAudioMimeType(track.path),
                ),
              ],
            ),
          );
        }
      case 'remove':
        await ref
            .read(libraryProvider.notifier)
            .removeTrackFromLibrary(track.path);
    }
  }

  List<PopupMenuEntry<String>> _buildMenuItems() {
    return [
      if (widget.isDesktop)
        const PopupMenuItem(value: 'play', child: Text('Play')),
      const PopupMenuItem(value: 'play_next', child: Text('Play Next')),
      const PopupMenuItem(value: 'add_queue', child: Text('Add to Queue')),
      const PopupMenuItem(
        value: 'add_playlist',
        child: Text('Add to Playlist'),
      ),
      const PopupMenuItem(value: 'go_to_album', child: Text('Go to Album')),
      PopupMenuItem(
        value: 'favorite',
        child: Text(
          widget.isFavorited ? 'Remove from Favorites' : 'Add to Favorites',
        ),
      ),
      const PopupMenuItem(value: 'share', child: Text('Share as Audio')),
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'remove', child: Text('Remove from Library')),
    ];
  }

  Future<void> _showDesktopContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final overlay = Overlay.of(context, rootOverlay: true)
        .context
        .findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final selected = await showMenu<String>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: _buildMenuItems(),
    );
    if (!context.mounted || selected == null) return;
    await _handleContextAction(context, selected);
  }

  void _handleDesktopTap() {
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final isCtrl = keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight) ||
        keys.contains(LogicalKeyboardKey.metaLeft) ||
        keys.contains(LogicalKeyboardKey.metaRight);
    final isShift = keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);
    if (isShift) {
      selNotifier.selectRange(widget.track.path, widget.visibleTrackPaths);
    } else if (isCtrl || widget.isMultiSelectMode) {
      selNotifier.toggle(widget.track.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final bgColor = widget.isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (widget.isCurrent
            ? palette.surfaceSelected
            : (_hovered ? palette.surfaceHover : Colors.transparent));

    final heartButton = IconButton(
      key: ValueKey('search_track_heart_${widget.track.path}'),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      tooltip: widget.isFavorited ? 'Remove from Favorites' : 'Add to Favorites',
      icon: Icon(
        widget.isFavorited
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        size: 18,
        color: widget.isFavorited ? palette.danger : palette.textSecondary,
      ),
      onPressed: widget.isMultiSelectMode
          ? null
          : () => ref
              .read(libraryProvider.notifier)
              .toggleFavorite(widget.track.path),
    );

    final moreButton = PopupMenuButton<String>(
      key: ValueKey('search_track_more_${widget.track.path}'),
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: Icon(Icons.more_vert_rounded, color: palette.textSecondary),
      onSelected: (action) => _handleContextAction(context, action),
      itemBuilder: (_) => _buildMenuItems(),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.isDesktop
            ? _handleDesktopTap
            : () {
                if (widget.isMultiSelectMode) {
                  selNotifier.toggle(widget.track.path);
                } else {
                  widget.onPlay();
                }
              },
        onLongPress: widget.isDesktop
            ? null
            : () => selNotifier.toggle(widget.track.path),
        onDoubleTap:
            widget.isDesktop && !widget.isMultiSelectMode ? widget.onPlay : null,
        onSecondaryTapDown: widget.isDesktop && !widget.isMultiSelectMode
            ? (details) =>
                _showDesktopContextMenu(context, details.globalPosition)
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.isMultiSelectMode
                      ? () => selNotifier.toggle(widget.track.path)
                      : widget.onPlay,
                  child: ArtworkWidget(
                    track: widget.track,
                    size: 42,
                    borderRadius: 6,
                    isPlayingOverlay: widget.isPlaying,
                    isHoverPlayOverlay: widget.isDesktop &&
                        _hovered &&
                        !widget.isPlaying &&
                        !widget.isMultiSelectMode,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SearchHighlightedText(
                      text: widget.track.title,
                      query: widget.query,
                      baseStyle: TextStyle(
                        color: widget.isCurrent
                            ? palette.accent
                            : palette.textPrimary,
                        fontWeight: widget.isCurrent
                            ? FontWeight.w700
                            : FontWeight.w600,
                        fontSize: 13.5,
                      ),
                      accentColor: palette.accent,
                    ),
                    const SizedBox(height: 2),
                    SearchHighlightedText(
                      text:
                          '${widget.track.artistsDisplay} • ${formatTrackDuration(widget.track.duration)}',
                      query: widget.query,
                      baseStyle: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                      accentColor: palette.accent,
                    ),
                  ],
                ),
              ),
              if (!widget.isMultiSelectMode) ...[
                if (widget.isDesktop)
                  heartButton
                else ...[
                  moreButton,
                  heartButton,
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Highlights case-insensitive occurrences of [query] inside [text].
class SearchHighlightedText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle baseStyle;
  final Color accentColor;

  const SearchHighlightedText({
    super.key,
    required this.text,
    required this.query,
    required this.baseStyle,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final lowerText = text.toLowerCase();
    final lowerQ = q.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;

    while (true) {
      final idx = lowerText.indexOf(lowerQ, start);
      if (idx < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: baseStyle));
        }
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx), style: baseStyle));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: baseStyle.copyWith(
            color: accentColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = idx + q.length;
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
