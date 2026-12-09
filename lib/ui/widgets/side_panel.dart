import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'side_panel/queue_panel_tab.dart';
import 'side_panel/side_panel_header.dart';

export 'side_panel/queue_panel_tab.dart';
export 'side_panel/queue_track_tile.dart';
export 'side_panel/side_panel_header.dart';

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
  /// directly via [detailNavigationProvider].
  final ValueChanged<Track>? onNavigateToAlbum;

  /// Optional callback invoked when navigating to a queue track's artist
  /// (e.g. from inside the Full-Screen Player). When null, opens the artist
  /// directly via [detailNavigationProvider].
  final ValueChanged<String>? onNavigateToArtist;

  const QueueAndLyricsPanel({
    super.key,
    this.initialTab = SidePanelTab.queue,
    this.onTabChanged,
    this.onClose,
    this.transparentBackground = false,
    this.showHeader = true,
    this.isVisible = true,
    this.onNavigateToAlbum,
    this.onNavigateToArtist,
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
            SidePanelHeader(
              queueCount: queueLength,
              activeTab: _activeTab,
              onTabSelected: _selectTab,
              onClearQueue: () =>
                  ref.read(playbackControllerProvider).clearQueue(),
              onClose: widget.onClose,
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
                      child: QueuePanelTab(
                        isVisible: widget.isVisible,
                        onNavigateToAlbum: widget.onNavigateToAlbum,
                        onNavigateToArtist: widget.onNavigateToArtist,
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey<SidePanelTab>(SidePanelTab.lyrics),
                      child: LyricsPanelTab(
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
