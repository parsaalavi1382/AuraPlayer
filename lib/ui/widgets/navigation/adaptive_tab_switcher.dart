import 'package:material_ui/material_ui.dart';

/// Wraps a tab's subtree with [AutomaticKeepAliveClientMixin] so its widget
/// state and scroll position remain preserved across tab switches (both in
/// Mobile's [PageView] and Desktop's crossfade stack).
class KeepAliveTabPage extends StatefulWidget {
  final Widget child;

  const KeepAliveTabPage({
    super.key,
    required this.child,
  });

  @override
  State<KeepAliveTabPage> createState() => _KeepAliveTabPageState();
}

class _KeepAliveTabPageState extends State<KeepAliveTabPage>
    with AutomaticKeepAliveClientMixin<KeepAliveTabPage> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Desktop tab switcher that performs a smooth crossfade ([duration] = `320ms`,
/// [curve] = [Curves.easeInOutCubic]) when switching tabs while keeping ALL
/// tabs mounted in the widget tree at all times via [Offstage], [TickerMode],
/// [IgnorePointer], and [FadeTransition].
///
/// Because every tab keeps an identical widget-tree structure at all times,
/// switching tabs never unmounts or resets any tab's [ScrollController] or
/// internal state.
class DesktopCrossfadeTabSwitcher extends StatefulWidget {
  final int currentIndex;
  final List<Widget> children;
  final Duration duration;
  final Curve curve;

  const DesktopCrossfadeTabSwitcher({
    super.key,
    required this.currentIndex,
    required this.children,
    this.duration = const Duration(milliseconds: 320),
    this.curve = Curves.easeInOutCubic,
  });

  @override
  State<DesktopCrossfadeTabSwitcher> createState() =>
      _DesktopCrossfadeTabSwitcherState();
}

class _DesktopCrossfadeTabSwitcherState
    extends State<DesktopCrossfadeTabSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;
  int? _previousIndex;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _controller.addStatusListener(_handleAnimationStatus);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previousIndex != null) {
      if (mounted) {
        setState(() {
          _previousIndex = null;
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant DesktopCrossfadeTabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
      );
    }
    if (widget.currentIndex != oldWidget.currentIndex) {
      _previousIndex = oldWidget.currentIndex;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: List<Widget>.generate(widget.children.length, (index) {
        final isActive = index == widget.currentIndex;
        final isOutgoing = index == _previousIndex;
        final isVisible = isActive || isOutgoing;

        final Animation<double> opacity = isActive
            ? (_previousIndex == null
                ? const AlwaysStoppedAnimation<double>(1.0)
                : _curvedAnimation)
            : (isOutgoing
                ? ReverseAnimation(_curvedAnimation)
                : const AlwaysStoppedAnimation<double>(0.0));

        return Offstage(
          key: ValueKey<int>(index),
          offstage: !isVisible,
          child: TickerMode(
            enabled: isVisible,
            child: IgnorePointer(
              ignoring: !isActive,
              child: ExcludeSemantics(
                excluding: !isActive,
                child: FadeTransition(
                  opacity: opacity,
                  child: KeepAliveTabPage(
                    child: widget.children[index],
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Mobile tab switcher backed by a synchronized [PageView] supporting both
/// programmatic tab taps (`240ms`, [Curves.easeOutCubic]) and natural
/// horizontal finger swipes between tabs while preserving every tab's state
/// and scroll position via [KeepAliveTabPage].
class MobileSwipeTabSwitcher extends StatelessWidget {
  final PageController controller;
  final List<Widget> children;
  final ValueChanged<int> onPageChanged;
  final bool swipeLocked;

  const MobileSwipeTabSwitcher({
    super.key,
    required this.controller,
    required this.children,
    required this.onPageChanged,
    this.swipeLocked = false,
  });

  @override
  Widget build(BuildContext context) {
    return PageView(
      controller: controller,
      physics: swipeLocked
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      onPageChanged: onPageChanged,
      children: children
          .map((child) => KeepAliveTabPage(child: child))
          .toList(growable: false),
    );
  }
}
