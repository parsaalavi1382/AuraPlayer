import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/track.dart';
import '../shell/main_shell.dart';
import '../theme/aura_theme.dart';
import '../widgets/album/album_detail_header.dart';
import '../widgets/album/album_track_table.dart';
import '../widgets/detail/detail_page_scaffold.dart';
import '../widgets/metadata/album_metadata_editor_modal.dart';
import '../widgets/selection_action_bar.dart';

/// Dedicated, modular Album Detail page powered by `DetailPageScaffold`:
/// - Ambient cover-tinted header, natural multi-disc track grouping, and
///   Play / Shuffle / Edit pill actions
/// - Reuses `DetailPageScaffold` for Desktop & Mobile sticky scroll headers,
///   pinned Desktop `# | TITLE | GENRE | DURATION` columns, and multi-select
///   top bar replacement.
class AlbumDetailView extends ConsumerStatefulWidget {
  final String albumKey;
  final double topInset;
  final bool showInlineBreadcrumb;
  final bool enableHeroTransition;
  final bool skipEntranceAnimation;
  final VoidCallback onBack;
  final VoidCallback onNavigateToAlbums;

  const AlbumDetailView({
    super.key,
    required this.albumKey,
    this.topInset = 0.0,
    this.showInlineBreadcrumb = false,
    this.enableHeroTransition = false,
    this.skipEntranceAnimation = false,
    required this.onBack,
    required this.onNavigateToAlbums,
  });

  @override
  ConsumerState<AlbumDetailView> createState() => _AlbumDetailViewState();
}

class _AlbumDetailViewState extends ConsumerState<AlbumDetailView> {
  late String _activeAlbumKey = widget.albumKey;
  Color? _ambientTint;
  double _genreWidth = 150.0;
  double _durationWidth = 86.0;

  @override
  void didUpdateWidget(covariant AlbumDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumKey != widget.albumKey) {
      _activeAlbumKey = widget.albumKey;
    }
  }

  void _playAlbum(List<Track> sortedTracks, {required bool shuffle}) {
    final paths = sortedTracks.map((t) => t.path).toList(growable: false);
    if (paths.isEmpty) return;
    ref.read(playbackControllerProvider).playAll(paths, shuffle: shuffle);
  }

  void _playTrack(Track track, List<Track> sortedTracks) {
    if (track.fileMissing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This audio file is missing on disk.'),
        ),
      );
      return;
    }
    final playback = ref.read(playbackStateProvider);
    final paths = sortedTracks.map((t) => t.path).toList(growable: false);
    ref.read(playbackControllerProvider).playAll(
          paths,
          shuffle: playback.shuffle,
          startTrackPath: track.path,
        );
  }

  Future<void> _openEditAlbumModal(
    BuildContext context,
    AlbumGroup album,
  ) async {
    final nextKey = await showAlbumMetadataEditorModal(context, album: album);
    if (nextKey != null && nextKey != _activeAlbumKey && mounted) {
      ref
          .read(detailNavigationProvider.notifier)
          .updateAlbumKey(_activeAlbumKey, nextKey);
      setState(() {
        _activeAlbumKey = nextKey;
        _ambientTint = null;
      });
    }
  }

  void _onArtistTap(BuildContext context, String artistName) {
    ref.read(detailNavigationProvider.notifier).openArtist(
          artistName,
          enableHeroTransition: false,
        );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final album = ref.watch(albumGroupByKeyProvider(_activeAlbumKey));

    if (album == null) {
      return ColoredBox(
        color: palette.bg,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.album_outlined,
                size: 48,
                color: palette.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                'Album not found',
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

    final resolvedAlbum = album;
    final sortedTracks = sortAlbumTracksNaturally(resolvedAlbum.tracks);
    final sortedPaths = sortedTracks.map((t) => t.path).toList(growable: false);
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

    return DetailPageScaffold(
      routeId: 'album:${resolvedAlbum.albumKey}',
      title: resolvedAlbum.albumName,
      ambientColor: _ambientTint ?? palette.accent,
      desktopTopInset: widget.topInset,
      scrollViewKey: const Key('album_detail_scroll_view'),
      mobileStickyTitleOpacityKey:
          const Key('mobile_album_sticky_title_opacity'),
      mobileStickyTitleKey: const Key('mobile_album_sticky_title'),
      isMultiSelectActive: isMultiSelect,
      selectionActionBar: TrackSelectionBar(
        height: isDesktop ? 64 : kToolbarHeight,
        availablePaths: sortedPaths,
      ),
      onBack: widget.onBack,
      enableHeroTransition: widget.enableHeroTransition,
      enableFastScroll: true,
      showFastScrollBubble: false,
      fastScrollItemCount: sortedTracks.length,
      desktopStickyActions: [
        AlbumPlayPillButton(
          key: const Key('desktop_sticky_play_button'),
          compact: true,
          onPressed: sortedTracks.isNotEmpty
              ? () => _playAlbum(sortedTracks, shuffle: false)
              : null,
        ),
        AlbumShufflePillButton(
          key: const Key('desktop_sticky_shuffle_button'),
          compact: true,
          onPressed: sortedTracks.isNotEmpty
              ? () => _playAlbum(sortedTracks, shuffle: true)
              : null,
        ),
      ],
      largeHeader: AlbumDetailHeader(
        album: resolvedAlbum,
        isDesktop: isDesktop,
        topInset: 0.0,
        showInlineBreadcrumb: false,
        enableHeroTransition: widget.enableHeroTransition,
        onBack: widget.onBack,
        onBreadcrumbAlbumsTap: widget.onNavigateToAlbums,
        onPlayAlbum: () => _playAlbum(sortedTracks, shuffle: false),
        onShuffleAlbum: () => _playAlbum(sortedTracks, shuffle: true),
        onEditAlbum: () => _openEditAlbumModal(context, resolvedAlbum),
        onArtistTap: (name) => _onArtistTap(context, name),
        onDominantColorResolved: (color) {
          if (_ambientTint != color && mounted) {
            setState(() => _ambientTint = color);
          }
        },
      ),
      stickyTableHeader: sortedTracks.isNotEmpty
          ? DesktopAlbumTableHeaderBar(
              genreWidth: _genreWidth,
              durationWidth: _durationWidth,
              onColumnsResized: (g, d) {
                setState(() {
                  _genreWidth = g;
                  _durationWidth = d;
                });
              },
            )
          : null,
      bodyIsSliver: true,
      bodySliverOrList: AlbumTrackTable(
        sortedTracks: sortedTracks,
        isDesktop: isDesktop,
        showHeader: false,
        genreWidth: _genreWidth,
        durationWidth: _durationWidth,
        onPlayTrack: (track) => _playTrack(track, sortedTracks),
      ),
    );
  }
}
