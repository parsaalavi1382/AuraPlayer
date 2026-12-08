import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Descriptor for a single navigation destination in [DesktopSlidingPillSidebar]
/// or [MobileSlidingPillNavBar].
class SlidingPillNavDestination {
  final String label;
  final IconData icon;

  const SlidingPillNavDestination({
    required this.label,
    required this.icon,
  });
}

/// Desktop vertical sidebar list with a smoothly gliding rounded-square pill
/// highlight (`220ms`, [Curves.easeOutCubic]) that animates between active
/// destinations.
class DesktopSlidingPillSidebar extends StatelessWidget {
  final List<SlidingPillNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Duration duration;
  final Curve curve;

  static const double _itemHeight = 42.0;
  static const double _itemGap = 4.0;
  static const double _stride = _itemHeight + _itemGap;

  const DesktopSlidingPillSidebar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.duration = const Duration(milliseconds: 220),
    this.curve = Curves.easeOutCubic,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final clampedIndex =
        selectedIndex.clamp(0, destinations.length - 1);
    final totalHeight = destinations.isEmpty
        ? 0.0
        : destinations.length * _stride - _itemGap;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: SizedBox(
        height: totalHeight,
        child: Stack(
          children: [
            // Smoothly gliding active-tab rounded pill indicator
            AnimatedPositioned(
              key: const Key('desktop_nav_sliding_pill'),
              duration: duration,
              curve: curve,
              top: clampedIndex * _stride,
              left: 0,
              right: 0,
              height: _itemHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.surfaceSelected,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            // Transparent interactive destination rows on top of the pill
            Column(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(destinations.length, (index) {
                final dest = destinations[index];
                final selected = index == clampedIndex;
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: index == destinations.length - 1 ? 0 : _itemGap,
                  ),
                  child: SizedBox(
                    height: _itemHeight,
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onDestinationSelected(index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              TweenAnimationBuilder<Color?>(
                                duration: duration,
                                curve: curve,
                                tween: ColorTween(
                                  end: selected
                                      ? palette.accent
                                      : palette.textSecondary,
                                ),
                                builder: (context, color, _) => Icon(
                                  dest.icon,
                                  size: 20,
                                  color: color,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  curve: curve,
                                  style: TextStyle(
                                    color: selected
                                        ? palette.textPrimary
                                        : palette.textSecondary,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    fontSize: 13,
                                  ),
                                  child: Text(
                                    dest.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mobile bottom navigation bar with a rounded pill active-tab indicator
/// synchronized directly to [pageController] so it glides continuously both
/// when tapping a destination AND interactively during a horizontal finger
/// swipe between tabs.
class MobileSlidingPillNavBar extends StatelessWidget {
  final List<SlidingPillNavDestination> destinations;
  final int selectedIndex;
  final PageController pageController;
  final ValueChanged<int> onDestinationSelected;

  static const double _barHeight = 68.0;
  static const double _pillHeight = 32.0;
  static const double _pillMaxWidth = 60.0;
  static const double _pillTop = 8.0;

  const MobileSlidingPillNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.pageController,
    required this.onDestinationSelected,
  });

  double _currentPage(int count) {
    if (pageController.hasClients &&
        pageController.position.hasContentDimensions) {
      final page = pageController.page;
      if (page != null) {
        return page.clamp(0.0, (count - 1).toDouble());
      }
    }
    return selectedIndex.clamp(0, count - 1).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final count = destinations.length;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(
          top: BorderSide(color: palette.border),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _barHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slotWidth =
                  count > 0 ? constraints.maxWidth / count : constraints.maxWidth;
              final pillWidth =
                  (slotWidth - 16.0).clamp(36.0, _pillMaxWidth);

              return AnimatedBuilder(
                animation: pageController,
                builder: (context, _) {
                  final page = _currentPage(count);
                  final pillLeft =
                      page * slotWidth + (slotWidth - pillWidth) / 2.0;

                  return Stack(
                    children: [
                      // Continuously synchronized sliding pill highlight
                      Positioned(
                        key: const Key('mobile_nav_sliding_pill'),
                        left: pillLeft,
                        top: _pillTop,
                        width: pillWidth,
                        height: _pillHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      // Destination buttons
                      Row(
                        children: List<Widget>.generate(count, (index) {
                          final dest = destinations[index];
                          final proximity =
                              (1.0 - (page - index).abs()).clamp(0.0, 1.0);
                          final iconColor = Color.lerp(
                            palette.textSecondary,
                            palette.accent,
                            proximity,
                          );
                          final labelColor = Color.lerp(
                            palette.textSecondary,
                            palette.textPrimary,
                            proximity,
                          );
                          final isActive = proximity > 0.5;

                          return Expanded(
                            child: Semantics(
                              selected: index == selectedIndex,
                              button: true,
                              label: dest.label,
                              child: InkWell(
                                onTap: () => onDestinationSelected(index),
                                splashColor:
                                    palette.accent.withValues(alpha: 0.12),
                                highlightColor: Colors.transparent,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: _pillTop),
                                    SizedBox(
                                      height: _pillHeight,
                                      child: Center(
                                        child: Icon(
                                          dest.icon,
                                          size: 22,
                                          color: iconColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      dest.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: isActive
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: labelColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
