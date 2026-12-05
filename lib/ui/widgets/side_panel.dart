import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artwork_widget.dart';
import 'synced_lyrics_view.dart';

enum SidePanelTab { queue, lyrics }

/// Reusable Queue & Synced Lyrics panel.
///
/// Displayed side-by-side on Desktop (`>= 700px`) and embedded inside the
/// full-screen player sheet on Mobile (`< 700px`).
class QueueAndLyricsPanel extends ConsumerStatefulWidget {
  final SidePanelTab initialTab;
  final ValueChanged<SidePanelTab>? onTabChanged;
  final VoidCallback? onClose;

  /// When true (e.g., inside the full-screen player over blurred album art),
  /// keeps the background transparent instead of painting a solid surface fill.
  final bool transparentBackground;

  /// When false, hides the Queue/Lyrics tab header (used when the parent modal
  /// already provides its own Art/Lyrics/Queue switcher).
  final bool showHeader;

  /// Whether this panel is currently visible to the user (used to trigger
  /// queue auto-scroll when switching tabs inside persistent Stacks).
  final bool isVisible;

  const QueueAndLyricsPanel({
    super.key,
    this.initialTab = SidePanelTab.queue,
    this.onTabChanged,
    this.onClose,
    this.transparentBackground = false,
    this.showHeader = true,
    this.isVisible = true,
  });

  @override
  ConsumerState<QueueAndLyricsPanel> createState() =>
      _QueueAndLyricsPanelState();
}

class _QueueAndLyricsPanelState extends ConsumerState<QueueAndLyricsPanel> {
  late SidePanelTab _activeTab = widget.initialTab;

  @override
  void didUpdateWidget(covariant QueueAndLyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _activeTab = widget.initialTab;
    }
  }

  void _selectTab(SidePanelTab tab) {
    setState(() => _activeTab = tab);
    widget.onTabChanged?.call(tab);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final queueLength = ref.watch(
      playbackStateProvider.select((s) => s.queue.length),
    );

    return ColoredBox(
      color: widget.transparentBackground
          ? Colors.transparent
          : palette.surface,
      child: Column(
        children: [
          if (widget.showHeader)
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette.border)),
              ),
              child: Row(
                children: [
                  Flexible(
                    child: _TabPill(
                      label: 'Queue ($queueLength)',
                      selected: _activeTab == SidePanelTab.queue,
                      onTap: () => _selectTab(SidePanelTab.queue),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: _TabPill(
                      label: 'Lyrics',
                      selected: _activeTab == SidePanelTab.lyrics,
                      onTap: () => _selectTab(SidePanelTab.lyrics),
                    ),
                  ),
                  const Spacer(),
                  if (_activeTab == SidePanelTab.queue && queueLength > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(40, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () =>
                          ref.read(playbackControllerProvider).clearQueue(),
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: palette.textSecondary,
                      ),
                      tooltip: 'Close panel',
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
          Expanded(
            child: _activeTab == SidePanelTab.queue
                ? _QueueListContent(isVisible: widget.isVisible)
                : SyncedLyricsView(compact: !widget.transparentBackground),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? palette.surfaceSelected : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? palette.accent : palette.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _QueueListContent extends ConsumerStatefulWidget {
  final bool isVisible;

  const _QueueListContent({this.isVisible = true});

  @override
  ConsumerState<_QueueListContent> createState() => _QueueListContentState();
}

class _QueueListContentState extends ConsumerState<_QueueListContent> {
  static const double _kQueueItemExtent = 56.0;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void didUpdateWidget(covariant _QueueListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isVisible && widget.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent() {
    if (!mounted || !_scrollController.hasClients) return;
    final idx = ref.read(playbackStateProvider).queueIndex;
    if (idx < 0) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final target = (idx * _kQueueItemExtent - 8.0).clamp(0.0, maxExtent);
    _scrollController.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final (queue, queueIndex, isPlaying) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.queue, s.queueIndex, s.isPlaying),
      ),
    );
    final library = ref.watch(libraryProvider);

    if (queue.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.queue_music_rounded,
                size: 40,
                color: palette.textSecondary.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                'Queue is empty',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select a song or click Play All to start listening.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: ReorderableListView.builder(
        scrollController: _scrollController,
        itemExtent: _kQueueItemExtent,
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: queue.length,
        onReorderItem: (oldIndex, newIndex) {
          ref.read(playbackControllerProvider).reorderQueue(oldIndex, newIndex);
        },
        itemBuilder: (context, index) {
          final path = queue[index];
          final track = library.trackByPath(path) ??
              Track(path: path, title: path.split(RegExp(r'[\\/]')).last);
          final isCurrent = index == queueIndex;

          return _QueueRowTile(
            key: ValueKey('queue_$path'),
            index: index,
            track: track,
            isCurrent: isCurrent,
            isPlaying: isPlaying,
            onPlay: () =>
                ref.read(playbackControllerProvider).playQueueIndex(index),
            onRemove: () =>
                ref.read(playbackControllerProvider).removeFromQueue(path),
          );
        },
      ),
    );
  }
}

class _QueueRowTile extends StatefulWidget {
  final int index;
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  const _QueueRowTile({
    super.key,
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onRemove,
  });

  @override
  State<_QueueRowTile> createState() => _QueueRowTileState();
}

class _QueueRowTileState extends State<_QueueRowTile> {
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
                Text(
                  widget.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
