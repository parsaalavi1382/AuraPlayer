import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/artist/artist_detail_header.dart';
import '../widgets/artist/artist_track_table.dart';
import '../widgets/detail/detail_action_pills.dart';
import '../widgets/detail/detail_album_collection.dart';
import '../widgets/detail/detail_page_scaffold.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/selection_action_bar.dart';

/// Dedicated, modular Artist Detail page built directly on `DetailPageScaffold`:
/// - Circular artist avatar (`ArtistAvatarCollage`) + conditional ambient
///   gradient derived from the artist's first available album cover (disabled
///   when the artist has 0 albums)
/// - Sections: `Albums` (primary), `Appears on` (guest/featured), and sortable
///   `Tracks` (Desktop resizable/sortable Title-Case table; Mobile Sort button
///   + list)
/// - Scoped Hero transitions for `ArtistsView <-> ArtistDetailView` and
///   `ArtistDetailView <-> AlbumDetailView`.
class ArtistDetailView extends ConsumerStatefulWidget {
  final String artistName;
  final double topInset;
  final bool enableHeroTransition;
  final VoidCallback onBack;

  const ArtistDetailView({
    super.key,
    required this.artistName,
    this.topInset = 0.0,
    this.enableHeroTransition = false,
    required this.onBack,
  });

  @override
  ConsumerState<ArtistDetailView> createState() => _ArtistDetailViewState();
}

class _ArtistDetailViewState extends ConsumerState<ArtistDetailView> {
  final GlobalKey _tracksSectionKey = GlobalKey();
  Color? _ambientTint;
  TrackSortField _sortField = TrackSortField.title;
  bool _sortAscending = true;

  void _toggleColumnSort(TrackSortField field) {
    setState(() {
      if (field == TrackSortField.title) {
        if (_sortField == TrackSortField.title) {
          if (_sortAscending) {
            _sortAscending = false;
          } else {
            _sortField = TrackSortField.artist;
            _sortAscending = true;
          }
        } else if (_sortField == TrackSortField.artist) {
          if (_sortAscending) {
            _sortAscending = false;
          } else {
            _sortField = TrackSortField.title;
            _sortAscending = true;
          }
        } else {
          _sortField = TrackSortField.title;
          _sortAscending = true;
        }
        return;
      }
      if (_sortField == field) {
        _sortAscending = !_sortAscending;
      } else {
        _sortField = field;
        _sortAscending = true;
      }
    });
  }

  List<Track> _sortTracks(List<Track> tracks) {
    final sorted = List<Track>.of(tracks);
    sorted.sort((a, b) {
      final cmp = switch (_sortField) {
        TrackSortField.title => compareLibraryStrings(a.title, b.title),
        TrackSortField.artist =>
          compareLibraryStrings(a.artistsDisplay, b.artistsDisplay),
        TrackSortField.album => compareLibraryStrings(a.album, b.album),
        TrackSortField.genre => compareLibraryStrings(a.genre, b.genre),
        TrackSortField.duration => a.duration.compareTo(b.duration),
      };
      if (cmp == 0) return compareLibraryStrings(a.title, b.title);
      return _sortAscending ? cmp : -cmp;
    });
    return sorted;
  }

  void _playArtist(List<Track> tracks, {required bool shuffle}) {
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

  void _openAlbumFromArtist(AlbumGroup album) {
    ref.read(detailNavigationProvider.notifier).openAlbum(
          album.albumKey,
          enableHeroTransition: true,
        );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final artists = ref.watch(artistGroupsProvider);
    final allAlbums = ref.watch(albumGroupsProvider);
    final targetKey = widget.artistName.trim().toLowerCase();

    ArtistGroup? artist;
    for (final candidate in artists) {
      if (candidate.name.trim().toLowerCase() == targetKey) {
        artist = candidate;
        break;
      }
    }

    if (artist == null) {
      return ColoredBox(
        color: palette.bg,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 48,
                color: palette.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                'Artist not found',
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
                label: const Text('Back to Library'),
              ),
            ],
          ),
        ),
      );
    }

    final resolvedArtist = artist;
    final artistTrackPaths = resolvedArtist.tracks.map((t) => t.path).toSet();
    final primaryAlbums = <AlbumGroup>[];
    final appearsOnAlbums = <AlbumGroup>[];

    for (final album in allAlbums) {
      // Exclude un-albumed standalone tracks ("Unknown Album") from album shelves.
      final normAlbumName = album.albumName.trim().toLowerCase();
      if (normAlbumName.isEmpty || normAlbumName == 'unknown album') continue;

      final isPrimary = album.albumArtists.any(
        (a) => a.trim().toLowerCase() == targetKey,
      );
      if (isPrimary) {
        primaryAlbums.add(album);
      } else if (album.tracks.any((t) => artistTrackPaths.contains(t.path))) {
        appearsOnAlbums.add(album);
      }
    }

    final AlbumGroup? firstAlbum = primaryAlbums.isNotEmpty
        ? primaryAlbums.first
        : (appearsOnAlbums.isNotEmpty ? appearsOnAlbums.first : null);
    final sortedTracks = _sortTracks(resolvedArtist.tracks);
    final sortedPaths = sortedTracks.map((t) => t.path).toList(growable: false);
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

    return DetailPageScaffold(
      routeId: 'artist:$targetKey',
      title: resolvedArtist.name,
      ambientColor: firstAlbum == null
          ? Colors.transparent
          : (_ambientTint ?? palette.accent),
      desktopTopInset: widget.topInset,
      scrollViewKey: const Key('artist_detail_scroll_view'),
      mobileStickyTitleOpacityKey:
          const Key('mobile_artist_sticky_title_opacity'),
      mobileStickyTitleKey: const Key('mobile_artist_sticky_title'),
      isMultiSelectActive: isMultiSelect,
      selectionActionBar: TrackSelectionBar(
        height: isDesktop ? 64 : kToolbarHeight,
        availablePaths: sortedPaths,
      ),
      onBack: widget.onBack,
      enableHeroTransition: widget.enableHeroTransition,
      enableFastScroll: true,
      showFastScrollBubble: true,
      fastScrollItemCount: sortedTracks.length,
      fastScrollSectionKey: _tracksSectionKey,
      fastScrollLabelBuilder: (idx) =>
          fastScrollLabelForTrack(sortedTracks[idx], _sortField),
      desktopStickyActions: [
        DetailPrimaryPillButton(
          key: const Key('desktop_sticky_play_button'),
          icon: Icons.play_arrow_rounded,
          label: 'Play Artist',
          onPressed: sortedTracks.isNotEmpty
              ? () => _playArtist(sortedTracks, shuffle: false)
              : null,
        ),
        DetailSecondaryPillButton(
          key: const Key('desktop_sticky_shuffle_button'),
          icon: Icons.shuffle_rounded,
          label: 'Shuffle',
          onPressed: sortedTracks.isNotEmpty
              ? () => _playArtist(sortedTracks, shuffle: true)
              : null,
        ),
      ],
      largeHeader: ArtistDetailHeader(
        artist: resolvedArtist,
        firstAlbum: firstAlbum,
        albumCount: primaryAlbums.length,
        isDesktop: isDesktop,
        enableHeroTransition: widget.enableHeroTransition,
        onPlayArtist: () => _playArtist(sortedTracks, shuffle: false),
        onShuffleArtist: () => _playArtist(sortedTracks, shuffle: true),
        onAmbientColorResolved: (color) {
          if (_ambientTint != color && mounted) {
            setState(() => _ambientTint = color);
          }
        },
      ),
      bodySliverOrList: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DetailAlbumCollection(
            key: const Key('artist_albums_section'),
            title: 'Albums',
            albums: primaryAlbums,
            isDesktop: isDesktop,
            onAlbumTap: _openAlbumFromArtist,
          ),
          DetailAlbumCollection(
            key: const Key('artist_appears_on_section'),
            title: 'Appears on',
            albums: appearsOnAlbums,
            isDesktop: isDesktop,
            onAlbumTap: _openAlbumFromArtist,
          ),
          ArtistTrackTable(
            key: _tracksSectionKey,
            sortedTracks: sortedTracks,
            isDesktop: isDesktop,
            sortField: _sortField,
            sortAscending: _sortAscending,
            onToggleColumnSort: _toggleColumnSort,
            onApplySort: (field, asc) {
              setState(() {
                _sortField = field;
                _sortAscending = asc;
              });
            },
            onPlayTrack: (track) => _playTrack(track, sortedTracks),
            onOpenTrackAlbum: (track) {
              ref
                  .read(detailNavigationProvider.notifier)
                  .openAlbum(track.albumKey, enableHeroTransition: false);
            },
          ),
        ],
      ),
    );
  }
}
