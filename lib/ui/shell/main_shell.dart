import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import '../views/library_secondary_views.dart';
import '../views/tracks_view.dart';
import '../widgets/player_bars.dart';
import '../widgets/side_panel.dart';

/// Responsive layout breakpoint (`700px`) separating Mobile and Desktop shells.
const double kResponsiveBreakpoint = 700.0;

enum AuraNavSection {
  tracks('Tracks', Icons.music_note_rounded),
  albums('Albums', Icons.album_rounded),
  artists('Artists', Icons.person_rounded),
  playlists('Playlists', Icons.queue_music_rounded),
  settings('Settings', Icons.settings_rounded);

  final String label;
  final IconData icon;
  const AuraNavSection(this.label, this.icon);
}

/// Responsive top-level application shell using [LayoutBuilder]:
/// - `< 700px` (Mobile): AppBar + main view + docked MiniPlayer (tap for
///   full-screen player sheet) + bottom `NavigationBar`.
/// - `>= 700px` (Desktop): Persistent left sidebar + main view + side-by-side
///   Queue/Lyrics panel + persistent bottom transport bar.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  AuraNavSection _selectedSection = AuraNavSection.tracks;
  bool _desktopSidePanelOpen = true;
  SidePanelTab _desktopSideTab = SidePanelTab.queue;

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

  Widget _buildActiveSection({required bool isDesktop}) {
    return switch (_selectedSection) {
      AuraNavSection.tracks => TracksView(isDesktop: isDesktop),
      AuraNavSection.albums => const AlbumsView(),
      AuraNavSection.artists => const ArtistsView(),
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
    final isScanning =
        ref.watch(libraryProvider.select((s) => s.isScanning));
    final sidePanelWidth = totalWidth >= 1120 ? 310.0 : 260.0;

    return Scaffold(
      backgroundColor: palette.bg,
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                // Persistent Left Sidebar
                Container(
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
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: FilledButton.tonalIcon(
                          key: const Key('sidebar_select_music_folder_button'),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.surfaceSelected,
                            foregroundColor: palette.accent,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                          ),
                          onPressed: isScanning
                              ? null
                              : () => ref
                                  .read(libraryProvider.notifier)
                                  .selectAndScanMusicFolder(),
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 18,
                          ),
                          label: const Text(
                            'Select Music Folder',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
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
                                  onTap: () => setState(
                                    () => _selectedSection = section,
                                  ),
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

                // Main Center Content
                Expanded(
                  child: _buildActiveSection(isDesktop: true),
                ),

                // Side-by-side Lyrics & Queue Panel
                if (_desktopSidePanelOpen)
                  Container(
                    width: sidePanelWidth,
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: palette.border)),
                    ),
                    child: QueueAndLyricsPanel(
                      initialTab: _desktopSideTab,
                      onTabChanged: (tab) =>
                          setState(() => _desktopSideTab = tab),
                      onClose: () =>
                          setState(() => _desktopSidePanelOpen = false),
                    ),
                  ),
              ],
            ),
          ),

          // Persistent Bottom Transport Bar
          DesktopBottomTransportBar(
            isSidePanelOpen: _desktopSidePanelOpen,
            activeSideTab: _desktopSideTab,
            onToggleSideTab: _toggleDesktopSidePanel,
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    final palette = context.auraColors;
    final isScanning =
        ref.watch(libraryProvider.select((s) => s.isScanning));

    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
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
        actions: [
          IconButton(
            key: const Key('appbar_select_music_folder_button'),
            tooltip: 'Select Music Folder',
            icon: Icon(
              Icons.create_new_folder_outlined,
              color: palette.accent,
            ),
            onPressed: isScanning
                ? null
                : () => ref
                    .read(libraryProvider.notifier)
                    .selectAndScanMusicFolder(),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildActiveSection(isDesktop: false)),
          const MobileMiniPlayerBar(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedSection.index,
        onDestinationSelected: (idx) {
          setState(() => _selectedSection = AuraNavSection.values[idx]);
        },
        destinations: AuraNavSection.values
            .map(
              (s) => NavigationDestination(
                icon: Icon(s.icon),
                label: s.label,
              ),
            )
            .toList(),
      ),
    );
  }
}
