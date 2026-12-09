import 'package:material_ui/material_ui.dart';

/// Coordinates the smooth slide-down / slide-up animation of the Mobile bottom
/// navigation bar (`280ms`, `Curves.easeOutCubic`) so any widget stacked
/// directly above it (such as `MobileMiniPlayerBar`) rides smoothly downward to
/// dock flush above the system gesture bar when entering a detail page, and
/// lifts smoothly back up when returning to a root library tab.
class AnimatedBottomNavSlot extends StatefulWidget {
  final bool visible;
  final Widget child;

  const AnimatedBottomNavSlot({
    super.key,
    required this.visible,
    required this.child,
  });

  @override
  State<AnimatedBottomNavSlot> createState() => _AnimatedBottomNavSlotState();
}

class _AnimatedBottomNavSlotState extends State<AnimatedBottomNavSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.visible ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedBottomNavSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (_controller.isDismissed) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: _curved.value,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
