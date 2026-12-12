import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/playlist/custom_playlists_section.dart';
import '../widgets/playlist/smart_playlists_section.dart';

/// Smart & Custom Playlists library tab:
/// - **Smart Playlists:** Restores all 4 smart playlists (`Favorites`,
///   `Recently Added`, `Recently Played`, `Most Played`) in a responsive
///   full-width `1x4` row on Desktop and `2x2` grid on Mobile.
/// - **Custom Playlists:** Header with count + persisted Apply-gated sort
///   control, dashed-border empty state, and responsive `SliverGrid` of `1:1`
///   square cards matching `Albums` / `Genres` / `Artists`.
class PlaylistsView extends ConsumerStatefulWidget {
  const PlaylistsView({super.key});

  @override
  ConsumerState<PlaylistsView> createState() => _PlaylistsViewState();
}

class _PlaylistsViewState extends ConsumerState<PlaylistsView> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _sortButtonKey = GlobalKey();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<Playlist> _sortCustomPlaylists(
    List<Playlist> input,
    PlaylistSortField field,
    bool ascending,
  ) {
    final list = List<Playlist>.of(input);
    if (field == PlaylistSortField.recentlyCreated) {
      // Newly created playlists are appended in chronological order.
      // Descending (default when picking Recently Created or reversed) puts
      // newest first; ascending puts oldest first.
      return ascending ? list : list.reversed.toList(growable: false);
    }
    list.sort((a, b) {
      final cmp = switch (field) {
        PlaylistSortField.name => compareLibraryStrings(a.name, b.name),
        PlaylistSortField.trackCount =>
          a.trackPaths.length.compareTo(b.trackPaths.length),
        PlaylistSortField.recentlyCreated => 0,
      };
      if (cmp == 0) return compareLibraryStrings(a.name, b.name);
      return ascending ? cmp : -cmp;
    });
    return list;
  }

  Future<void> _promptCreatePlaylist(BuildContext context) async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _NewPlaylistDialog(),
    );
    if (created != null && created.trim().isNotEmpty) {
      await ref.read(libraryProvider.notifier).createPlaylist(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

    final favTracks = lib.tracks
        .where((t) => lib.favoritePaths.contains(t.path))
        .toList(growable: false);
    final recentAdded = List<Track>.of(lib.tracks)
      ..sort((a, b) => (b.fileMtimeMs ?? 0).compareTo(a.fileMtimeMs ?? 0));
    final recentPlayed = lib.tracks
        .where((t) => t.lastPlayed != null)
        .toList()
      ..sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!));
    final mostPlayed = lib.tracks.where((t) => t.playCount > 0).toList()
      ..sort((a, b) => b.playCount.compareTo(a.playCount));

    final smartItems = [
      SmartPlaylistItem(
        playlistId: SmartPlaylistIds.favorites,
        cardKey: const Key('smart_playlist_favorites'),
        title: 'Favorites',
        icon: Icons.favorite_rounded,
        accent: palette.danger,
        tracks: favTracks,
      ),
      SmartPlaylistItem(
        playlistId: SmartPlaylistIds.recentlyAdded,
        cardKey: const Key('smart_playlist_recently_added'),
        title: 'Recently Added',
        customIcon: RecentlyAddedVectorIcon(
          color: Colors.amber.shade600,
          size: 21,
        ),
        accent: Colors.amber.shade600,
        tracks: recentAdded,
      ),
      SmartPlaylistItem(
        playlistId: SmartPlaylistIds.recentlyPlayed,
        cardKey: const Key('smart_playlist_recently_played'),
        title: 'Recently Played',
        icon: Icons.history_rounded,
        accent: palette.accent,
        tracks: recentPlayed,
      ),
      SmartPlaylistItem(
        playlistId: SmartPlaylistIds.mostPlayed,
        cardKey: const Key('smart_playlist_most_played'),
        title: 'Most Played',
        icon: Icons.trending_up_rounded,
        accent: Colors.tealAccent.shade700,
        tracks: mostPlayed,
      ),
    ];

    final rawCustom =
        lib.playlists.where((p) => !SmartPlaylistIds.isSmart(p.id)).toList();
    final sortField = lib.settings.playlistSortField;
    final sortAscending = lib.settings.playlistSortAscending;
    final customPlaylists =
        _sortCustomPlaylists(rawCustom, sortField, sortAscending);

    return AuraFastScrollBar(
      controller: _scrollController,
      itemCount: customPlaylists.isEmpty ? 1 : customPlaylists.length,
      showBubble: customPlaylists.isNotEmpty &&
          sortField == PlaylistSortField.name,
      labelBuilder: customPlaylists.isEmpty
          ? null
          : (i) => fastScrollInitial(customPlaylists[i].name),
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            sliver: SliverToBoxAdapter(
              child: SmartPlaylistsSection(
                items: smartItems,
                isDesktop: isDesktop,
                onCreatePlaylist: () => _promptCreatePlaylist(context),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            sliver: CustomPlaylistsSection(
              playlists: customPlaylists,
              isDesktop: isDesktop,
              sortButtonKey: _sortButtonKey,
              sortField: sortField,
              sortAscending: sortAscending,
              onApplySort: (field, asc) =>
                  ref.read(libraryProvider.notifier).setPlaylistSort(field, asc),
              onCreatePlaylist: () => _promptCreatePlaylist(context),
              trackByPath: lib.trackByPath,
            ),
          ),
        ],
      ),
    );
  }
}

class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Playlist'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Playlist name'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('Create'),
        ),
      ],
    );
  }
}
