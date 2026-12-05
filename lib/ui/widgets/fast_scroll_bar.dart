import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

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

class _FastScrollState {
  final bool isDragging;
  final double fraction;
  final String? activeLabel;

  const _FastScrollState({
    this.isDragging = false,
    this.fraction = 0.0,
    this.activeLabel,
  });
}

/// Fast-scroll thumb & optional alphabetical scrubber bubble on the right edge
/// of scrollable lists/grids (works on both Mobile and Desktop).
///
/// Suppresses Flutter's built-in desktop scrollbar so only one unified slider
/// is rendered, and drives thumb/bubble updates via [ValueNotifier] +
/// frame-coalesced `jumpTo` so fast dragging never rebuilds list rows.
class AuraFastScrollBar extends StatefulWidget {
  final ScrollController controller;
  final int itemCount;
  final String? Function(int index)? labelBuilder;
  final Widget child;

  const AuraFastScrollBar({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.child,
    this.labelBuilder,
  });

  @override
  State<AuraFastScrollBar> createState() => _AuraFastScrollBarState();
}

class _AuraFastScrollBarState extends State<AuraFastScrollBar> {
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

  void _scrubTo(double localY, double trackHeight) {
    if (!widget.controller.hasClients || widget.itemCount <= 0) return;
    final maxExt = widget.controller.position.maxScrollExtent;
    if (maxExt <= 0) return;

    final frac = (localY / trackHeight).clamp(0.0, 1.0);
    _scheduleJump(frac * maxExt);

    String? label;
    if (widget.labelBuilder != null) {
      final idx = (frac * (widget.itemCount - 1)).round().clamp(
        0,
        widget.itemCount - 1,
      );
      label = widget.labelBuilder!(idx);
    }

    _state.value = _FastScrollState(
      isDragging: true,
      fraction: frac,
      activeLabel: label,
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
          children: [
            noScrollbarChild,
            ValueListenableBuilder<_FastScrollState>(
              valueListenable: _state,
              builder: (context, st, _) {
                final thumbTop = st.fraction * maxTop;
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
                    if (st.isDragging && st.activeLabel != null)
                      Positioned(
                        right: 42,
                        top: (thumbTop - 8).clamp(8.0, maxTop),
                        child: IgnorePointer(
                          child: Container(
                            width: 48,
                            height: 48,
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
                              st.activeLabel!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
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
