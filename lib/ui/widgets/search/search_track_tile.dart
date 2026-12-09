import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../common/artist_links_text.dart';
import '../tracks/desktop_track_context_menu.dart';
import '../tracks/mobile_track_action_sheet.dart';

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
  final ValueChanged<String>? onOpenArtist;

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
    this.onOpenArtist,
  });

  @override
  ConsumerState<SearchTrackTile> createState() => _SearchTrackTileState();
}

class _SearchTrackTileState extends ConsumerState<SearchTrackTile> {
  bool _hovered = false;

  Future<void> _showDesktopContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) {
    return showDesktopTrackContextMenu(
      context: context,
      ref: ref,
      track: widget.track,
      globalPosition: globalPosition,
      onPlay: widget.onPlay,
      showGoToAlbum: true,
      onOpenAlbum: widget.onOpenAlbum,
    );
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

    final moreButton = IconButton(
      key: ValueKey('search_track_more_${widget.track.path}'),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      icon: Icon(
        Icons.more_vert_rounded,
        size: 19,
        color: palette.textSecondary,
      ),
      onPressed: () => showMobileTrackActionSheet(
        context: context,
        ref: ref,
        track: widget.track,
        showGoToAlbum: true,
        onOpenAlbum: widget.onOpenAlbum,
      ),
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
                    if (widget.isDesktop)
                      ArtistLinksText(
                        artists: widget.track.artists,
                        interactive: !widget.isMultiSelectMode,
                        onArtistTap: widget.onOpenArtist,
                        trailingSuffix:
                            ' • ${formatTrackDuration(widget.track.duration)}',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      )
                    else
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
