import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import '../views/library_secondary_views.dart';
import '../views/tracks_view.dart';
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
  bool _desktopSearchOpen = false;
  String _desktopSearchQuery = '';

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
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _desktopSearchController.dispose();
    _desktopSearchFocusNode.dispose();
    super.dispose();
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
    setState(() {
      _desktopSearchOpen = false;
      _desktopSearchQuery = '';
      _desktopSearchController.clear();
    });
    _desktopSearchFocusNode.unfocus();
  }

  Widget _buildActiveSection({required bool isDesktop}) {
    return switch (_selectedSection) {
      AuraNavSection.tracks => TracksView(isDesktop: isDesktop),
      AuraNavSection.albums => const AlbumsView(),
      AuraNavSection.artists => const ArtistsView(),
      AuraNavSection.genres => const GenresView(),
      AuraNavSection.playlists => const PlaylistsView(),
      AuraNavSection.settings => const SettingsView(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kResponsiveBreakpoint;
        if (isDesktop) {
          return _buildDesktopLayout(context, constraints.maxWidth);
        }
        return _buildMobileLayout(context);
      },
    );
  }

  Widget _buildDesktopLayout(BuildContext context, double totalWidth) {
    final palette = context.auraColors;
    final sidePanelWidth = totalWidth >= 1120 ? 310.0 : 260.0;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );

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
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: palette.accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.graphic_eq_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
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
                        child: ListView(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          children: AuraNavSection.values.map((section) {
                            final selected = _selectedSection == section;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Material(
                                color: selected
                                    ? palette.surfaceSelected
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    _closeDesktopSearch();
                                    setState(() => _selectedSection = section);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          section.icon,
                                          size: 20,
                                          color: selected
                                              ? palette.accent
                                              : palette.textSecondary,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            section.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: selected
                                                  ? palette.textPrimary
                                                  : palette.textSecondary,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
                  ),
                ),

                // Main Center Content with Top-Center Search Bar (replaced by Selection Bar)
                Expanded(
                  child: Column(
                    children: [
                      if (isMultiSelect)
                        const TrackSelectionBar(height: 54)
                      else
                      // Fixed Top-Center Search Bar
                      Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: SizedBox(
                            height: 36,
                            child: KeyboardListener(
                              focusNode: FocusNode(skipTraversal: true),
                              onKeyEvent: (event) {
                                if (event is KeyDownEvent &&
                                    event.logicalKey ==
                                        LogicalKeyboardKey.escape) {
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
                                  hintText:
                                      'Search tracks, artists, albums, genres...',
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
                                  fillColor: palette.surface,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(18),
                                    borderSide:
                                        BorderSide(color: palette.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(18),
                                    borderSide:
                                        BorderSide(color: palette.accent),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Active Section + Floating SearchOverlay below top search bar
                      Expanded(
                        child: Stack(
                          children: [
                            _buildActiveSection(isDesktop: true),
                            if (_desktopSearchOpen && !isMultiSelect)
                              Positioned.fill(
                                child: DesktopSearchOverlay(
                                  query: _desktopSearchQuery,
                                  onClose: _closeDesktopSearch,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Side-by-side Lyrics & Queue Panel (locked during Multi-Select Mode)
                if (_desktopSidePanelOpen)
                  IgnorePointer(
                    ignoring: isMultiSelect,
                    child: Opacity(
                      opacity: isMultiSelect ? 0.45 : 1.0,
                      child: Container(
                        width: sidePanelWidth,
                        decoration: BoxDecoration(
                          border:
                              Border(left: BorderSide(color: palette.border)),
                        ),
                        child: QueueAndLyricsPanel(
                          initialTab: _desktopSideTab,
                          onTabChanged: (tab) =>
                              setState(() => _desktopSideTab = tab),
                          onClose: () =>
                              setState(() => _desktopSidePanelOpen = false),
                        ),
                      ),
                    ),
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
    final mobileIndex = AuraNavSection.mobileDestinations
        .indexOf(_selectedSection)
        .clamp(0, AuraNavSection.mobileDestinations.length - 1);

    return PopScope(
      canPop: !isMultiSelect,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isMultiSelect) {
          ref.read(trackSelectionProvider.notifier).clear();
        }
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        appBar: isMultiSelect
            ? const TrackSelectionBar()
            : AppBar(
        title: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: palette.accent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                color: Colors.white,
                size: 16,
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'AuraPlayer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        // Ordered right-to-left: Settings on far right, Search immediately to its left
        actions: [
          IconButton(
            key: const Key('mobile_appbar_search_button'),
            tooltip: 'Search',
            icon: Icon(Icons.search_rounded, color: palette.textPrimary),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MobileSearchPage(),
                ),
              );
            },
          ),
          IconButton(
            key: const Key('mobile_appbar_settings_button'),
            tooltip: 'Settings',
            icon: Icon(Icons.settings_rounded, color: palette.textPrimary),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    backgroundColor: palette.bg,
                    appBar: AppBar(title: const Text('Settings')),
                    body: const SettingsView(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _selectedSection == AuraNavSection.settings
                ? const TracksView(isDesktop: false)
                : _buildActiveSection(isDesktop: false),
          ),
          IgnorePointer(
            ignoring: isMultiSelect,
            child: Opacity(
              opacity: isMultiSelect ? 0.45 : 1.0,
              child: const MobileMiniPlayerBar(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: IgnorePointer(
        ignoring: isMultiSelect,
        child: Opacity(
          opacity: isMultiSelect ? 0.45 : 1.0,
          child: NavigationBar(
            selectedIndex: mobileIndex,
            onDestinationSelected: (idx) {
              setState(
                () => _selectedSection = AuraNavSection.mobileDestinations[idx],
              );
            },
            destinations: AuraNavSection.mobileDestinations
                .map(
                  (s) => NavigationDestination(
                    icon: Icon(s.icon),
                    label: s.label,
                  ),
                )
                .toList(),
          ),
        ),
      ),
    ),
    );
  }
}
