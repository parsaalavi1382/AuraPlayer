import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import '../views/album_detail_view.dart';
import '../views/artist_detail_view.dart';
import '../views/genre_detail_view.dart';
import '../views/library_secondary_views.dart';
import '../views/playlist_detail_view.dart';
import '../views/tracks_view.dart';
import '../widgets/navigation/sliding_pill_nav_bar.dart';
import '../widgets/side_panel.dart';
import 'desktop_shell_layout.dart';
import 'mobile_shell_layout.dart';
import 'shell_shortcuts.dart';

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

/// Responsive top-level application shell coordinator using [LayoutBuilder]:
/// delegates Desktop (`>= 700px`) to [DesktopShellLayout] and Mobile (`< 700px`)
/// to [MobileShellLayout] while owning shared navigation keys, Hero controllers,
/// detail route stack synchronization, and global keyboard shortcuts.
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
  final MobileRouteDepthObserver _mobileNavDepthObserver =
      MobileRouteDepthObserver();
  late final ShellHardwareKeyController _hardwareKeyController;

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
    _hardwareKeyController = ShellHardwareKeyController(
      onEscapePressed: _handleEscapeShortcut,
    )..attach();
  }

  bool _handleEscapeShortcut() {
    if (ref.read(trackSelectionProvider).isActive) {
      ref.read(trackSelectionProvider.notifier).clear();
      return true;
    }
    if (ref.read(detailNavigationProvider).isNotEmpty) {
      _popDetail();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _hardwareKeyController.dispose();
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

  void _popDetail() {
    ref.read(detailNavigationProvider.notifier).popDetail();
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
                    onBack: _popDetail,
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
                          onBack: _popDetail,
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
          ArtistDetailRouteEntry(
            :final artistName,
            :final enableHeroTransition,
          ) =>
            isDesktop
                ? ArtistDetailView(
                    key: ValueKey<int>(entry.id),
                    artistName: artistName,
                    topInset: 64.0,
                    enableHeroTransition: enableHeroTransition,
                    onBack: _popDetail,
                  )
                : Builder(
                    builder: (ctx) {
                      final palette = ctx.auraColors;
                      return Scaffold(
                        backgroundColor: palette.bg,
                        body: ArtistDetailView(
                          key: ValueKey<int>(entry.id),
                          artistName: artistName,
                          topInset: 0.0,
                          enableHeroTransition: enableHeroTransition,
                          onBack: _popDetail,
                        ),
                      );
                    },
                  ),
          GenreDetailRouteEntry(
            :final genreName,
            :final enableHeroTransition,
          ) =>
            isDesktop
                ? GenreDetailView(
                    key: ValueKey<int>(entry.id),
                    genreName: genreName,
                    topInset: 64.0,
                    enableHeroTransition: enableHeroTransition,
                    onBack: _popDetail,
                  )
                : Builder(
                    builder: (ctx) {
                      final palette = ctx.auraColors;
                      return Scaffold(
                        backgroundColor: palette.bg,
                        body: GenreDetailView(
                          key: ValueKey<int>(entry.id),
                          genreName: genreName,
                          topInset: 0.0,
                          enableHeroTransition: enableHeroTransition,
                          onBack: _popDetail,
                        ),
                      );
                    },
                  ),
          PlaylistDetailRouteEntry(
            :final playlistId,
            :final enableHeroTransition,
          ) =>
            isDesktop
                ? PlaylistDetailView(
                    key: ValueKey<int>(entry.id),
                    playlistId: playlistId,
                    topInset: 64.0,
                    enableHeroTransition: enableHeroTransition,
                    onBack: _popDetail,
                  )
                : Builder(
                    builder: (ctx) {
                      final palette = ctx.auraColors;
                      return Scaffold(
                        backgroundColor: palette.bg,
                        body: PlaylistDetailView(
                          key: ValueKey<int>(entry.id),
                          playlistId: playlistId,
                          topInset: 0.0,
                          enableHeroTransition: enableHeroTransition,
                          onBack: _popDetail,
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

  void _syncDetailStack(List<DetailRouteEntry> stack) {
    final nav = _isDesktopLayout
        ? _desktopContentNavKey.currentState
        : _mobileRootNavKey.currentState;
    if (nav == null) return;

    if (stack.isEmpty) {
      final skipExit =
          ref.read(detailNavigationProvider.notifier).consumeSkipExitAnimation();
      for (var i = _syncedRoutes.length - 1; i >= 0; i--) {
        final route = _syncedRoutes[i];
        if (!route.isActive) continue;
        if (!skipExit && i == _syncedRoutes.length - 1 && route.isCurrent) {
          nav.pop();
        } else {
          nav.removeRoute(route);
        }
      }
      _syncedRoutes.clear();
      _syncedStackIds.clear();
      return;
    }

    while (_syncedStackIds.length > stack.length) {
      _syncedStackIds.removeLast();
      if (_syncedRoutes.isNotEmpty) {
        _syncedRoutes.removeLast();
      }
      if (nav.canPop()) {
        nav.pop();
      }
    }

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

    for (var i = _syncedStackIds.length; i < stack.length; i++) {
      final entry = stack[i];
      final route = _buildDetailRoute(entry, isDesktop: _isDesktopLayout);
      _syncedStackIds.add(entry.id);
      _syncedRoutes.add(route);
      nav.push(route);
    }
  }

  void _onDesktopDestinationSelected(int idx) {
    _closeDesktopSearch();
    final targetSection = AuraNavSection.values[idx];
    final stack = ref.read(detailNavigationProvider);
    final canHeroReturnToOrigin = stack.length == 1 &&
        stack.first.enableHeroTransition &&
        stack.first.originTab == _originTabForSection(targetSection);
    if (canHeroReturnToOrigin) {
      _setSelectedSection(targetSection);
      ref.read(detailNavigationProvider.notifier).popDetail();
    } else {
      ref
          .read(detailNavigationProvider.notifier)
          .clearDetails(skipExitAnimation: true);
      _setSelectedSection(targetSection);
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
    ref.listen<(int, String?)>(
      playbackStateProvider.select((s) => (s.errorId, s.errorMessage)),
      (prev, next) {
        final (errorId, message) = next;
        if (errorId == 0 || message == null || message.isEmpty) return;
        if (prev != null && prev.$1 == errorId) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        final errorBg = Theme.of(context).colorScheme.error;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      message,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              backgroundColor: errorBg,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
            ),
          );
      },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kResponsiveBreakpoint;
        _isDesktopLayout = isDesktop;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (isDesktop)
              DesktopShellLayout(
                totalWidth: constraints.maxWidth,
                selectedSection: _selectedSection,
                selectedSectionNotifier: _selectedSectionNotifier,
                destinations: _desktopDestinations,
                tabPages: _desktopTabPages,
                contentNavKey: _desktopContentNavKey,
                heroController: _desktopHeroController,
                sidePanelOpen: _desktopSidePanelOpen,
                sidePanelTab: _desktopSideTab,
                searchController: _desktopSearchController,
                searchFocusNode: _desktopSearchFocusNode,
                searchOpen: _desktopSearchOpen,
                searchQuery: _desktopSearchQuery,
                onDestinationSelected: _onDesktopDestinationSelected,
                onToggleSideTab: _toggleDesktopSidePanel,
                onSideTabChanged: (tab) => setState(() => _desktopSideTab = tab),
                onCloseSidePanel: () =>
                    setState(() => _desktopSidePanelOpen = false),
                onSearchTap: () {
                  if (_desktopSearchQuery.trim().isNotEmpty) {
                    setState(() => _desktopSearchOpen = true);
                  }
                },
                onSearchChanged: (val) {
                  setState(() {
                    _desktopSearchQuery = val;
                    _desktopSearchOpen = val.trim().isNotEmpty;
                  });
                },
                onCloseSearch: _closeDesktopSearch,
                onBackDetail: _popDetail,
              )
            else
              MobileShellLayout(
                selectedSection: _selectedSection,
                destinations: _mobileDestinations,
                tabPages: _mobileTabPages,
                pageController: _mobilePageController,
                rootNavKey: _mobileRootNavKey,
                heroController: _mobileHeroController,
                navDepthObserver: _mobileNavDepthObserver,
                onTabTap: _onMobileTabTap,
                onPageChanged: _onMobilePageChanged,
                onBackDetail: _popDetail,
              ),
            const _ManualScanBlockingOverlay(),
          ],
        );
      },
    );
  }
}

/// Non-dismissible modal waiting overlay shown exclusively during user-initiated
/// manual scans / full rescans (`isScanning && isManualScan`), preventing clicks
/// on stale library items while keeping silent startup/resume delta scans
/// completely non-blocking.
class _ManualScanBlockingOverlay extends ConsumerWidget {
  const _ManualScanBlockingOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scanState = ref.watch(
      libraryProvider.select(
        (s) => (
          active: s.isScanning && s.isManualScan,
          current: s.scanCurrent,
          total: s.scanTotal,
          file: s.scanCurrentFile,
        ),
      ),
    );
    if (!scanState.active) return const SizedBox.shrink();

    final palette = context.auraColors;
    final progress = scanState.total > 0
        ? (scanState.current / scanState.total).clamp(0.0, 1.0)
        : null;

    return PopScope(
      canPop: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ModalBarrier(
            dismissible: false,
            color: Colors.black.withValues(alpha: 0.58),
          ),
          Center(
            child: Material(
              key: const Key('manual_scan_blocking_overlay'),
              color: palette.surface,
              elevation: 12,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: palette.border),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360, minWidth: 280),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: palette.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Scanning Music Library…',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (scanState.total > 0)
                            Text(
                              '${scanState.current} / ${scanState.total}',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: palette.border.withValues(alpha: 0.4),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            palette.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        scanState.file.isNotEmpty
                            ? scanState.file
                            : 'Preparing folders…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
