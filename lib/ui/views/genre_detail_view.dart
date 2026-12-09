import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/detail/detail_action_pills.dart';
import '../widgets/detail/detail_page_scaffold.dart';
import '../widgets/detail/entity_track_section.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/genre/genre_detail_header.dart';
import '../widgets/selection_action_bar.dart';

/// Dedicated, modular Genre Detail page built on `DetailPageScaffold`:
/// - Circular genre collage/generated artwork (`EntityHeroArtwork`) +
///   conditional ambient gradient from the first track with cover art
/// - Track-only summary metadata (`<N> Tracks • Total: <MM:SS>`) & compact
///   `Play Genre` / `Shuffle` pills
/// - Only the shared sortable/resizable [EntityTrackSection] below the header,
///   with a sort-aware `Tracks`-anchored `AuraFastScrollBar`.
class GenreDetailView extends ConsumerStatefulWidget {
  final String genreName;
  final double topInset;
  final bool enableHeroTransition;
  final VoidCallback onBack;

  const GenreDetailView({
    super.key,
    required this.genreName,
    this.topInset = 0.0,
    this.enableHeroTransition = false,
    required this.onBack,
  });

  @override
  ConsumerState<GenreDetailView> createState() => _GenreDetailViewState();
}

class _GenreDetailViewState extends ConsumerState<GenreDetailView> {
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

  void _playGenre(List<Track> tracks, {required bool shuffle}) {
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

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final targetKey = widget.genreName.trim().toLowerCase();
    final genre = ref.watch(genreGroupByKeyProvider(targetKey));

    if (genre == null) {
      return ColoredBox(
        color: palette.bg,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.category_outlined,
                size: 48,
                color: palette.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                'Genre not found',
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

    final resolvedGenre = genre;
    final collageTracks = resolvedGenre.collageArtworkTracks;
    final Track? firstArtworkTrack =
        collageTracks.isNotEmpty ? collageTracks.first : null;
    final sortedResult = ref.watch(
      sortedGenreTracksProvider((
        entityKey: targetKey,
        sortField: _sortField,
        sortAscending: _sortAscending,
      )),
    );
    final sortedTracks = sortedResult.tracks;
    final sortedPaths = sortedResult.paths;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

    return DetailPageScaffold(
      routeId: 'genre:$targetKey',
      title: resolvedGenre.name,
      ambientColor: firstArtworkTrack == null
          ? Colors.transparent
          : (_ambientTint ?? palette.accent),
      desktopTopInset: widget.topInset,
      scrollViewKey: const Key('genre_detail_scroll_view'),
      mobileStickyTitleOpacityKey:
          const Key('mobile_genre_sticky_title_opacity'),
      mobileStickyTitleKey: const Key('mobile_genre_sticky_title'),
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
          label: 'Play Genre',
          onPressed: sortedTracks.isNotEmpty
              ? () => _playGenre(sortedTracks, shuffle: false)
              : null,
        ),
        DetailSecondaryPillButton(
          key: const Key('desktop_sticky_shuffle_button'),
          icon: Icons.shuffle_rounded,
          label: 'Shuffle',
          onPressed: sortedTracks.isNotEmpty
              ? () => _playGenre(sortedTracks, shuffle: true)
              : null,
        ),
      ],
      largeHeader: GenreDetailHeader(
        genre: resolvedGenre,
        firstArtworkTrack: firstArtworkTrack,
        isDesktop: isDesktop,
        enableHeroTransition: widget.enableHeroTransition,
        onPlayGenre: () => _playGenre(sortedTracks, shuffle: false),
        onShuffleGenre: () => _playGenre(sortedTracks, shuffle: true),
        onAmbientColorResolved: (color) {
          if (_ambientTint != color && mounted) {
            setState(() => _ambientTint = color);
          }
        },
      ),
      bodyIsSliver: true,
      bodySliverOrList: EntityTrackSection(
        sectionHeaderKey: _tracksSectionKey,
        sortedTracks: sortedTracks,
        sortedPaths: sortedPaths,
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
    );
  }
}
