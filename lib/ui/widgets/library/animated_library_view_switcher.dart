import 'package:material_ui/material_ui.dart';

/// Shared reusable Grid / List crossfade wrapper for library tabs (`Albums`,
/// `Artists`, `Genres`, etc.).
///
/// Place this widget around ONLY the scrollable Grid/List content body—keeping
/// `LibraryControlBar` (top control bar / column headers and far-right View
/// Mode toggle icon) outside so the header stays completely stationary while
/// the content smoothly crossfades (`280ms`, [Curves.easeInOutCubic]).
class AnimatedLibraryViewSwitcher extends StatelessWidget {
  final bool isGridView;
  final Widget child;
  final Duration duration;
  final Curve curve;

  const AnimatedLibraryViewSwitcher({
    super.key,
    required this.isGridView,
    required this.child,
    this.duration = const Duration(milliseconds: 280),
    this.curve = Curves.easeInOutCubic,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: curve,
      switchOutCurve: curve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child,
      ),
      child: KeyedSubtree(
        key: ValueKey<bool>(isGridView),
        child: child,
      ),
    );
  }
}
