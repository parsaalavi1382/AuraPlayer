import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/detail/detail_action_pills.dart';
import '../widgets/detail/detail_page_scaffold.dart';
import '../widgets/playlist/edit_playlist_modal.dart';
import '../widgets/playlist/playlist_cover_artwork.dart';
import '../widgets/playlist/playlist_detail_header.dart';
import '../widgets/playlist/playlist_track_section.dart';
import '../widgets/playlist/smart_playlists_section.dart';
import '../widgets/selection_action_bar.dart';

/// Playlist Detail view built on `DetailPageScaffold`, `EntityHeroArtwork`,
/// and `PlaylistTrackSection`, separating playlists into 3 categories:
/// 1. Smart Playlists (excluding Favorites): flat header, badge artwork, no Hero,
///    no sorting/reordering, no remove-from-playlist action.
/// 2. Favorites: flat header, Favorites badge artwork, no Hero, persistent sort,
///    drag-and-drop reordering, and removal via heart / menu / multi-select.
/// 3. Custom Playlists: Hero enabled, persistent sort, drag-and-drop reordering,
///    removal, and live ambient gradient + 2x2 collage updates on order changes.
class PlaylistDetailView extends ConsumerStatefulWidget {
  final String playlistId;
  final double topInset;
  final bool enableHeroTransition;
  final VoidCallback onBack;

  const PlaylistDetailView({
    super.key,
    required this.playlistId,
    this.topInset = 0.0,
    this.enableHeroTransition = false,
    required this.onBack,
  });

  @override
  ConsumerState<PlaylistDetailView> createState() => _PlaylistDetailViewState();
}

class _PlaylistDetailViewState extends ConsumerState<PlaylistDetailView> {
  final GlobalKey _tracksSectionKey = GlobalKey();
  Color? _ambientTint;
  bool _isMobileReorderMode = false;
  List<Track>? _mobileDraftTracks;

  PlaylistCategory get _category {
    if (widget.playlistId == SmartPlaylistIds.favorites) {
      return PlaylistCategory.favorites;
    }
    if (SmartPlaylistIds.isSmart(widget.playlistId)) {
      return PlaylistCategory.smart;
    }
    return PlaylistCategory.custom;
  }

  void _playPlaylist(List<Track> tracks, {required bool shuffle}) {
    final paths = tracks.map((t) => t.path).toList(growable: false);
    if (paths.isEmpty) return;
    ref.read(playbackControllerProvider).playAll(paths, shuffle: shuffle);
  }

  void _playTrack(Track track, List<Track> tracks) {
    if (track.fileMissing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This audio file is missing on disk.')),
      );
      return;
    }
    final playback = ref.read(playbackStateProvider);
    final paths = tracks.map((t) => t.path).toList(growable: false);
    ref.read(playbackControllerProvider).playAll(
          paths,
          shuffle: playback.shuffle,
          startTrackPath: track.path,
        );
  }

  List<Track> _applySort(
    List<Track> baseTracks,
    PlaylistDetailSortConfig config,
  ) {
    if (config.field == PlaylistDetailSortField.custom) {
      return baseTracks;
    }
    final sorted = List<Track>.of(baseTracks);
    int cmpText(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    sorted.sort((a, b) {
      final res = switch (config.field) {
        PlaylistDetailSortField.custom => 0,
        PlaylistDetailSortField.title => cmpText(a.title, b.title),
        PlaylistDetailSortField.artist =>
          cmpText(a.artistsDisplay, b.artistsDisplay),
        PlaylistDetailSortField.album => cmpText(a.album, b.album),
        PlaylistDetailSortField.genre => cmpText(a.genre, b.genre),
        PlaylistDetailSortField.duration => a.duration.compareTo(b.duration),
      };
      return config.ascending ? res : -res;
    });
    return sorted;
  }

  void _toggleDesktopColumnSort(
    PlaylistDetailSortField column,
    PlaylistDetailSortConfig current,
  ) {
    PlaylistDetailSortField nextField;
    bool nextAsc;
    if (column == PlaylistDetailSortField.title) {
      if (current.field == PlaylistDetailSortField.title) {
        if (current.ascending) {
          nextField = PlaylistDetailSortField.title;
          nextAsc = false;
        } else {
          nextField = PlaylistDetailSortField.artist;
          nextAsc = true;
        }
      } else if (current.field == PlaylistDetailSortField.artist) {
        if (current.ascending) {
          nextField = PlaylistDetailSortField.artist;
          nextAsc = false;
        } else {
          nextField = PlaylistDetailSortField.title;
          nextAsc = true;
        }
      } else {
        nextField = PlaylistDetailSortField.title;
        nextAsc = true;
      }
    } else if (current.field == column) {
      nextField = column;
      nextAsc = !current.ascending;
    } else {
      nextField = column;
      nextAsc = true;
    }
    ref
        .read(libraryProvider.notifier)
        .setPlaylistDetailSort(widget.playlistId, nextField, nextAsc);
  }

  void _handleDesktopReorder(
    List<Track> displayTracks,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= displayTracks.length ||
        newIndex < 0 ||
        newIndex >= displayTracks.length) {
      return;
    }
    final reordered = List<Track>.of(displayTracks);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    final notifier = ref.read(libraryProvider.notifier);
    notifier.setPlaylistDetailSort(
      widget.playlistId,
      PlaylistDetailSortField.custom,
      true,
    );
    notifier.reorderPlaylistTracks(
      widget.playlistId,
      reordered.map((t) => t.path).toList(growable: false),
    );
  }

  void _enterMobileReorderMode(List<Track> displayTracks) {
    ref.read(trackSelectionProvider.notifier).clear();
    setState(() {
      _isMobileReorderMode = true;
      _mobileDraftTracks = List<Track>.of(displayTracks);
    });
  }

  void _handleMobileDraftReorder(int oldIndex, int newIndex) {
    final draft = _mobileDraftTracks;
    if (draft == null ||
        oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= draft.length ||
        newIndex < 0 ||
        newIndex >= draft.length) {
      return;
    }
    setState(() {
      final moved = draft.removeAt(oldIndex);
      draft.insert(newIndex, moved);
    });
  }

  Future<void> _finishMobileReorder() async {
    final draft = _mobileDraftTracks;
    setState(() {
      _isMobileReorderMode = false;
      _mobileDraftTracks = null;
    });
    if (draft == null) return;
    final notifier = ref.read(libraryProvider.notifier);
    await notifier.setPlaylistDetailSort(
      widget.playlistId,
      PlaylistDetailSortField.custom,
      true,
    );
    await notifier.reorderPlaylistTracks(
      widget.playlistId,
      draft.map((t) => t.path).toList(growable: false),
    );
  }

  Future<void> _openEditPlaylistModal({
    required PlaylistCategory category,
    required String title,
    required String? coverPath,
    required List<Track> baseTracks,
  }) async {
    if (category == PlaylistCategory.smart) return;
    final result = await showEditPlaylistModal(
      context: context,
      category: category,
      playlistId: widget.playlistId,
      currentName: title,
      currentCoverPath: coverPath,
      initialOrderedTrackPaths:
          baseTracks.map((t) => t.path).toList(growable: false),
    );
    if (!mounted) return;
    if (result == EditPlaylistModalResult.deleted) {
      ref
          .read(detailNavigationProvider.notifier)
          .removePlaylistRoutes(widget.playlistId, skipExitAnimation: true);
    }
  }

  ({
    String title,
    Color accent,
    Widget icon,
    List<Track> tracks,
  }) _resolveBuiltInPlaylist(LibraryState lib, AuraPalette palette) {
    switch (widget.playlistId) {
      case SmartPlaylistIds.favorites:
        Playlist? favPl;
        for (final p in lib.playlists) {
          if (p.id == SmartPlaylistIds.favorites) {
            favPl = p;
            break;
          }
        }
        final favTracks = favPl != null
            ? <Track>[
                for (final path in favPl.trackPaths)
                  if (lib.trackByPath(path) != null) lib.trackByPath(path)!,
              ]
            : lib.tracks
                .where((t) => lib.favoritePaths.contains(t.path))
                .toList(growable: false);
        return (
          title: 'Favorites',
          accent: palette.danger,
          icon: Icon(Icons.favorite_rounded, color: palette.danger, size: 64),
          tracks: favTracks,
        );
      case SmartPlaylistIds.recentlyAdded:
        final recentAdded = List<Track>.of(lib.tracks)
          ..sort((a, b) => (b.fileMtimeMs ?? 0).compareTo(a.fileMtimeMs ?? 0));
        return (
          title: 'Recently Added',
          accent: Colors.amber.shade600,
          icon: RecentlyAddedVectorIcon(
            color: Colors.amber.shade600,
            size: 62,
          ),
          tracks: recentAdded,
        );
      case SmartPlaylistIds.recentlyPlayed:
        final recentPlayed = lib.tracks
            .where((t) => t.lastPlayed != null)
            .toList()
          ..sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!));
        return (
          title: 'Recently Played',
          accent: palette.accent,
          icon: Icon(Icons.history_rounded, color: palette.accent, size: 64),
          tracks: recentPlayed,
        );
      default:
        final mostPlayed = lib.tracks.where((t) => t.playCount > 0).toList()
          ..sort((a, b) => b.playCount.compareTo(a.playCount));
        return (
          title: 'Most Played',
          accent: Colors.tealAccent.shade700,
          icon: Icon(
            Icons.trending_up_rounded,
            color: Colors.tealAccent.shade700,
            size: 64,
          ),
          tracks: mostPlayed,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final category = _category;
    final allowSortAndReorder = category != PlaylistCategory.smart;

    Playlist? customPlaylist;
    String title;
    Color? badgeAccent;
    Widget? badgeIcon;
    Color? flatHeaderColor;
    List<Track> baseTracks;

    if (category != PlaylistCategory.custom) {
      final builtIn = _resolveBuiltInPlaylist(lib, palette);
      title = builtIn.title;
      badgeAccent = builtIn.accent;
      badgeIcon = builtIn.icon;
      flatHeaderColor = computeFlatPlaylistHeaderColor(builtIn.accent, palette);
      baseTracks = builtIn.tracks;
    } else {
      for (final p in lib.playlists) {
        if (p.id == widget.playlistId) {
          customPlaylist = p;
          break;
        }
      }
      if (customPlaylist == null) {
        return _PlaylistNotFoundFallback(onBack: widget.onBack);
      }
      title = customPlaylist.name;
      baseTracks = <Track>[
        for (final path in customPlaylist.trackPaths)
          if (lib.trackByPath(path) != null) lib.trackByPath(path)!,
      ];
    }

    final sortConfig = allowSortAndReorder
        ? (lib.settings.playlistDetailSorts[widget.playlistId] ??
            const PlaylistDetailSortConfig())
        : const PlaylistDetailSortConfig();

    final displayTracks = (!isDesktop &&
            _isMobileReorderMode &&
            _mobileDraftTracks != null)
        ? _mobileDraftTracks!
        : (allowSortAndReorder
            ? _applySort(baseTracks, sortConfig)
            : baseTracks);

    final trackPaths = displayTracks.map((t) => t.path).toList(growable: false);
    final coverTracks = category == PlaylistCategory.custom
        ? resolvePlaylistCoverTracksFromList(displayTracks)
        : const <Track>[];
    final heroEnabled =
        category == PlaylistCategory.custom && widget.enableHeroTransition;

    final String? removeLabel = switch (category) {
      PlaylistCategory.smart => null,
      PlaylistCategory.favorites => 'Remove from Favorites',
      PlaylistCategory.custom => 'Remove from playlist',
    };

    Future<void> removePaths(List<String> paths) => ref
        .read(libraryProvider.notifier)
        .removeTracksFromPlaylist(widget.playlistId, paths);

    return DetailPageScaffold(
      routeId: 'playlist:${widget.playlistId}',
      title: title,
      ambientColor: category == PlaylistCategory.custom
          ? (_ambientTint ?? Colors.transparent)
          : Colors.transparent,
      flatHeaderColor: flatHeaderColor,
      desktopTopInset: widget.topInset,
      scrollViewKey: const Key('playlist_detail_scroll_view'),
      mobileStickyTitleOpacityKey:
          const Key('mobile_playlist_sticky_title_opacity'),
      mobileStickyTitleKey: const Key('mobile_playlist_sticky_title'),
      isMultiSelectActive: isMultiSelect,
      selectionActionBar: TrackSelectionBar(
        height: isDesktop ? 64 : kToolbarHeight,
        availablePaths: trackPaths,
        removeFromPlaylistLabel: removeLabel,
        onRemoveFromPlaylist: removeLabel != null ? removePaths : null,
      ),
      onBack: widget.onBack,
      enableHeroTransition: heroEnabled,
      enableFastScroll: displayTracks.isNotEmpty && !_isMobileReorderMode,
      showFastScrollBubble: false,
      fastScrollItemCount: displayTracks.length,
      fastScrollSectionKey: _tracksSectionKey,
      desktopStickyActions: [
        DetailPrimaryPillButton(
          key: const Key('desktop_sticky_play_button'),
          icon: Icons.play_arrow_rounded,
          label: 'Play',
          onPressed: displayTracks.isNotEmpty
              ? () => _playPlaylist(displayTracks, shuffle: false)
              : null,
        ),
        DetailSecondaryPillButton(
          key: const Key('desktop_sticky_shuffle_button'),
          icon: Icons.shuffle_rounded,
          label: 'Shuffle',
          onPressed: displayTracks.isNotEmpty
              ? () => _playPlaylist(displayTracks, shuffle: true)
              : null,
        ),
      ],
      largeHeader: PlaylistDetailHeader(
        playlistId: widget.playlistId,
        title: title,
        category: category,
        customPlaylist: customPlaylist,
        tracks: displayTracks,
        coverTracks: coverTracks,
        badgeIcon: badgeIcon,
        badgeAccentColor: badgeAccent,
        flatHeaderColor: flatHeaderColor,
        isDesktop: isDesktop,
        enableHeroTransition: heroEnabled,
        onPlay: () => _playPlaylist(displayTracks, shuffle: false),
        onShuffle: () => _playPlaylist(displayTracks, shuffle: true),
        onEditPlaylist: allowSortAndReorder
            ? () => _openEditPlaylistModal(
                  category: category,
                  title: title,
                  coverPath: customPlaylist?.coverPath,
                  baseTracks: baseTracks,
                )
            : null,
        isEditDisabled: isMultiSelect || (!isDesktop && _isMobileReorderMode),
        onAmbientColorResolved: (color) {
          if (_ambientTint != color && mounted) {
            setState(() => _ambientTint = color);
          }
        },
      ),
      bodyIsSliver: true,
      bodySliverOrList: displayTracks.isEmpty
          ? SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 44,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.music_note_rounded,
                        size: 44,
                        color: palette.textSecondary.withValues(alpha: 0.6),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No tracks in this playlist yet',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                      if (allowSortAndReorder) ...[
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const Key('playlist_empty_add_tracks_button'),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: isMultiSelect
                              ? null
                              : () => _openEditPlaylistModal(
                                    category: category,
                                    title: title,
                                    coverPath: customPlaylist?.coverPath,
                                    baseTracks: baseTracks,
                                  ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text(
                            'Add Tracks',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          : PlaylistTrackSection(
              sectionHeaderKey: _tracksSectionKey,
              tracks: displayTracks,
              trackPaths: trackPaths,
              isDesktop: isDesktop,
              allowSort: allowSortAndReorder,
              allowReorder: allowSortAndReorder,
              isMobileReorderMode: !isDesktop && _isMobileReorderMode,
              sortField: sortConfig.field,
              sortAscending: sortConfig.ascending,
              hideFavoriteToggleInMenu: category == PlaylistCategory.favorites,
              removeFromPlaylistLabel: removeLabel,
              onRemoveTrack: removeLabel != null
                  ? (track) => removePaths([track.path])
                  : null,
              onToggleColumnSort: (col) =>
                  _toggleDesktopColumnSort(col, sortConfig),
              onApplyMobileSort: (field, ascending) => ref
                  .read(libraryProvider.notifier)
                  .setPlaylistDetailSort(widget.playlistId, field, ascending),
              onEnterMobileReorderMode: () =>
                  _enterMobileReorderMode(displayTracks),
              onFinishMobileReorder: _finishMobileReorder,
              onReorderTracks: (oldIndex, newIndex) {
                if (isDesktop) {
                  _handleDesktopReorder(displayTracks, oldIndex, newIndex);
                } else {
                  _handleMobileDraftReorder(oldIndex, newIndex);
                }
              },
              onPlayTrack: (track) => _playTrack(track, displayTracks),
              onOpenTrackAlbum: (track) {
                ref
                    .read(detailNavigationProvider.notifier)
                    .openAlbum(track.albumKey, enableHeroTransition: false);
              },
            ),
    );
  }
}

class _PlaylistNotFoundFallback extends StatelessWidget {
  final VoidCallback onBack;

  const _PlaylistNotFoundFallback({required this.onBack});

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return ColoredBox(
      color: palette.bg,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: 48,
              color: palette.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              'Playlist not found',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Back to Playlists'),
            ),
          ],
        ),
      ),
    );
  }
}
