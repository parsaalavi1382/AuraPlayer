import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';
import '../widgets/album/album_detail_header.dart';
import '../widgets/album/album_track_table.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/common/artist_links_text.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/library/animated_library_view_switcher.dart';
import '../widgets/library/collection_context_menu.dart';
import '../widgets/library/library_grid_card.dart';
import '../widgets/library/library_toolbar.dart';
import '../widgets/library/resizable_table_header.dart';
import '../widgets/metadata/album_metadata_editor_modal.dart';

/// Derived Albums library tab supporting persistent Grid / List view modes,
/// persistent sorting (`Album Name`, `Artist`, `Release Date`, `Duration`),
/// platform-adaptive sort menus with `Apply` draft state, and desktop sortable
/// & draggable-resizable table columns aligned with the far-right View Mode
/// toggle button.
class AlbumsView extends ConsumerStatefulWidget {
  const AlbumsView({super.key});

  @override
  ConsumerState<AlbumsView> createState() => _AlbumsViewState();
}

class _AlbumsViewState extends ConsumerState<AlbumsView> {
  final ScrollController _gridScrollController = ScrollController();
  final ScrollController _listScrollController = ScrollController();
  final GlobalKey _sortButtonKey = GlobalKey();

  double? _dragReleaseDateWidth;
  double? _dragDurationWidth;

  @override
  void dispose() {
    _gridScrollController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  static String _sortFieldLabel(AlbumSortField field) => switch (field) {
    AlbumSortField.title => 'Album Name',
    AlbumSortField.artist => 'Artist',
    AlbumSortField.releaseDate => 'Release Date',
    AlbumSortField.duration => 'Duration',
  };

  static String _formatAlbumDuration(double totalSeconds) {
    final secs = totalSeconds.round().clamp(0, 86400 * 10);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// Opens the dedicated Album Detail page inside `MainShell` with Hero cover flight.
  void _onAlbumTap(AlbumGroup album) {
    ref.read(detailNavigationProvider.notifier).openAlbum(
          album.albumKey,
          originTab: DetailOriginTab.albums,
          enableHeroTransition: true,
        );
  }

  List<String> _orderedAlbumPaths(AlbumGroup album) =>
      sortAlbumTracksNaturally(album.tracks)
          .map((t) => t.path)
          .toList(growable: false);

  Future<void> _showDesktopAlbumMenu(
    BuildContext context,
    AlbumGroup album,
    Offset globalPosition,
  ) async {
    await showDesktopCollectionContextMenu(
      context: context,
      ref: ref,
      globalPosition: globalPosition,
      trackPaths: _orderedAlbumPaths(album),
      editLabel: 'Edit album metadata',
      onEdit: () => showAlbumMetadataEditorModal(context, album: album),
    );
  }

  Future<void> _showMobileAlbumSheet(
    BuildContext context,
    AlbumGroup album,
  ) async {
    await showMobileCollectionActionSheet(
      context: context,
      ref: ref,
      leadingArtwork: ArtworkWidget(
        track: album.representativeArtworkTrack,
        size: 46,
        borderRadius: 8,
      ),
      title: album.albumName,
      subtitle: '${album.albumArtists.join(', ')} • ${album.tracks.length} tracks',
      trackPaths: _orderedAlbumPaths(album),
      editLabel: 'Edit album metadata',
      onEdit: () => showAlbumMetadataEditorModal(context, album: album),
    );
  }

  Widget _buildGridView(AuraPalette palette, List<AlbumGroup> albums) {
    return GridView.builder(
      controller: _gridScrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.76,
      ),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final artTrack = album.representativeArtworkTrack;

        return LibraryGridCard(
          onTap: () => _onAlbumTap(album),
          onSecondaryTapDown: (details) =>
              _showDesktopAlbumMenu(context, album, details.globalPosition),
          onLongPress: () => _showMobileAlbumSheet(context, album),
          artwork: LayoutBuilder(
            builder: (context, box) => Hero(
              tag: albumCoverHeroTag(album.albumKey),
              child: ArtworkWidget(
                track: artTrack,
                size: box.biggest.shortestSide,
                borderRadius: 8,
              ),
            ),
          ),
          subtitleSection: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                album.albumName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              ArtistLinksText(
                artists: album.albumArtists,
                userEdited: album.hasUserEditedMetadata,
                interactive: MediaQuery.sizeOf(context).width >= 700.0,
                trailingSuffix: ' • ${album.tracks.length} tracks',
                style: TextStyle(color: palette.textSecondary, fontSize: 11),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesktopListView(
    AuraPalette palette,
    List<AlbumGroup> albums,
    double albumNameW,
    double releaseDateW,
    double durationW,
  ) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 62,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final artTrack = album.representativeArtworkTrack;
        final releaseText = album.year.trim().isNotEmpty
            ? album.year.trim()
            : '—';

        return GestureDetector(
          onSecondaryTapDown: (details) =>
              _showDesktopAlbumMenu(context, album, details.globalPosition),
          child: InkWell(
            onTap: () => _onAlbumTap(album),
            hoverColor: palette.surfaceHover,
            child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
            child: Row(
              children: [
                SizedBox(
                  width: albumNameW,
                  child: Row(
                    children: [
                      Hero(
                        tag: albumCoverHeroTag(album.albumKey),
                        child: ArtworkWidget(
                          track: artTrack,
                          size: kDesktopTrackThumbnailSize,
                          borderRadius: kDesktopTrackThumbnailRadius,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              album.albumName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w500,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            ArtistLinksText(
                              artists: album.albumArtists,
                              userEdited: album.hasUserEditedMetadata,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: releaseDateW,
                  child: Text(
                    releaseText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: durationW,
                  child: Text(
                    _formatAlbumDuration(album.totalDuration),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                // Matches the 48px trailing toggle slot in the top header row.
                const SizedBox(width: 48),
              ],
            ),
          ),
        ),
        );
      },
    );
  }

  Widget _buildMobileListView(AuraPalette palette, List<AlbumGroup> albums) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 64,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final artTrack = album.representativeArtworkTrack;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onAlbumTap(album),
            onLongPress: () => _showMobileAlbumSheet(context, album),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              child: Row(
                children: [
                  Hero(
                    tag: albumCoverHeroTag(album.albumKey),
                    child: ArtworkWidget(
                      track: artTrack,
                      size: 46,
                      borderRadius: 6,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.albumName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          album.albumArtists.join(', '),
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
                  IconButton(
                    key: Key('mobile_album_more_${album.albumKey}'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: palette.textSecondary,
                    ),
                    tooltip: 'Album options',
                    onPressed: () => _showMobileAlbumSheet(context, album),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final albums = ref.watch(albumGroupsProvider);
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final viewMode = settings.albumViewMode;
    final sortField = settings.albumSortField;
    final sortAscending = settings.albumSortAscending;
    final releaseDateW =
        (_dragReleaseDateWidth ?? settings.albumReleaseDateColWidth).clamp(
          88.0,
          240.0,
        );
    final durationW = (_dragDurationWidth ?? settings.albumDurationColWidth)
        .clamp(64.0, 180.0);
    final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;

    if (albums.isEmpty) {
      return Center(
        child: Text(
          'No albums yet. Select a music folder to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    String? Function(int index)? labelBuilder;
    if (sortField == AlbumSortField.title) {
      labelBuilder = (i) => fastScrollInitial(albums[i].albumName);
    } else if (sortField == AlbumSortField.artist) {
      labelBuilder = (i) =>
          fastScrollInitial(albums[i].albumArtists.join(', '));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const leftPad = 20.0;
        const rightPad = 16.0;
        const toggleSlotW = 48.0;
        const dividerW = 12.0;
        final rawUsableW =
            constraints.maxWidth - leftPad - rightPad - toggleSlotW - dividerW * 2;
        final usableW = rawUsableW > 0 ? rawUsableW : 0.0;

        final maxSideW = (usableW - 140.0).clamp(0.0, usableW);
        final minDur = maxSideW >= 64.0 ? 64.0 : 0.0;
        final minRel = maxSideW >= 152.0 ? 88.0 : 0.0;
        final effReleaseW = releaseDateW.clamp(
          minRel,
          (maxSideW - minDur).clamp(minRel, maxSideW),
        );
        final effDurW = durationW.clamp(
          minDur,
          (maxSideW - effReleaseW).clamp(minDur, maxSideW),
        );
        final albumNameW = (usableW - effReleaseW - effDurW).clamp(
          0.0,
          usableW,
        );

        void resizeAdjacent(int leftIdx, double dx) {
          final next = computeBidirectionalAdjacentResize(
            currentWidths: [albumNameW, effReleaseW, effDurW],
            minWidths: const [140.0, 88.0, 64.0],
            maxWidths: const [double.infinity, 240.0, 180.0],
            leftIndex: leftIdx,
            deltaX: dx,
          );
          if (next == null) return;
          setState(() {
            _dragReleaseDateWidth = next[1];
            _dragDurationWidth = next[2];
          });
        }

        void commitColumnWidths() {
          final rd = _dragReleaseDateWidth ?? effReleaseW;
          final dur = _dragDurationWidth ?? effDurW;
          _dragReleaseDateWidth = null;
          _dragDurationWidth = null;
          notifier.setAlbumColumnWidths(rd, dur);
        }

        return Column(
          children: [
            LibraryControlBar<AlbumSortField>(
              isDesktop: isDesktop,
              isGrid: viewMode == AlbumViewMode.grid,
              sortAnchorKey: _sortButtonKey,
              sortFields: AlbumSortField.values,
              sortLabelBuilder: _sortFieldLabel,
              activeSortField: sortField,
              sortAscending: sortAscending,
              onApplySort: notifier.setAlbumSort,
              viewToggleKey: const Key('albums_view_mode_toggle'),
              onToggleViewMode: notifier.toggleAlbumViewMode,
              onResizeAdjacent: resizeAdjacent,
              onResizeEnd: commitColumnWidths,
              desktopColumns: [
                ResizableTableColumn(
                  dividerKey: const Key('albums_divider_title_release'),
                  label: sortField == AlbumSortField.artist
                      ? 'Artist'
                      : 'Album Name',
                  width: albumNameW,
                  isActive:
                      sortField == AlbumSortField.title ||
                      sortField == AlbumSortField.artist,
                  ascending: sortAscending,
                  onTap: () =>
                      notifier.toggleAlbumColumnSort(AlbumSortField.title),
                ),
                ResizableTableColumn(
                  dividerKey: const Key('albums_divider_release_duration'),
                  label: 'Release Date',
                  width: effReleaseW,
                  isActive: sortField == AlbumSortField.releaseDate,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleAlbumColumnSort(
                    AlbumSortField.releaseDate,
                  ),
                ),
                ResizableTableColumn(
                  label: 'Duration',
                  width: effDurW,
                  isActive: sortField == AlbumSortField.duration,
                  ascending: sortAscending,
                  onTap: () =>
                      notifier.toggleAlbumColumnSort(AlbumSortField.duration),
                ),
              ],
            ),
            Expanded(
              child: AnimatedLibraryViewSwitcher(
                isGridView: viewMode == AlbumViewMode.grid,
                child: viewMode == AlbumViewMode.grid
                    ? AuraFastScrollBar(
                        controller: _gridScrollController,
                        itemCount: albums.length,
                        labelBuilder: labelBuilder,
                        child: _buildGridView(palette, albums),
                      )
                    : AuraFastScrollBar(
                        controller: _listScrollController,
                        itemCount: albums.length,
                        labelBuilder: labelBuilder,
                        child: isDesktop
                            ? _buildDesktopListView(
                                palette,
                                albums,
                                albumNameW,
                                effReleaseW,
                                effDurW,
                              )
                            : _buildMobileListView(palette, albums),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
