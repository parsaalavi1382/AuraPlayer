import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';
import '../widgets/ico_logo.dart';
import '../widgets/navigation/adaptive_tab_switcher.dart';
import '../widgets/navigation/sliding_pill_nav_bar.dart';
import '../widgets/player_bars.dart';
import '../widgets/search_overlay.dart';
import '../widgets/selection_action_bar.dart';
import '../widgets/side_panel.dart';
import 'main_shell.dart';
import 'shell_shortcuts.dart';

/// Desktop (`>= 700px`) layout for `MainShell`:
/// persistent left sidebar, nested center content `Navigator` with overlaid
/// 64px Search / Sticky Detail / Multi-Select top bar, resizable side-by-side
/// Queue/Lyrics panel, and persistent bottom transport bar.
class DesktopShellLayout extends ConsumerWidget {
  final double totalWidth;
  final AuraNavSection selectedSection;
  final ValueNotifier<AuraNavSection> selectedSectionNotifier;
  final List<SlidingPillNavDestination> destinations;
  final List<Widget> tabPages;
  final GlobalKey<NavigatorState> contentNavKey;
  final HeroController heroController;
  final bool sidePanelOpen;
  final SidePanelTab sidePanelTab;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool searchOpen;
  final String searchQuery;
  final ValueChanged<int> onDestinationSelected;
  final ValueChanged<SidePanelTab> onToggleSideTab;
  final ValueChanged<SidePanelTab> onSideTabChanged;
  final VoidCallback onCloseSidePanel;
  final VoidCallback onSearchTap;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onCloseSearch;
  final VoidCallback onBackDetail;

  const DesktopShellLayout({
    super.key,
    required this.totalWidth,
    required this.selectedSection,
    required this.selectedSectionNotifier,
    required this.destinations,
    required this.tabPages,
    required this.contentNavKey,
    required this.heroController,
    required this.sidePanelOpen,
    required this.sidePanelTab,
    required this.searchController,
    required this.searchFocusNode,
    required this.searchOpen,
    required this.searchQuery,
    required this.onDestinationSelected,
    required this.onToggleSideTab,
    required this.onSideTabChanged,
    required this.onCloseSidePanel,
    required this.onSearchTap,
    required this.onSearchChanged,
    required this.onCloseSearch,
    required this.onBackDetail,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final savedSidePanelWidth = ref.watch(sidePanelWidthProvider);
    final maxSidePanelWidthForViewport =
        (totalWidth - 216.0 - 360.0).clamp(
      kMinSidePanelWidth,
      kMaxSidePanelWidth,
    );
    final sidePanelWidth = savedSidePanelWidth.clamp(
      kMinSidePanelWidth,
      maxSidePanelWidthForViewport,
    );
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final activeDetailEntry = ref.watch(activeDetailEntryProvider);
    final stickyHeader = ref.watch(detailStickyHeaderProvider);
    final showMultiSelectBar =
        isMultiSelect || (stickyHeader?.isMultiSelectActive ?? false);

    return Scaffold(
      backgroundColor: palette.bg,
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                // Persistent Left Sidebar (locked during Multi-Select Mode)
                IgnorePointer(
                  ignoring: isMultiSelect,
                  child: Opacity(
                    opacity: isMultiSelect ? 0.45 : 1.0,
                    child: Container(
                      width: 216,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        border: Border(right: BorderSide(color: palette.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(7),
                                  child: const AuraIcoLogo(size: 28),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    'AuraPlayer',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: DesktopSlidingPillSidebar(
                              destinations: destinations,
                              selectedIndex: selectedSection.index,
                              onDestinationSelected: onDestinationSelected,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Main Center Content: full-height nested Navigator overlaid by
                // the 64px Top Search / Sticky Detail / Multi-Select bar.
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Navigator(
                        key: contentNavKey,
                        observers: [heroController],
                        onGenerateRoute: (_) => PageRouteBuilder<void>(
                          pageBuilder: (ctx, _, _) => Padding(
                            padding: const EdgeInsets.only(top: 64),
                            child: ValueListenableBuilder<AuraNavSection>(
                              valueListenable: selectedSectionNotifier,
                              builder: (_, section, _) =>
                                  DesktopCrossfadeTabSwitcher(
                                currentIndex: section.index,
                                children: tabPages,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 64,
                        child: showMultiSelectBar
                            ? (stickyHeader?.selectionActionBar ??
                                const TrackSelectionBar(height: 64))
                            : _DesktopShellTopBar(
                                palette: palette,
                                hasActiveDetail: activeDetailEntry != null,
                                stickyState: stickyHeader,
                                searchController: searchController,
                                searchFocusNode: searchFocusNode,
                                searchQuery: searchQuery,
                                onSearchTap: onSearchTap,
                                onSearchChanged: onSearchChanged,
                                onCloseSearch: onCloseSearch,
                                onBackDetail: onBackDetail,
                              ),
                      ),
                      if (searchOpen)
                        Positioned(
                          top: 64,
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: DesktopSearchOverlay(
                            query: searchQuery,
                            onClose: onCloseSearch,
                          ),
                        ),
                    ],
                  ),
                ),

                // Side-by-side Lyrics & Queue Panel
                AnimatedDesktopSidePanel(
                  isOpen: sidePanelOpen,
                  width: sidePanelWidth,
                  minWidth: kMinSidePanelWidth,
                  maxWidth: maxSidePanelWidthForViewport,
                  activeTab: sidePanelTab,
                  isLocked: isMultiSelect,
                  onTabChanged: onSideTabChanged,
                  onWidthCommitted: (w) =>
                      ref.read(libraryProvider.notifier).setSidePanelWidth(w),
                  onClose: onCloseSidePanel,
                ),
              ],
            ),
          ),

          // Persistent Bottom Transport Bar (locked during Multi-Select Mode)
          IgnorePointer(
            ignoring: isMultiSelect,
            child: Opacity(
              opacity: isMultiSelect ? 0.45 : 1.0,
              child: DesktopBottomTransportBar(
                isSidePanelOpen: sidePanelOpen,
                activeSideTab: sidePanelTab,
                onToggleSideTab: onToggleSideTab,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopShellTopBar extends StatelessWidget {
  final AuraPalette palette;
  final bool hasActiveDetail;
  final DetailStickyHeaderState? stickyState;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final String searchQuery;
  final VoidCallback onSearchTap;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onCloseSearch;
  final VoidCallback onBackDetail;

  const _DesktopShellTopBar({
    required this.palette,
    required this.hasActiveDetail,
    required this.stickyState,
    required this.searchController,
    required this.searchFocusNode,
    required this.searchQuery,
    required this.onSearchTap,
    required this.onSearchChanged,
    required this.onCloseSearch,
    required this.onBackDetail,
  });

  @override
  Widget build(BuildContext context) {
    final searchField = SizedBox(
      height: 36,
      child: ShellEscapeShortcut(
        onEscape: onCloseSearch,
        child: TextField(
          key: const Key('desktop_top_search_field'),
          controller: searchController,
          focusNode: searchFocusNode,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 13,
          ),
          onTap: onSearchTap,
          onChanged: onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Search tracks, artists, albums, genres...',
            hintStyle: TextStyle(
              color: palette.textSecondary,
              fontSize: 13,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: palette.textSecondary,
            ),
            suffixIcon: searchQuery.isNotEmpty
                ? IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: palette.textSecondary,
                    ),
                    onPressed: onCloseSearch,
                  )
                : null,
            filled: true,
            fillColor: hasActiveDetail
                ? palette.surface.withValues(alpha: 0.78)
                : palette.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: palette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: palette.accent),
            ),
          ),
        ),
      ),
    );

    if (!hasActiveDetail) {
      return Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: searchField,
        ),
      );
    }

    final activeSticky = stickyState;
    final isCollapsed = activeSticky != null && activeSticky.isCollapsed;
    final backCallback = activeSticky?.onBack ?? onBackDetail;

    final backButton = IconButton(
      key: const Key('album_detail_back_button'),
      tooltip: 'Back',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: palette.surface.withValues(alpha: 0.72),
        foregroundColor: palette.textPrimary,
      ),
      icon: const Icon(Icons.arrow_back_rounded, size: 18),
      onPressed: backCallback,
    );

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: isCollapsed
            ? Row(
                key: const ValueKey<String>('desktop_detail_sticky_bar'),
                children: [
                  backButton,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      activeSticky.title,
                      key: const Key('desktop_detail_sticky_title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (activeSticky.desktopStickyActions.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    for (var i = 0;
                        i < activeSticky.desktopStickyActions.length;
                        i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      activeSticky.desktopStickyActions[i],
                    ],
                  ],
                ],
              )
            : Stack(
                key: const ValueKey<String>('desktop_detail_unscrolled_bar'),
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: backButton,
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: searchField,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
