import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artwork_widget.dart';
import 'common/hoverable_link_text.dart';
import 'synced_lyrics_view.dart';

enum SidePanelTab { queue, lyrics }

/// Animated Desktop Side Panel wrapper encapsulating:
/// - Smooth left-to-right slide-in on open (`300ms`, [Curves.easeOutCubic],
///   `Offset(-1.0, 0.0)` -> `Offset.zero`) with synchronized width expansion.
/// - Smooth right-to-left slide-out on close (`300ms`, [Curves.easeInCubic],
///   `Offset.zero` -> `Offset(-1.0, 0.0)`) before unmounting.
/// - Stationary container when switching between [SidePanelTab.queue] and
///   [SidePanelTab.lyrics] while already open (inner content crossfades via
///   [QueueAndLyricsPanel]).
class AnimatedDesktopSidePanel extends StatefulWidget {
  final bool isOpen;
  final double width;
  final double minWidth;
  final double maxWidth;
  final SidePanelTab activeTab;
  final ValueChanged<SidePanelTab> onTabChanged;
  final ValueChanged<double>? onWidthCommitted;
  final VoidCallback onClose;
  final bool isLocked;
  final Duration duration;

  const AnimatedDesktopSidePanel({
    super.key,
    required this.isOpen,
    required this.width,
    this.minWidth = 280.0,
    this.maxWidth = 480.0,
    required this.activeTab,
    required this.onTabChanged,
    this.onWidthCommitted,
    required this.onClose,
    this.isLocked = false,
    this.duration = const Duration(milliseconds: 300),
  });

  @override
  State<AnimatedDesktopSidePanel> createState() =>
      _AnimatedDesktopSidePanelState();
}

class _AnimatedDesktopSidePanelState extends State<AnimatedDesktopSidePanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;
  late Animation<Offset> _slideAnimation;
  double? _dragWidth;
  bool _hoveringResizeHandle = false;

  double get _effectiveWidth =>
      (_dragWidth ?? widget.width).clamp(widget.minWidth, widget.maxWidth);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.isOpen ? 1.0 : 0.0,
    );
    _rebuildAnimations();
    _controller.addStatusListener(_onStatusChanged);
  }

  void _rebuildAnimations() {
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(-1.0, 0.0),
      end: Offset.zero,
    ).animate(_curvedAnimation);
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedDesktopSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.isOpen != oldWidget.isOpen) {
      if (widget.isOpen) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatusChanged);
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details) {
    setState(() => _dragWidth = _effectiveWidth);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final current = _dragWidth ?? _effectiveWidth;
    // Panel is anchored on the right; dragging left (delta.dx < 0) widens it.
    final next =
        (current - details.delta.dx).clamp(widget.minWidth, widget.maxWidth);
    setState(() => _dragWidth = next);
  }

  void _handleDragCommit() {
    final committed = _dragWidth;
    if (committed == null) return;
    setState(() => _dragWidth = null);
    widget.onWidthCommitted?.call(committed);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isOpen && _controller.isDismissed) {
      return const SizedBox.shrink();
    }

    final palette = context.auraColors;
    final panelWidth = _effectiveWidth;
    final showResizeActive = _dragWidth != null || _hoveringResizeHandle;

    return AnimatedBuilder(
      animation: _curvedAnimation,
      builder: (context, child) {
        final t = _curvedAnimation.value.clamp(0.0, 1.0);
        if (!widget.isOpen && t == 0.0) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: SizedBox(
            width: panelWidth * t,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: panelWidth,
              maxWidth: panelWidth,
              child: SlideTransition(
                position: _slideAnimation,
                child: child,
              ),
            ),
          ),
        );
      },
      child: IgnorePointer(
        ignoring: widget.isLocked || !widget.isOpen,
        child: Opacity(
          opacity: widget.isLocked ? 0.45 : 1.0,
          child: SizedBox(
            key: const Key('desktop_side_panel_container'),
            width: panelWidth,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: showResizeActive
                            ? palette.accent.withValues(alpha: 0.7)
                            : palette.border,
                        width: showResizeActive ? 1.5 : 1.0,
                      ),
                    ),
                  ),
                  child: QueueAndLyricsPanel(
                    initialTab: widget.activeTab,
                    onTabChanged: widget.onTabChanged,
                    onClose: widget.onClose,
                    isVisible: widget.isOpen,
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 6,
                  child: MouseRegion(
                    key: const Key('desktop_side_panel_resize_handle'),
                    cursor: SystemMouseCursors.resizeColumn,
                    onEnter: (_) =>
                        setState(() => _hoveringResizeHandle = true),
                    onExit: (_) =>
                        setState(() => _hoveringResizeHandle = false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: _handleDragStart,
                      onHorizontalDragUpdate: _handleDragUpdate,
                      onHorizontalDragEnd: (_) => _handleDragCommit(),
                      onHorizontalDragCancel: _handleDragCommit,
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

  /// Optional callback invoked when navigating to a queue track's album
  /// (e.g. from inside the Full-Screen Player). When null, opens the album
  /// directly via [activeAlbumTargetProvider].
  final ValueChanged<Track>? onNavigateToAlbum;

  const QueueAndLyricsPanel({
    super.key,
    this.initialTab = SidePanelTab.queue,
    this.onTabChanged,
    this.onClose,
    this.transparentBackground = false,
    this.showHeader = true,
    this.isVisible = true,
    this.onNavigateToAlbum,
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
                  _SlidingSidePanelTabSwitcher(
                    queueCount: queueLength,
                    activeTab: _activeTab,
                    onTabSelected: _selectTab,
                  ),
                  const Spacer(),
                  if (_activeTab == SidePanelTab.queue && queueLength > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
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
                  if (_activeTab == SidePanelTab.queue &&
                      queueLength > 0 &&
                      widget.onClose != null)
                    const SizedBox(width: 4),
                  if (widget.onClose != null)
                    IconButton(
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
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
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeInOutCubic,
              switchOutCurve: Curves.easeInOutCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: child,
              ),
              child: _activeTab == SidePanelTab.queue
                  ? KeyedSubtree(
                      key: const ValueKey<SidePanelTab>(SidePanelTab.queue),
                      child: _QueueListContent(
                        isVisible: widget.isVisible,
                        onNavigateToAlbum: widget.onNavigateToAlbum,
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey<SidePanelTab>(SidePanelTab.lyrics),
                      child: SyncedLyricsView(
                        compact: !widget.transparentBackground,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated top tab switcher for [QueueAndLyricsPanel] featuring a sliding
/// rounded-pill highlight (`240ms`, [Curves.easeOutCubic]) whose `left` offset
/// and `width` smoothly track the intrinsic width of `Queue (N)` and `Lyrics`.
class _SlidingSidePanelTabSwitcher extends StatelessWidget {
  final int queueCount;
  final SidePanelTab activeTab;
  final ValueChanged<SidePanelTab> onTabSelected;

  static const double _tabHorizontalPadding = 8.0;
  static const double _tabGap = 2.0;
  static const double _tabHeight = 32.0;

  const _SlidingSidePanelTabSwitcher({
    required this.queueCount,
    required this.activeTab,
    required this.onTabSelected,
  });

  static String formatQueueLabel(int count) {
    final countText = count > 9999 ? '9999+' : '$count';
    return 'Queue ($countText)';
  }

  double _measureTabWidth(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width.ceilToDouble() + _tabHorizontalPadding * 2;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isQueue = activeTab == SidePanelTab.queue;
    const baseStyle = TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: 13,
    );

    final queueLabel = formatQueueLabel(queueCount);
    const lyricsLabel = 'Lyrics';

    final queueTabWidth = _measureTabWidth(context, queueLabel, baseStyle);
    final lyricsTabWidth = _measureTabWidth(context, lyricsLabel, baseStyle);
    final totalWidth = queueTabWidth + _tabGap + lyricsTabWidth;

    return SizedBox(
      width: totalWidth,
      height: _tabHeight,
      child: Stack(
        children: [
          AnimatedPositioned(
            key: const Key('side_panel_tab_sliding_pill'),
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: isQueue ? 0.0 : queueTabWidth + _tabGap,
            width: isQueue ? queueTabWidth : lyricsTabWidth,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surfaceSelected,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: queueTabWidth,
                height: _tabHeight,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onTabSelected(SidePanelTab.queue),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      style: baseStyle.copyWith(
                        color: isQueue
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                      child: Text(
                        queueLabel,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _tabGap),
              SizedBox(
                width: lyricsTabWidth,
                height: _tabHeight,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onTabSelected(SidePanelTab.lyrics),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      style: baseStyle.copyWith(
                        color: !isQueue
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                      child: const Text(
                        lyricsLabel,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QueueListContent extends ConsumerStatefulWidget {
  final bool isVisible;
  final ValueChanged<Track>? onNavigateToAlbum;

  const _QueueListContent({
    this.isVisible = true,
    this.onNavigateToAlbum,
  });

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
            onNavigateToAlbum: widget.onNavigateToAlbum ??
                (t) => ref
                    .read(detailNavigationProvider.notifier)
                    .openAlbum(t.albumKey),
            showMobileAlbumMenu: widget.onNavigateToAlbum != null,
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
  final ValueChanged<Track> onNavigateToAlbum;
  final bool showMobileAlbumMenu;

  const _QueueRowTile({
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
