import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';
import '../widgets/detail/entity_hero_artwork.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/library/animated_library_view_switcher.dart';
import '../widgets/library/circular_collection_collage.dart';
import '../widgets/library/collection_context_menu.dart';
import '../widgets/library/library_grid_card.dart';
import '../widgets/library/library_toolbar.dart';
import '../widgets/library/resizable_table_header.dart';
import '../widgets/metadata/artist_cover_editor_modal.dart';

/// Circular multi-album artist avatar collage (thin wrapper over
/// [CircularCollectionCollage]).
class ArtistAvatarCollage extends StatelessWidget {
  final ArtistGroup artist;
  final double size;
  final bool ignoreCustomCover;

  const ArtistAvatarCollage({
    super.key,
    required this.artist,
    required this.size,
    this.ignoreCustomCover = false,
  });

  @override
  Widget build(BuildContext context) {
    final customPath = ignoreCustomCover ? null : artist.customCoverPath;
    return CircularCollectionCollage(
      fallbackName: artist.name,
      covers: artist.collageArtworkTracks,
      size: size,
      customCoverPath: customPath,
      customCoverKey: customPath != null
          ? ValueKey('artist_custom_cover_$customPath')
          : null,
    );
  }
}

/// Derived Artists library tab supporting circular multi-album collage avatars,
/// persistent Grid / List view modes, persistent sorting (`Artist Name`,
/// `Track Count`, `Duration`), platform-adaptive sort menus with `Apply` draft
/// state, and desktop sortable & resizable columns aligned with the far-right
/// View Mode toggle button.
class ArtistsView extends ConsumerStatefulWidget {
  const ArtistsView({super.key});

  @override
  ConsumerState<ArtistsView> createState() => _ArtistsViewState();
}

class _ArtistsViewState extends ConsumerState<ArtistsView> {
  final ScrollController _gridScrollController = ScrollController();
  final ScrollController _listScrollController = ScrollController();
  final GlobalKey _sortButtonKey = GlobalKey();

  double? _dragTrackCountWidth;
  double? _dragDurationWidth;

  @override
  void dispose() {
    _gridScrollController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  static String _sortFieldLabel(ArtistSortField field) => switch (field) {
        ArtistSortField.name => 'Artist Name',
        ArtistSortField.trackCount => 'Track Count',
        ArtistSortField.duration => 'Duration',
      };

  /// Opens `ArtistDetailView` inside `MainShell` with circular avatar Hero flight.
  void _onArtistTap(ArtistGroup artist) {
    ref.read(detailNavigationProvider.notifier).openArtist(
          artist.name,
          originTab: DetailOriginTab.artists,
          enableHeroTransition: true,
        );
  }

  Future<void> _showDesktopArtistMenu(
    BuildContext context,
    ArtistGroup artist,
    Offset globalPosition,
  ) async {
    final paths = artist.tracks.map((t) => t.path).toList(growable: false);
    await showDesktopCollectionContextMenu(
      context: context,
      ref: ref,
      globalPosition: globalPosition,
      trackPaths: paths,
      editLabel: 'Edit artist cover',
      editIcon: Icons.photo_camera_outlined,
      onEdit: () => showArtistCoverEditorModal(context, artist: artist),
    );
  }

  Future<void> _showMobileArtistSheet(
    BuildContext context,
    ArtistGroup artist,
  ) async {
    final paths = artist.tracks.map((t) => t.path).toList(growable: false);
    await showMobileCollectionActionSheet(
      context: context,
      ref: ref,
      leadingArtwork: ArtistAvatarCollage(artist: artist, size: 46),
      title: artist.name,
      subtitle: '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
      trackPaths: paths,
      editLabel: 'Edit artist cover',
      editIcon: Icons.photo_camera_outlined,
      onEdit: () => showArtistCoverEditorModal(context, artist: artist),
    );
  }

  Widget _buildGridView(AuraPalette palette, List<ArtistGroup> artists) {
    return GridView.builder(
      controller: _gridScrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.78,
      ),
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return LibraryGridCard(
          padding: const EdgeInsets.all(12),
          onTap: () => _onArtistTap(artist),
          onSecondaryTapDown: (details) =>
              _showDesktopArtistMenu(context, artist, details.globalPosition),
          onLongPress: () => _showMobileArtistSheet(context, artist),
          artwork: LayoutBuilder(
            builder: (context, box) {
              final side = box.biggest.shortestSide;
              return EntityHeroArtwork(
                entityType: EntityHeroType.artist,
                entityId: artist.name,
                size: side,
                shape: BoxShape.circle,
                child: ArtistAvatarCollage(
                  artist: artist,
                  size: side,
                ),
              );
            },
          ),
          subtitleSection: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                artist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesktopListView(
    AuraPalette palette,
    List<ArtistGroup> artists,
    double artistNameW,
    double trackCountW,
    double durationW,
  ) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 62,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return GestureDetector(
          onSecondaryTapDown: (details) =>
              _showDesktopArtistMenu(context, artist, details.globalPosition),
          child: InkWell(
            onTap: () => _onArtistTap(artist),
            hoverColor: palette.surfaceHover,
            child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
            child: Row(
              children: [
                SizedBox(
                  width: artistNameW,
                  child: Row(
                    children: [
                      EntityHeroArtwork(
                        entityType: EntityHeroType.artist,
                        entityId: artist.name,
                        size: 42,
                        shape: BoxShape.circle,
                        child: ArtistAvatarCollage(artist: artist, size: 42),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w500,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: trackCountW,
                  child: Text(
                    '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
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
                    formatCollectionDuration(artist.totalDuration),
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

  Widget _buildMobileListView(AuraPalette palette, List<ArtistGroup> artists) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 64,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onArtistTap(artist),
            onLongPress: () => _showMobileArtistSheet(context, artist),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              child: Row(
                children: [
                  EntityHeroArtwork(
                    entityType: EntityHeroType.artist,
                    entityId: artist.name,
                    size: 46,
                    shape: BoxShape.circle,
                    child: ArtistAvatarCollage(artist: artist, size: 46),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artist.name,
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
                          '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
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
                    key: Key('mobile_artist_more_${artist.name.toLowerCase()}'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: palette.textSecondary,
                    ),
                    tooltip: 'Artist options',
                    onPressed: () => _showMobileArtistSheet(context, artist),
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
    final artists = ref.watch(artistGroupsProvider);
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final viewMode = settings.artistViewMode;
    final sortField = settings.artistSortField;
    final sortAscending = settings.artistSortAscending;
    final trackCountW =
        (_dragTrackCountWidth ?? settings.artistTrackCountColWidth)
            .clamp(88.0, 240.0);
    final durationW =
        (_dragDurationWidth ?? settings.artistDurationColWidth)
            .clamp(64.0, 180.0);
    final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;

    if (artists.isEmpty) {
      return Center(
        child: Text(
          'No artists yet. Select a music folder to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    final String? Function(int index)? labelBuilder =
        sortField == ArtistSortField.name
            ? (i) => fastScrollInitial(artists[i].name)
            : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = computeThreeColumnCollectionWidths(
          maxWidth: constraints.maxWidth,
          desiredMiddleW: trackCountW,
          desiredDurationW: durationW,
        );
        final artistNameW = cols.primaryW;
        final effTrackCountW = cols.middleW;
        final effDurW = cols.durationW;

        void resizeAdjacent(int leftIdx, double dx) {
          final next = computeBidirectionalAdjacentResize(
            currentWidths: [artistNameW, effTrackCountW, effDurW],
            minWidths: const [140.0, 88.0, 64.0],
            maxWidths: const [double.infinity, 240.0, 180.0],
            leftIndex: leftIdx,
            deltaX: dx,
          );
          if (next == null) return;
          setState(() {
            _dragTrackCountWidth = next[1];
            _dragDurationWidth = next[2];
          });
        }

        void commitColumnWidths() {
          final tc = _dragTrackCountWidth ?? effTrackCountW;
          final dur = _dragDurationWidth ?? effDurW;
          _dragTrackCountWidth = null;
          _dragDurationWidth = null;
          notifier.setArtistColumnWidths(tc, dur);
        }

        return Column(
          children: [
            LibraryControlBar<ArtistSortField>(
              isDesktop: isDesktop,
              isGrid: viewMode == ArtistViewMode.grid,
              sortAnchorKey: _sortButtonKey,
              sortFields: ArtistSortField.values,
              sortLabelBuilder: _sortFieldLabel,
              activeSortField: sortField,
              sortAscending: sortAscending,
              onApplySort: notifier.setArtistSort,
              viewToggleKey: const Key('artists_view_mode_toggle'),
              onToggleViewMode: notifier.toggleArtistViewMode,
              onResizeAdjacent: resizeAdjacent,
              onResizeEnd: commitColumnWidths,
              desktopColumns: [
                ResizableTableColumn(
                  dividerKey: const Key('artists_divider_name_count'),
                  label: 'Artist Name',
                  width: artistNameW,
                  isActive: sortField == ArtistSortField.name,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleArtistColumnSort(
                    ArtistSortField.name,
                  ),
                ),
                ResizableTableColumn(
                  dividerKey: const Key('artists_divider_count_duration'),
                  label: 'Track Count',
                  width: effTrackCountW,
                  isActive: sortField == ArtistSortField.trackCount,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleArtistColumnSort(
                    ArtistSortField.trackCount,
                  ),
                ),
                ResizableTableColumn(
                  label: 'Duration',
                  width: effDurW,
                  isActive: sortField == ArtistSortField.duration,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleArtistColumnSort(
                    ArtistSortField.duration,
                  ),
                ),
              ],
            ),
            Expanded(
              child: AnimatedLibraryViewSwitcher(
                isGridView: viewMode == ArtistViewMode.grid,
                child: viewMode == ArtistViewMode.grid
                    ? AuraFastScrollBar(
                        controller: _gridScrollController,
                        itemCount: artists.length,
                        labelBuilder: labelBuilder,
                        child: _buildGridView(palette, artists),
                      )
                    : AuraFastScrollBar(
                        controller: _listScrollController,
                        itemCount: artists.length,
                        labelBuilder: labelBuilder,
                        child: isDesktop
                            ? _buildDesktopListView(
                                palette,
                                artists,
                                artistNameW,
                                effTrackCountW,
                                effDurW,
                              )
                            : _buildMobileListView(palette, artists),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
