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

/// Circular multi-album genre avatar collage (thin wrapper over
/// [CircularCollectionCollage]).
class GenreAvatarCollage extends StatelessWidget {
  final GenreGroup genre;
  final double size;

  const GenreAvatarCollage({
    super.key,
    required this.genre,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return CircularCollectionCollage(
      fallbackName: genre.name,
      covers: genre.collageArtworkTracks,
      size: size,
    );
  }
}

/// Derived Genres library tab supporting circular multi-album collage avatars,
/// persistent Grid / List view modes, persistent sorting (`Genre`,
/// `Track Count`, `Duration`), platform-adaptive sort menus with `Apply` draft
/// state, and desktop sortable & resizable columns aligned with the far-right
/// View Mode toggle button.
class GenresView extends ConsumerStatefulWidget {
  const GenresView({super.key});

  @override
  ConsumerState<GenresView> createState() => _GenresViewState();
}

class _GenresViewState extends ConsumerState<GenresView> {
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

  static String _sortFieldLabel(GenreSortField field) => switch (field) {
        GenreSortField.name => 'Genre',
        GenreSortField.trackCount => 'Track Count',
        GenreSortField.duration => 'Duration',
      };

  /// Opens `GenreDetailView` inside `MainShell` with circular Hero flight.
  void _onGenreTap(GenreGroup genre) {
    ref.read(detailNavigationProvider.notifier).openGenre(
          genre.name,
          originTab: DetailOriginTab.genres,
          enableHeroTransition: true,
        );
  }

  Future<void> _showDesktopGenreMenu(
    BuildContext context,
    GenreGroup genre,
    Offset globalPosition,
  ) async {
    final paths = genre.tracks.map((t) => t.path).toList(growable: false);
    await showDesktopCollectionContextMenu(
      context: context,
      ref: ref,
      globalPosition: globalPosition,
      trackPaths: paths,
    );
  }

  Future<void> _showMobileGenreSheet(
    BuildContext context,
    GenreGroup genre,
  ) async {
    final paths = genre.tracks.map((t) => t.path).toList(growable: false);
    await showMobileCollectionActionSheet(
      context: context,
      ref: ref,
      leadingArtwork: GenreAvatarCollage(genre: genre, size: 46),
      title: genre.name,
      subtitle: '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
      trackPaths: paths,
    );
  }

  Widget _buildGridView(AuraPalette palette, List<GenreGroup> genres) {
    return GridView.builder(
      controller: _gridScrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.78,
      ),
      itemCount: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        return LibraryGridCard(
          padding: const EdgeInsets.all(12),
          onTap: () => _onGenreTap(genre),
          onSecondaryTapDown: (details) =>
              _showDesktopGenreMenu(context, genre, details.globalPosition),
          onLongPress: () => _showMobileGenreSheet(context, genre),
          artwork: LayoutBuilder(
            builder: (context, box) {
              final side = box.biggest.shortestSide;
              return EntityHeroArtwork(
                entityType: EntityHeroType.genre,
                entityId: genre.name,
                size: side,
                shape: BoxShape.circle,
                child: GenreAvatarCollage(
                  genre: genre,
                  size: side,
                ),
              );
            },
          ),
          subtitleSection: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                genre.name,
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
                '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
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
    List<GenreGroup> genres,
    double genreNameW,
    double trackCountW,
    double durationW,
  ) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 62,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        return GestureDetector(
          onSecondaryTapDown: (details) =>
              _showDesktopGenreMenu(context, genre, details.globalPosition),
          child: InkWell(
            onTap: () => _onGenreTap(genre),
            hoverColor: palette.surfaceHover,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
              child: Row(
                children: [
                  SizedBox(
                    width: genreNameW,
                    child: Row(
                      children: [
                        EntityHeroArtwork(
                          entityType: EntityHeroType.genre,
                          entityId: genre.name,
                          size: 42,
                          shape: BoxShape.circle,
                          child: GenreAvatarCollage(genre: genre, size: 42),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            genre.name,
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
                      '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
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
                      formatCollectionDuration(genre.totalDuration),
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

  Widget _buildMobileListView(AuraPalette palette, List<GenreGroup> genres) {
    return ListView.builder(
      controller: _listScrollController,
      itemExtent: 64,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onGenreTap(genre),
            onLongPress: () => _showMobileGenreSheet(context, genre),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              child: Row(
                children: [
                  EntityHeroArtwork(
                    entityType: EntityHeroType.genre,
                    entityId: genre.name,
                    size: 46,
                    shape: BoxShape.circle,
                    child: GenreAvatarCollage(genre: genre, size: 46),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          genre.name,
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
                          '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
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
                    key: Key('mobile_genre_more_${genre.name.toLowerCase()}'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: palette.textSecondary,
                    ),
                    tooltip: 'Genre options',
                    onPressed: () => _showMobileGenreSheet(context, genre),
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
    final genres = ref.watch(genreGroupsProvider);
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final viewMode = settings.genreViewMode;
    final sortField = settings.genreSortField;
    final sortAscending = settings.genreSortAscending;
    final trackCountW =
        (_dragTrackCountWidth ?? settings.genreTrackCountColWidth)
            .clamp(88.0, 240.0);
    final durationW =
        (_dragDurationWidth ?? settings.genreDurationColWidth)
            .clamp(64.0, 180.0);
    final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;

    if (genres.isEmpty) {
      return Center(
        child: Text(
          'No genres yet. Select a music folder in Settings to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    final String? Function(int index)? labelBuilder =
        sortField == GenreSortField.name
            ? (i) => fastScrollInitial(genres[i].name)
            : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = computeThreeColumnCollectionWidths(
          maxWidth: constraints.maxWidth,
          desiredMiddleW: trackCountW,
          desiredDurationW: durationW,
        );
        final genreNameW = cols.primaryW;
        final effTrackCountW = cols.middleW;
        final effDurW = cols.durationW;

        void resizeAdjacent(int leftIdx, double dx) {
          final next = computeBidirectionalAdjacentResize(
            currentWidths: [genreNameW, effTrackCountW, effDurW],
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
          notifier.setGenreColumnWidths(tc, dur);
        }

        return Column(
          children: [
            LibraryControlBar<GenreSortField>(
              isDesktop: isDesktop,
              isGrid: viewMode == GenreViewMode.grid,
              sortAnchorKey: _sortButtonKey,
              sortFields: GenreSortField.values,
              sortLabelBuilder: _sortFieldLabel,
              activeSortField: sortField,
              sortAscending: sortAscending,
              onApplySort: notifier.setGenreSort,
              viewToggleKey: const Key('genres_view_mode_toggle'),
              onToggleViewMode: notifier.toggleGenreViewMode,
              onResizeAdjacent: resizeAdjacent,
              onResizeEnd: commitColumnWidths,
              desktopColumns: [
                ResizableTableColumn(
                  dividerKey: const Key('genres_divider_name_count'),
                  label: 'Genre',
                  width: genreNameW,
                  isActive: sortField == GenreSortField.name,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleGenreColumnSort(
                    GenreSortField.name,
                  ),
                ),
                ResizableTableColumn(
                  dividerKey: const Key('genres_divider_count_duration'),
                  label: 'Track Count',
                  width: effTrackCountW,
                  isActive: sortField == GenreSortField.trackCount,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleGenreColumnSort(
                    GenreSortField.trackCount,
                  ),
                ),
                ResizableTableColumn(
                  label: 'Duration',
                  width: effDurW,
                  isActive: sortField == GenreSortField.duration,
                  ascending: sortAscending,
                  onTap: () => notifier.toggleGenreColumnSort(
                    GenreSortField.duration,
                  ),
                ),
              ],
            ),
            Expanded(
              child: AnimatedLibraryViewSwitcher(
                isGridView: viewMode == GenreViewMode.grid,
                child: viewMode == GenreViewMode.grid
                    ? AuraFastScrollBar(
                        controller: _gridScrollController,
                        itemCount: genres.length,
                        labelBuilder: labelBuilder,
                        child: _buildGridView(palette, genres),
                      )
                    : AuraFastScrollBar(
                        controller: _listScrollController,
                        itemCount: genres.length,
                        labelBuilder: labelBuilder,
                        child: isDesktop
                            ? _buildDesktopListView(
                                palette,
                                genres,
                                genreNameW,
                                effTrackCountW,
                                effDurW,
                              )
                            : _buildMobileListView(palette, genres),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
