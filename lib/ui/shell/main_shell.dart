import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';
import '../views/album_detail_view.dart';
import '../views/library_secondary_views.dart';
import '../views/tracks_view.dart';
import '../widgets/ico_logo.dart';
import '../widgets/navigation/adaptive_tab_switcher.dart';
import '../widgets/navigation/animated_bottom_nav_slot.dart';
import '../widgets/navigation/sliding_pill_nav_bar.dart';
import '../widgets/player_bars.dart';
import '../widgets/search_overlay.dart';
import '../widgets/selection_action_bar.dart';
import '../widgets/side_panel.dart';

/// Responsive layout breakpoint (`700px`) separating Mobile and Desktop shells.
const double kResponsiveBreakpoint = 700.0;

/// Desktop sidebar order: Tracks, Albums, Artists, Genres, Playlists, Settings.
/// Mobile bottom nav uses the first 5 (excluding Settings, which lives in the AppBar).
enum AuraNavSection {
  tracks('Tracks', Icons.music_note_rounded),
  albums('Albums', Icons.album_rounded),
  artists('Artists', Icons.person_rounded),
  genres('Genres', Icons.category_rounded),
  playlists('Playlists', Icons.queue_music_rounded),
  settings('Settings', Icons.settings_rounded);

  final String label;
  final IconData icon;
  const AuraNavSection(this.label, this.icon);

  static const List<AuraNavSection> mobileDestinations = [
    AuraNavSection.tracks,
    AuraNavSection.albums,
    AuraNavSection.artists,
    AuraNavSection.genres,
    AuraNavSection.playlists,
  ];
}

/// Responsive top-level application shell using [LayoutBuilder]:
/// - `< 700px` (Mobile): AppBar (Search + Settings on right) + main view +
///   docked MiniPlayer (with Prev/Play/Next) + bottom `NavigationBar`
///   (`Tracks`, `Albums`, `Artists`, `Genres`, `Playlists`).
/// - `>= 700px` (Desktop): Persistent left sidebar (`Tracks`, `Albums`,
///   `Artists`, `Genres`, `Playlists`, `Settings`) + top-center Search Bar with
///   floating categorized SearchOverlay + main view + side-by-side Lyrics/Queue
///   panel + persistent bottom transport bar with Lottie controls.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  AuraNavSection _selectedSection = AuraNavSection.tracks;
  bool _desktopSidePanelOpen = true;
  SidePanelTab _desktopSideTab = SidePanelTab.queue;

  final TextEditingController _desktopSearchController =
      TextEditingController();
  final FocusNode _desktopSearchFocusNode = FocusNode();
  final PageController _mobilePageController = PageController();
  final ValueNotifier<AuraNavSection> _selectedSectionNotifier =
      ValueNotifier<AuraNavSection>(AuraNavSection.tracks);
  final GlobalKey<NavigatorState> _desktopContentNavKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _mobileRootNavKey =
      GlobalKey<NavigatorState>();
  final HeroController _desktopHeroController = HeroController();
  final HeroController _mobileHeroController = HeroController();
  final _RouteDepthObserver _mobileNavDepthObserver = _RouteDepthObserver();
  bool _isDesktopLayout = true;
  final List<int> _syncedStackIds = <int>[];
  final List<Route<void>> _syncedRoutes = <Route<void>>[];
  bool _isAnimatingMobilePage = false;
  bool _desktopSearchOpen = false;
  String _desktopSearchQuery = '';

  static final List<SlidingPillNavDestination> _desktopDestinations =
      AuraNavSection.values
          .map((s) => SlidingPillNavDestination(label: s.label, icon: s.icon))
          .toList(growable: false);

  static final List<SlidingPillNavDestination> _mobileDestinations =
      AuraNavSection.mobileDestinations
          .map((s) => SlidingPillNavDestination(label: s.label, icon: s.icon))
          .toList(growable: false);

  static const List<Widget> _desktopTabPages = [
    TracksView(isDesktop: true),
    AlbumsView(),
    ArtistsView(),
    GenresView(),
    PlaylistsView(),
    SettingsView(),
  ];

  static const List<Widget> _mobileTabPages = [
    TracksView(isDesktop: false),
    AlbumsView(),
    ArtistsView(),
    GenresView(),
    PlaylistsView(),
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (ref.read(trackSelectionProvider).isActive) {
        ref.read(trackSelectionProvider.notifier).clear();
        return true;
      }
      if (ref.read(detailNavigationProvider).isNotEmpty) {
        _popDetailAndMaybeRestorePlayer();
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _desktopSearchController.dispose();
    _desktopSearchFocusNode.dispose();
    _mobilePageController.dispose();
    _selectedSectionNotifier.dispose();
    _mobileNavDepthObserver.dispose();
    super.dispose();
  }

  void _setSelectedSection(AuraNavSection section) {
    if (_selectedSection == section &&
        _selectedSectionNotifier.value == section) {
      return;
    }
    _selectedSectionNotifier.value = section;
    setState(() => _selectedSection = section);
  }

  void _popDetailAndMaybeRestorePlayer() {
    ref.read(detailNavigationProvider.notifier).popDetail();
  }

  Route<void> _buildDetailRoute(
    DetailRouteEntry entry, {
    required bool isDesktop,
  }) {
    return PageRouteBuilder<void>(
      settings: RouteSettings(name: 'detail/${entry.id}'),
      transitionDuration: entry.skipEntranceAnimation
          ? Duration.zero
          : const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) {
        return switch (entry) {
          AlbumDetailRouteEntry(:final albumKey, :final enableHeroTransition) =>
            isDesktop
                ? AlbumDetailView(
                    key: ValueKey<int>(entry.id),
                    albumKey: albumKey,
                    topInset: 64.0,
                    showInlineBreadcrumb: false,
                    enableHeroTransition: enableHeroTransition,
                    skipEntranceAnimation: entry.skipEntranceAnimation,
                    onBack: _popDetailAndMaybeRestorePlayer,
                    onNavigateToAlbums: () {
                      ref
                          .read(detailNavigationProvider.notifier)
                          .clearDetails();
                      _setSelectedSection(AuraNavSection.albums);
                    },
                  )
                : Builder(
                    builder: (ctx) {
                      final palette = ctx.auraColors;
                      return Scaffold(
                        backgroundColor: palette.bg,
                        body: AlbumDetailView(
                          key: ValueKey<int>(entry.id),
                          albumKey: albumKey,
                          topInset: 0.0,
                          showInlineBreadcrumb: false,
                          enableHeroTransition: enableHeroTransition,
                          skipEntranceAnimation: entry.skipEntranceAnimation,
                          onBack: _popDetailAndMaybeRestorePlayer,
                          onNavigateToAlbums: () {
                            ref
                                .read(detailNavigationProvider.notifier)
                                .clearDetails();
                            _onMobileTabTap(
                              AuraNavSection.mobileDestinations.indexOf(
                                AuraNavSection.albums,
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
        };
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (entry.skipEntranceAnimation &&
            animation.status != AnimationStatus.reverse) {
          return child;
        }
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(-0.08, 0.0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  DetailOriginTab _originTabForSection(AuraNavSection section) {
    return switch (section) {
      AuraNavSection.tracks => DetailOriginTab.tracks,
      AuraNavSection.albums => DetailOriginTab.albums,
      AuraNavSection.artists => DetailOriginTab.artists,
      AuraNavSection.genres => DetailOriginTab.genres,
      AuraNavSection.playlists => DetailOriginTab.playlists,
      AuraNavSection.settings => DetailOriginTab.settings,
    };
  }

  void _syncDetailStack(List<DetailRouteEntry> stack) {
    final nav = _isDesktopLayout
        ? _desktopContentNavKey.currentState
        : _mobileRootNavKey.currentState;
    if (nav == null) return;

    if (stack.isEmpty) {
      final skipExit =
          ref.read(detailNavigationProvider.notifier).consumeSkipExitAnimation();
      if (skipExit) {
        // Remove all detail routes immediately with zero Hero flight or exit slide.
        for (var i = _syncedRoutes.length - 1; i >= 0; i--) {
          final route = _syncedRoutes[i];
          if (route.isActive) {
            nav.removeRoute(route);
          }
        }
        _syncedRoutes.clear();
        _syncedStackIds.clear();
        return;
      }
      _syncedRoutes.clear();
      _syncedStackIds.clear();
      if (nav.canPop()) {
        nav.popUntil((route) => route.isFirst);
      }
      return;
    }

    // Pop removed levels if the stack shrank.
    while (_syncedStackIds.length > stack.length) {
      _syncedStackIds.removeLast();
      if (_syncedRoutes.isNotEmpty) {
        _syncedRoutes.removeLast();
      }
      if (nav.canPop()) {
        nav.pop();
      }
    }

    // Check prefix match; if diverged, reset to root and re-push.
    var diverged = false;
    for (var i = 0; i < _syncedStackIds.length; i++) {
      if (_syncedStackIds[i] != stack[i].id) {
        diverged = true;
        break;
      }
    }
    if (diverged) {
      for (var i = _syncedRoutes.length - 1; i >= 0; i--) {
        final route = _syncedRoutes[i];
        if (route.isActive) {
          nav.removeRoute(route);
        }
      }
      _syncedRoutes.clear();
      _syncedStackIds.clear();
    }

    // Push any newly added detail entries.
    for (var i = _syncedStackIds.length; i < stack.length; i++) {
      final entry = stack[i];
      final route = _buildDetailRoute(entry, isDesktop: _isDesktopLayout);
      _syncedStackIds.add(entry.id);
      _syncedRoutes.add(route);
      nav.push(route);
    }
  }

  void _toggleDesktopSidePanel(SidePanelTab requestedTab) {
    setState(() {
      if (_desktopSidePanelOpen && _desktopSideTab == requestedTab) {
        _desktopSidePanelOpen = false;
      } else {
        _desktopSidePanelOpen = true;
        _desktopSideTab = requestedTab;
      }
    });
  }

  void _closeDesktopSearch() {
    if (!_desktopSearchOpen && _desktopSearchQuery.isEmpty) return;
    ref.read(trackSelectionProvider.notifier).clear();
    setState(() {
      _desktopSearchOpen = false;
      _desktopSearchQuery = '';
      _desktopSearchController.clear();
    });
    _desktopSearchFocusNode.unfocus();
  }

  void _onMobileTabTap(int index) {
    ref.read(detailNavigationProvider.notifier).clearDetails();
    final targetSection = AuraNavSection.mobileDestinations[index];
    _setSelectedSection(targetSection);
    if (_mobilePageController.hasClients) {
      _isAnimatingMobilePage = true;
      _mobilePageController
          .animateToPage(
            index,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        if (mounted) {
          _isAnimatingMobilePage = false;
        }
      });
    }
  }

  void _onMobilePageChanged(int index) {
    if (_isAnimatingMobilePage) return;
    final section = AuraNavSection.mobileDestinations[index];
    _setSelectedSection(section);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<DetailRouteEntry>>(detailNavigationProvider, (prev, next) {
      _syncDetailStack(next);
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kResponsiveBreakpoint;
        _isDesktopLayout = isDesktop;
        if (isDesktop) {
          return _buildDesktopLayout(context, constraints.maxWidth);
        }
        return _buildMobileLayout(context);
      },
    );
  }

  Widget _buildDesktopLayout(BuildContext context, double totalWidth) {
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
                          destinations: _desktopDestinations,
                          selectedIndex: _selectedSection.index,
                          onDestinationSelected: (idx) {
                            _closeDesktopSearch();
                            final targetSection = AuraNavSection.values[idx];
                            final stack = ref.read(detailNavigationProvider);
                            final canHeroReturnToOrigin = stack.length == 1 &&
                                stack.first.enableHeroTransition &&
                                stack.first.originTab ==
                                    _originTabForSection(targetSection);
                            if (canHeroReturnToOrigin) {
                              _setSelectedSection(targetSection);
                              ref
                                  .read(detailNavigationProvider.notifier)
                                  .popDetail();
                            } else {
                              ref
                                  .read(detailNavigationProvider.notifier)
                                  .clearDetails(skipExitAnimation: true);
                              _setSelectedSection(targetSection);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                  ),
                ),

                // Main Center Content: full-height nested Navigator (so AlbumDetailView's
                // ambient gradient extends to y = 0 behind the top bar and Hero cover
                // flights work cleanly), overlaid by the 54px Top Search / Breadcrumb bar.
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Navigator(
                        key: _desktopContentNavKey,
                        observers: [_desktopHeroController],
                        onGenerateRoute: (_) => PageRouteBuilder<void>(
                          pageBuilder: (ctx, _, _) => Padding(
                            padding: const EdgeInsets.only(top: 64),
                            child: ValueListenableBuilder<AuraNavSection>(
                              valueListenable: _selectedSectionNotifier,
                              builder: (_, section, _) =>
                                  DesktopCrossfadeTabSwitcher(
                                currentIndex: section.index,
                                children: _desktopTabPages,
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Top 64px Bar (Selection Bar OR Detail Sticky/Search Bar)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 64,
                        child: showMultiSelectBar
                            ? (stickyHeader?.selectionActionBar ??
                                const TrackSelectionBar(height: 64))
                            : _buildDesktopTopBar(
                                palette: palette,
                                hasActiveDetail: activeDetailEntry != null,
                                stickyState: stickyHeader,
                              ),
                      ),

                      if (_desktopSearchOpen)
                        Positioned(
                          top: 64,
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: DesktopSearchOverlay(
                            query: _desktopSearchQuery,
                            onClose: _closeDesktopSearch,
                          ),
                        ),
                    ],
                  ),
                ),

                // Side-by-side Lyrics & Queue Panel (slides in/out smoothly;
                // inner Lyrics/Queue content crossfades when already open).
                AnimatedDesktopSidePanel(
                  isOpen: _desktopSidePanelOpen,
                  width: sidePanelWidth,
                  minWidth: kMinSidePanelWidth,
                  maxWidth: maxSidePanelWidthForViewport,
                  activeTab: _desktopSideTab,
                  isLocked: isMultiSelect,
                  onTabChanged: (tab) => setState(() => _desktopSideTab = tab),
                  onWidthCommitted: (w) =>
                      ref.read(libraryProvider.notifier).setSidePanelWidth(w),
                  onClose: () => setState(() => _desktopSidePanelOpen = false),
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
                isSidePanelOpen: _desktopSidePanelOpen,
                activeSideTab: _desktopSideTab,
                onToggleSideTab: _toggleDesktopSidePanel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    final palette = context.auraColors;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final detailStack = ref.watch(detailNavigationProvider);
    final bool isDetailActive = detailStack.isNotEmpty;
    final mobileIndex = AuraNavSection.mobileDestinations
        .indexOf(_selectedSection)
        .clamp(0, AuraNavSection.mobileDestinations.length - 1);

    return ValueListenableBuilder<int>(
      valueListenable: _mobileNavDepthObserver.depth,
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
              _popDetailAndMaybeRestorePlayer();
            } else if (_mobileRootNavKey.currentState?.canPop() == true) {
              _mobileRootNavKey.currentState!.pop();
            }
          },
          child: Scaffold(
            backgroundColor: palette.bg,
            resizeToAvoidBottomInset: false,
            body: Column(
              children: [
                Expanded(
                  child: Navigator(
                    key: _mobileRootNavKey,
                    observers: [_mobileHeroController, _mobileNavDepthObserver],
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
                              controller: _mobilePageController,
                              swipeLocked: locked,
                              onPageChanged: _onMobilePageChanged,
                              children: _mobileTabPages,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                // Flush bottom-docked MiniPlayer (+ BottomNavBar on root tabs)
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
                                destinations: _mobileDestinations,
                                selectedIndex: mobileIndex,
                                pageController: _mobilePageController,
                                onDestinationSelected: _onMobileTabTap,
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

  Widget _buildDesktopTopBar({
    required AuraPalette palette,
    required bool hasActiveDetail,
    required DetailStickyHeaderState? stickyState,
  }) {
    final searchField = SizedBox(
      height: 36,
      child: KeyboardListener(
        focusNode: FocusNode(skipTraversal: true),
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _closeDesktopSearch();
          }
        },
        child: TextField(
          key: const Key('desktop_top_search_field'),
          controller: _desktopSearchController,
          focusNode: _desktopSearchFocusNode,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 13,
          ),
          onTap: () {
            if (_desktopSearchQuery.trim().isNotEmpty) {
              setState(() => _desktopSearchOpen = true);
            }
          },
          onChanged: (val) {
            setState(() {
              _desktopSearchQuery = val;
              _desktopSearchOpen = val.trim().isNotEmpty;
            });
          },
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
            suffixIcon: _desktopSearchQuery.isNotEmpty
                ? IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: palette.textSecondary,
                    ),
                    onPressed: _closeDesktopSearch,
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

    final isCollapsed = stickyState != null && stickyState.isCollapsed;
    final backCallback =
        stickyState?.onBack ?? _popDetailAndMaybeRestorePlayer;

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
                      stickyState.title,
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
                  if (stickyState.desktopStickyActions.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    for (var i = 0;
                        i < stickyState.desktopStickyActions.length;
                        i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      stickyState.desktopStickyActions[i],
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

class _RouteDepthObserver extends NavigatorObserver {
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
