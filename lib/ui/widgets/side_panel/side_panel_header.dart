import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

enum SidePanelTab { queue, lyrics }

/// Top header bar for `QueueAndLyricsPanel` containing the sliding
/// `Queue (N)` / `Lyrics` tab switcher, optional `Clear` queue action,
/// and optional close (`X`) button.
class SidePanelHeader extends StatelessWidget {
  final int queueCount;
  final SidePanelTab activeTab;
  final ValueChanged<SidePanelTab> onTabSelected;
  final VoidCallback onClearQueue;
  final VoidCallback? onClose;

  const SidePanelHeader({
    super.key,
    required this.queueCount,
    required this.activeTab,
    required this.onTabSelected,
    required this.onClearQueue,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final showClear = activeTab == SidePanelTab.queue && queueCount > 0;

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SlidingSidePanelTabSwitcher(
                queueCount: queueCount,
                activeTab: activeTab,
                onTabSelected: onTabSelected,
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (showClear)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 6,
                ),
              ),
              onPressed: onClearQueue,
              child: Text(
                'Clear',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
          if (showClear && onClose != null) const SizedBox(width: 4),
          if (onClose != null)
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
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}

/// Animated top tab switcher featuring a sliding rounded-pill highlight
/// (`240ms`, [Curves.easeOutCubic]) whose `left` offset and `width` smoothly
/// track the intrinsic width of `Queue (N)` and `Lyrics`.
class SlidingSidePanelTabSwitcher extends StatelessWidget {
  final int queueCount;
  final SidePanelTab activeTab;
  final ValueChanged<SidePanelTab> onTabSelected;

  static const double _tabHorizontalPadding = 8.0;
  static const double _tabGap = 2.0;
  static const double _tabHeight = 32.0;

  const SlidingSidePanelTabSwitcher({
    super.key,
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
