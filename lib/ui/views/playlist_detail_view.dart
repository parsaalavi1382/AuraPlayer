import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/detail/detail_action_pills.dart';
import '../widgets/detail/detail_page_scaffold.dart';
import '../widgets/detail/entity_track_section.dart';
import '../widgets/playlist/playlist_cover_artwork.dart';
import '../widgets/playlist/playlist_detail_header.dart';
import '../widgets/playlist/smart_playlists_section.dart';
import '../widgets/selection_action_bar.dart';

/// Base Playlist Detail view built on `DetailPageScaffold`, `EntityHeroArtwork`,
/// and `EntityTrackSection`, separating playlists into 3 categories:
/// 1. Smart Playlists (excluding Favorites): flat header, badge artwork, no Hero.
/// 2. Favorites: flat header, Favorites badge artwork, no Hero.
/// 3. Custom Playlists: Hero enabled, custom cover or 4-album collage / initial
///    placeholder, live ambient gradient from the first track (or flat fallback).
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

  ({
    String title,
    Color accent,
    Widget icon,
    List<Track> tracks,
  }) _resolveBuiltInPlaylist(LibraryState lib, AuraPalette palette) {
    switch (widget.playlistId) {
      case SmartPlaylistIds.favorites:
        final favTracks = lib.tracks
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

    Playlist? customPlaylist;
    String title;
    Color? badgeAccent;
    Widget? badgeIcon;
    Color? flatHeaderColor;
    List<Track> tracks;

    if (category != PlaylistCategory.custom) {
      final builtIn = _resolveBuiltInPlaylist(lib, palette);
      title = builtIn.title;
      badgeAccent = builtIn.accent;
      badgeIcon = builtIn.icon;
      flatHeaderColor = computeFlatPlaylistHeaderColor(builtIn.accent, palette);
      tracks = builtIn.tracks;
    } else {
      for (final p in lib.playlists) {
        if (p.id == widget.playlistId) {
          customPlaylist = p;
          break;
        }
      }
      if (customPlaylist == null) {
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
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Back to Playlists'),
                ),
              ],
            ),
          ),
        );
      }
      title = customPlaylist.name;
      tracks = <Track>[
        for (final path in customPlaylist.trackPaths)
          if (lib.trackByPath(path) != null) lib.trackByPath(path)!,
      ];
    }

    final trackPaths = tracks.map((t) => t.path).toList(growable: false);
    final coverTracks = customPlaylist != null
        ? resolvePlaylistCoverTracks(customPlaylist, lib.trackByPath)
        : const <Track>[];
    final heroEnabled =
        category == PlaylistCategory.custom && widget.enableHeroTransition;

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
      ),
      onBack: widget.onBack,
      enableHeroTransition: heroEnabled,
      enableFastScroll: tracks.isNotEmpty,
      showFastScrollBubble: false,
      fastScrollItemCount: tracks.length,
      fastScrollSectionKey: _tracksSectionKey,
      desktopStickyActions: [
        DetailPrimaryPillButton(
          key: const Key('desktop_sticky_play_button'),
          icon: Icons.play_arrow_rounded,
          label: 'Play',
          onPressed: tracks.isNotEmpty
              ? () => _playPlaylist(tracks, shuffle: false)
              : null,
        ),
        DetailSecondaryPillButton(
          key: const Key('desktop_sticky_shuffle_button'),
          icon: Icons.shuffle_rounded,
          label: 'Shuffle',
          onPressed: tracks.isNotEmpty
              ? () => _playPlaylist(tracks, shuffle: true)
              : null,
        ),
      ],
      largeHeader: PlaylistDetailHeader(
        playlistId: widget.playlistId,
        title: title,
        category: category,
        customPlaylist: customPlaylist,
        tracks: tracks,
        coverTracks: coverTracks,
        badgeIcon: badgeIcon,
        badgeAccentColor: badgeAccent,
        flatHeaderColor: flatHeaderColor,
        isDesktop: isDesktop,
        enableHeroTransition: heroEnabled,
        onPlay: () => _playPlaylist(tracks, shuffle: false),
        onShuffle: () => _playPlaylist(tracks, shuffle: true),
        onAmbientColorResolved: (color) {
          if (_ambientTint != color && mounted) {
            setState(() => _ambientTint = color);
          }
        },
      ),
      bodyIsSliver: true,
      bodySliverOrList: tracks.isEmpty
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
                    ],
                  ),
                ),
              ),
            )
          : EntityTrackSection(
              sectionHeaderKey: _tracksSectionKey,
              sortedTracks: tracks,
              sortedPaths: trackPaths,
              isDesktop: isDesktop,
              sortField: TrackSortField.title,
              sortAscending: true,
              showSortControls: false,
              onToggleColumnSort: (_) {},
              onApplySort: (_, _) {},
              onPlayTrack: (track) => _playTrack(track, tracks),
              onOpenTrackAlbum: (track) {
                ref
                    .read(detailNavigationProvider.notifier)
                    .openAlbum(track.albumKey, enableHeroTransition: false);
              },
            ),
    );
  }
}
