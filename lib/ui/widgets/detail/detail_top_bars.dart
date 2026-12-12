import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';
import '../common/detail_back_button.dart';

/// Animated top backdrop strip behind Desktop's 64px top bar inside a detail
/// page. Blends smoothly from the ambient cover gradient (unscrolled) to a
/// solid cover-tinted surface with a bottom border once scrolled.
class DetailDesktopTopBand extends StatelessWidget {
  final double height;
  final Color ambientColor;
  final Color? flatHeaderColor;
  final bool isCollapsed;

  const DetailDesktopTopBand({
    super.key,
    required this.height,
    required this.ambientColor,
    this.flatHeaderColor,
    required this.isCollapsed,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasFlat = flatHeaderColor != null;
    final hasTint = !hasFlat && ambientColor.a > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: height,
      decoration: BoxDecoration(
        color: hasFlat
            ? flatHeaderColor
            : (isCollapsed
                ? (hasTint
                    ? Color.alphaBlend(
                        ambientColor.withValues(alpha: 0.22),
                        palette.surface,
                      )
                    : palette.surface)
                : (hasTint ? null : palette.bg)),
        gradient: (!hasFlat && !isCollapsed && hasTint)
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  ambientColor.withValues(alpha: 0.30),
                  ambientColor.withValues(alpha: 0.24),
                ],
              )
            : null,
        border: Border(
          bottom: BorderSide(
            color: isCollapsed ? palette.border : Colors.transparent,
          ),
        ),
      ),
    );
  }
}

/// Mobile 56px two-state sticky top header bar (inside `SafeArea`) strictly
/// above the clipped scroll body of any detail page:
/// - Unscrolled: only `DetailBackButton` (`←`) over the cover-tinted surface.
/// - Scrolled: solid cover-tinted surface revealing the bold page `title`
///   (no Play/Shuffle action buttons).
class DetailMobileStickyTopBar extends StatelessWidget {
  final String title;
  final Color ambientColor;
  final Color? flatHeaderColor;
  final bool isCollapsed;
  final VoidCallback onBack;
  final Key? titleOpacityKey;
  final Key? titleKey;

  const DetailMobileStickyTopBar({
    super.key,
    required this.title,
    required this.ambientColor,
    this.flatHeaderColor,
    required this.isCollapsed,
    required this.onBack,
    this.titleOpacityKey,
    this.titleKey,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasFlat = flatHeaderColor != null;
    final hasTint = !hasFlat && ambientColor.a > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: hasFlat
            ? flatHeaderColor
            : (isCollapsed
                ? (hasTint
                    ? Color.alphaBlend(
                        ambientColor.withValues(alpha: 0.22),
                        palette.surface,
                      )
                    : palette.surface)
                : (hasTint
                    ? Color.alphaBlend(
                        ambientColor.withValues(alpha: 0.26),
                        palette.bg,
                      )
                    : palette.bg)),
        border: Border(
          bottom: BorderSide(
            color: isCollapsed ? palette.border : Colors.transparent,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                DetailBackButton(onPressed: onBack),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedOpacity(
                    key: titleOpacityKey,
                    opacity: isCollapsed ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Text(
                      title,
                      key: titleKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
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

/// Pinned `SliverPersistentHeaderDelegate` used by `DetailPageScaffold` to pin
/// a Desktop table column header row directly underneath the 64px top bar.
class PinnedDetailTableHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;

  const PinnedDetailTableHeaderDelegate({
    required this.height,
    required this.child,
  });

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(covariant PinnedDetailTableHeaderDelegate oldDelegate) {
    return oldDelegate.height != height || oldDelegate.child != child;
  }
}
