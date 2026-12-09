import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/library/library_tracks_provider.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';

/// Returns an uppercase alphabetical index character (`A`–`Z`, or `#` for
/// digits/symbols) for fast-scroll indicator bubbles.
String fastScrollInitial(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '#';
  final first = trimmed[0].toUpperCase();
  final code = first.codeUnitAt(0);
  if (code >= 0x41 && code <= 0x5A) return first;
  return '#';
}

/// Formats the sort-aware fast-scroll bubble label for [track] under
/// [sortField] (`A`–`Z`/`#` for text fields, `m:ss` for `Duration`).
String fastScrollLabelForTrack(Track track, TrackSortField sortField) {
  return switch (sortField) {
    TrackSortField.title => fastScrollInitial(track.title),
    TrackSortField.artist => fastScrollInitial(track.primaryArtist),
    TrackSortField.album => fastScrollInitial(track.album),
    TrackSortField.genre => fastScrollInitial(track.genre),
    TrackSortField.duration => formatTrackDuration(track.duration),
  };
}

class _FastScrollState {
  final bool isDragging;
  final double fraction;
  final String? activeLabel;
  final double minBubbleTop;

  const _FastScrollState({
    this.isDragging = false,
    this.fraction = 0.0,
    this.activeLabel,
    this.minBubbleTop = 8.0,
  });
}

/// Fast-scroll thumb & optional sort-aware scrubber bubble on the right edge
/// of scrollable lists/grids/detail pages (works on both Mobile and Desktop).
///
/// - Set [showBubble] to `false` (e.g. `AlbumDetailView`) for a sleek draggable
///   thumb without a floating preview bubble.
/// - Provide [trackSectionKey] or [startOffset] (e.g. `ArtistDetailView`) so
///   the thumb scrolls the full `CustomScrollView` while the preview bubble
///   activates and clamps cleanly at the top of the `Tracks` section.
class AuraFastScrollBar extends StatefulWidget {
  final ScrollController controller;
  final int itemCount;
  final String? Function(int index)? labelBuilder;
  final bool showBubble;
  final double? startOffset;
  final GlobalKey? trackSectionKey;
  final Widget child;

  const AuraFastScrollBar({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.child,
    this.labelBuilder,
    this.showBubble = true,
    this.startOffset,
    this.trackSectionKey,
  });

  @override
  State<AuraFastScrollBar> createState() => _AuraFastScrollBarState();
}

class _AuraFastScrollBarState extends State<AuraFastScrollBar> {
  final GlobalKey _stackKey = GlobalKey();
  final ValueNotifier<_FastScrollState> _state = ValueNotifier(
    const _FastScrollState(),
  );

  double? _pendingJumpOffset;
  bool _frameJumpScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant AuraFastScrollBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _state.dispose();
    super.dispose();
  }

  void _onScroll() {
    final cur = _state.value;
    if (cur.isDragging || !widget.controller.hasClients) return;
    final pos = widget.controller.position;
    final maxExt = pos.maxScrollExtent;
    final next = maxExt > 0 ? (pos.pixels / maxExt).clamp(0.0, 1.0) : 0.0;
    if ((next - cur.fraction).abs() > 0.002) {
      _state.value = _FastScrollState(
        isDragging: false,
        fraction: next,
        activeLabel: null,
      );
    }
  }

  void _scheduleJump(double offset) {
    _pendingJumpOffset = offset;
    if (_frameJumpScheduled) return;
    _frameJumpScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameJumpScheduled = false;
      final target = _pendingJumpOffset;
      _pendingJumpOffset = null;
      if (target != null && mounted && widget.controller.hasClients) {
        final maxExt = widget.controller.position.maxScrollExtent;
        widget.controller.jumpTo(target.clamp(0.0, maxExt));
      }
    });
  }

  /// Resolves the scroll offset where the `Tracks` section begins and its
  /// current viewport top coordinate for bubble clamping.
  ({double scrollStart, double viewportTop}) _resolveSectionBounds(
    double maxExt,
  ) {
    if (widget.startOffset != null) {
      final start = widget.startOffset!.clamp(0.0, maxExt);
      final currentPixels = widget.controller.position.pixels;
      return (scrollStart: start, viewportTop: start - currentPixels);
    }
    final sectionCtx = widget.trackSectionKey?.currentContext;
    final viewportCtx = _stackKey.currentContext;
    if (sectionCtx != null && viewportCtx != null) {
      final sectionBox = sectionCtx.findRenderObject() as RenderBox?;
      final viewportBox = viewportCtx.findRenderObject() as RenderBox?;
      if (sectionBox != null &&
          viewportBox != null &&
          sectionBox.hasSize &&
          viewportBox.hasSize) {
        final relY =
            sectionBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
        final scrollStart =
            (widget.controller.position.pixels + relY).clamp(0.0, maxExt);
        return (scrollStart: scrollStart, viewportTop: relY);
      }
    }
    return (scrollStart: 0.0, viewportTop: 0.0);
  }

  void _scrubTo(double localY, double trackHeight) {
    if (!widget.controller.hasClients || widget.itemCount <= 0) return;
    final maxExt = widget.controller.position.maxScrollExtent;
    if (maxExt <= 0) return;

    final frac = (localY / trackHeight).clamp(0.0, 1.0);
    final targetPixels = frac * maxExt;
    _scheduleJump(targetPixels);

    String? label;
    double minBubbleTop = 8.0;
    if (widget.showBubble && widget.labelBuilder != null) {
      final bounds = _resolveSectionBounds(maxExt);
      if (bounds.scrollStart <= 0.0 || targetPixels >= bounds.scrollStart) {
        final trackSpan =
            (maxExt - bounds.scrollStart).clamp(1.0, double.infinity);
        final trackFrac =
            ((targetPixels - bounds.scrollStart) / trackSpan).clamp(0.0, 1.0);
        final idx = (trackFrac * (widget.itemCount - 1)).round().clamp(
          0,
          widget.itemCount - 1,
        );
        label = widget.labelBuilder!(idx);
        minBubbleTop = bounds.viewportTop > 8.0 ? bounds.viewportTop : 8.0;
      }
    }

    _state.value = _FastScrollState(
      isDragging: true,
      fraction: frac,
      activeLabel: label,
      minBubbleTop: minBubbleTop,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    const thumbHeight = 44.0;

    final noScrollbarChild = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: widget.child,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackHeight = constraints.maxHeight;
        final canScroll =
            widget.itemCount > 1 && trackHeight > thumbHeight + 16;

        if (!canScroll) return noScrollbarChild;

        final maxTop = (trackHeight - thumbHeight).clamp(0.0, trackHeight);

        return Stack(
          key: _stackKey,
          children: [
            noScrollbarChild,
            ValueListenableBuilder<_FastScrollState>(
              valueListenable: _state,
              builder: (context, st, _) {
                final thumbTop = st.fraction * maxTop;
                final minBubbleTop = st.minBubbleTop.clamp(8.0, maxTop);
                final bubbleTop =
                    (thumbTop - 8).clamp(minBubbleTop, maxTop);
                final label = st.activeLabel;
                final isCompactLabel = label != null && label.length > 2;

                return Stack(
                  children: [
                    Positioned(
                      right: 2,
                      top: 0,
                      bottom: 0,
                      width: 28,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: const Key('aura_fast_scroll_thumb'),
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: (d) =>
                              _scrubTo(d.localPosition.dy, trackHeight),
                          onVerticalDragUpdate: (d) =>
                              _scrubTo(d.localPosition.dy, trackHeight),
                          onVerticalDragEnd: (_) => _state.value =
                              _FastScrollState(
                                isDragging: false,
                                fraction: _state.value.fraction,
                                activeLabel: null,
                              ),
                          onVerticalDragCancel: () => _state.value =
                              _FastScrollState(
                                isDragging: false,
                                fraction: _state.value.fraction,
                                activeLabel: null,
                              ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                right: 4,
                                top: thumbTop,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  width: st.isDragging ? 8 : 5,
                                  height: thumbHeight,
                                  decoration: BoxDecoration(
                                    color: st.isDragging
                                        ? palette.accent
                                        : palette.textSecondary
                                            .withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (widget.showBubble && st.isDragging && label != null)
                      Positioned(
                        right: 42,
                        top: bubbleTop,
                        child: IgnorePointer(
                          child: Container(
                            key: const Key('aura_fast_scroll_bubble'),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: isCompactLabel ? 12 : 0,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: palette.accent,
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: isCompactLabel ? 14 : 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}
