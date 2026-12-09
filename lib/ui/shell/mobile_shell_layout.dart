import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import '../views/library_secondary_views.dart';
import '../widgets/ico_logo.dart';
import '../widgets/navigation/adaptive_tab_switcher.dart';
import '../widgets/navigation/animated_bottom_nav_slot.dart';
import '../widgets/navigation/sliding_pill_nav_bar.dart';
import '../widgets/player_bars.dart';
import '../widgets/search_overlay.dart';
import '../widgets/selection_action_bar.dart';
import 'main_shell.dart';

/// Tracks the depth of pushed `PageRoute`s inside Mobile's root `Navigator`
/// (ignoring `PopupRoute`s like modal bottom sheets and dialogs so opening a
/// track's `...` context menu never hides or slides the bottom tab bar).
class MobileRouteDepthObserver extends NavigatorObserver {
  final ValueNotifier<int> depth = ValueNotifier<int>(0);
  final List<Route<dynamic>> _stack = <Route<dynamic>>[];
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    depth.dispose();
  }

  void _scheduleUpdate() {
    final next = _stack.length > 1 ? _stack.length - 1 : 0;
    if (_disposed || depth.value == next) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && depth.value != next) {
        depth.value = next;
      }
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    _stack.add(route);
    _scheduleUpdate();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    _stack.remove(route);
    _scheduleUpdate();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    _stack.remove(route);
    _scheduleUpdate();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PageRoute) _stack.remove(oldRoute);
    if (newRoute is PageRoute) _stack.add(newRoute);
    _scheduleUpdate();
  }
}

/// Mobile (`< 700px`) layout for `MainShell`:
/// nested root `Navigator` (AppBar + horizontal swipeable tabs + pushed Search,
/// Settings, and Detail routes) above the flush bottom-docked `MobileMiniPlayerBar`
/// and coordinated sliding `MobileSlidingPillNavBar`.
class MobileShellLayout extends ConsumerWidget {
  final AuraNavSection selectedSection;
  final List<SlidingPillNavDestination> destinations;
  final List<Widget> tabPages;
  final PageController pageController;
  final GlobalKey<NavigatorState> rootNavKey;
  final HeroController heroController;
  final MobileRouteDepthObserver navDepthObserver;
  final ValueChanged<int> onTabTap;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onBackDetail;

  const MobileShellLayout({
    super.key,
    required this.selectedSection,
    required this.destinations,
    required this.tabPages,
    required this.pageController,
    required this.rootNavKey,
    required this.heroController,
    required this.navDepthObserver,
    required this.onTabTap,
    required this.onPageChanged,
    required this.onBackDetail,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final detailStack = ref.watch(detailNavigationProvider);
    final bool isDetailActive = detailStack.isNotEmpty;
    final mobileIndex = AuraNavSection.mobileDestinations
        .indexOf(selectedSection)
        .clamp(0, AuraNavSection.mobileDestinations.length - 1);

    return ValueListenableBuilder<int>(
      valueListenable: navDepthObserver.depth,
      builder: (context, navDepth, _) {
        final bool showBottomNav = !isDetailActive && navDepth == 0;
        final canPopRoot = !isMultiSelect && showBottomNav;

        return PopScope(
          canPop: canPopRoot,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (isMultiSelect) {
              ref.read(trackSelectionProvider.notifier).clear();
            } else if (detailStack.isNotEmpty) {
              onBackDetail();
            } else if (rootNavKey.currentState?.canPop() == true) {
              rootNavKey.currentState!.pop();
            }
          },
          child: Scaffold(
            backgroundColor: palette.bg,
            resizeToAvoidBottomInset: false,
            body: Column(
              children: [
                Expanded(
                  child: Navigator(
                    key: rootNavKey,
                    observers: [heroController, navDepthObserver],
                    onGenerateRoute: (_) => PageRouteBuilder<void>(
                      pageBuilder: (ctx, _, _) => Consumer(
                        builder: (innerCtx, innerRef, _) {
                          final locked = innerRef.watch(
                            trackSelectionProvider.select((s) => s.isActive),
                          );
                          return Scaffold(
                            backgroundColor: palette.bg,
                            appBar: locked
                                ? const TrackSelectionBar()
                                : AppBar(
                                    title: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: const AuraIcoLogo(size: 26),
                                        ),
                                        const SizedBox(width: 8),
                                        const Flexible(
                                          child: Text(
                                            'AuraPlayer',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    actions: [
                                      IconButton(
                                        key: const Key(
                                          'mobile_appbar_search_button',
                                        ),
                                        tooltip: 'Search',
                                        icon: Icon(
                                          Icons.search_rounded,
                                          color: palette.textPrimary,
                                        ),
                                        onPressed: () {
                                          Navigator.of(innerCtx).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const MobileSearchPage(),
                                            ),
                                          );
                                        },
                                      ),
                                      IconButton(
                                        key: const Key(
                                          'mobile_appbar_settings_button',
                                        ),
                                        tooltip: 'Settings',
                                        icon: Icon(
                                          Icons.settings_rounded,
                                          color: palette.textPrimary,
                                        ),
                                        onPressed: () {
                                          Navigator.of(innerCtx).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => Scaffold(
                                                backgroundColor: palette.bg,
                                                appBar: AppBar(
                                                  title: const Text('Settings'),
                                                ),
                                                body: const SettingsView(),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                            body: MobileSwipeTabSwitcher(
                              controller: pageController,
                              swipeLocked: locked,
                              onPageChanged: onPageChanged,
                              children: tabPages,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                // Flush bottom-docked MiniPlayer (+ coordinated sliding BottomNavBar)
                // properly respecting SafeArea(top: false) with zero gap.
                ColoredBox(
                  color: palette.surface,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IgnorePointer(
                          ignoring: isMultiSelect,
                          child: Opacity(
                            opacity: isMultiSelect ? 0.45 : 1.0,
                            child: const MobileMiniPlayerBar(),
                          ),
                        ),
                        AnimatedBottomNavSlot(
                          visible: showBottomNav,
                          child: IgnorePointer(
                            ignoring: isMultiSelect,
                            child: Opacity(
                              opacity: isMultiSelect ? 0.45 : 1.0,
                              child: MobileSlidingPillNavBar(
                                destinations: destinations,
                                selectedIndex: mobileIndex,
                                pageController: pageController,
                                onDestinationSelected: onTabTap,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
