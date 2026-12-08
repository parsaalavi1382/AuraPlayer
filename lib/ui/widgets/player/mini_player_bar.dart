part of '../player_bars.dart';

/// Responsive entry point for the bottom mini-player bar, delegating to
/// [DesktopBottomTransportBar] (`>= 700px`) or [MobileMiniPlayerBar] (`< 700px`).
class MiniPlayerBar extends StatelessWidget {
  final bool isSidePanelOpen;
  final SidePanelTab activeSideTab;
  final ValueChanged<SidePanelTab> onToggleSideTab;

  const MiniPlayerBar({
    super.key,
    required this.isSidePanelOpen,
    required this.activeSideTab,
    required this.onToggleSideTab,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;
    if (isDesktop) {
      return DesktopBottomTransportBar(
        isSidePanelOpen: isSidePanelOpen,
        activeSideTab: activeSideTab,
        onToggleSideTab: onToggleSideTab,
      );
    }
    return const MobileMiniPlayerBar();
  }
}
