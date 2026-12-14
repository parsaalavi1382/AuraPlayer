import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/detail/entity_hero_artwork.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/library/animated_library_view_switcher.dart';
import '../widgets/library/collection_context_menu.dart';
import '../widgets/library/library_grid_card.dart';
import '../widgets/library/library_toolbar.dart';
import '../widgets/library/resizable_table_header.dart';

/// Circular multi-album genre avatar collage:
/// - `N == 0`: capitalized first letter of the genre's name centered in a circle.
/// - `N == 1`: single album cover filling the entire circle.
/// - `N == 2` or `3`: vertical 2-half split (left: 1st added, right: 2nd added).
/// - `N >= 4`: 2x2 quadrant grid (TL: 1st, TR: 2nd, BL: 3rd, BR: 4th).
class GenreAvatarCollage extends StatelessWidget {
  final GenreGroup genre;
  final double size;

  const GenreAvatarCollage({
    super.key,
    required this.genre,
    required this.size,
  });

  Widget _buildCroppedTile(Track track, double tileWidth, double tileHeight) {
    final artSize = tileWidth > tileHeight ? tileWidth : tileHeight;
    return SizedBox(
      width: tileWidth,
      height: tileHeight,
      child: ClipRect(
        child: OverflowBox(
          minWidth: artSize,
          maxWidth: artSize,
          minHeight: artSize,
          maxHeight: artSize,
          child: ArtworkWidget(
            track: track,
            size: artSize,
            borderRadius: 0,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final covers = genre.collageArtworkTracks;
    final count = covers.length;

    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.biggest.shortestSide.isFinite &&
                    constraints.biggest.shortestSide > 0
                ? constraints.biggest.shortestSide
                : size;
            if (count == 0) {
              final trimmed = genre.name.trim();
              final initial = trimmed.isNotEmpty
                  ? trimmed.characters.first.toUpperCase()
                  : '?';
              return EntityGeneratedFallback(
                backgroundColor: palette.surfaceSelected,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    palette.accent.withValues(alpha: 0.24),
                    palette.surfaceSelected,
                  ],
                ),
                child: Text(
                  initial,
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 64,
                    height: 1.0,
                  ),
                ),
              );
            }
            if (count == 1) {
              return ArtworkWidget(
                track: covers[0],
                size: side,
                borderRadius: 0,
              );
            }
            if (count == 2 || count == 3) {
              final halfW = side / 2.0;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildCroppedTile(covers[0], halfW, side),
                  _buildCroppedTile(covers[1], halfW, side),
                ],
              );
            }
            final half = side / 2.0;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildCroppedTile(covers[0], half, half),
                    _buildCroppedTile(covers[1], half, half),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildCroppedTile(covers[2], half, half),
                    _buildCroppedTile(covers[3], half, half),
                  ],
                ),
              ],
            );
          },
        ),
      ),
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

  static String _formatGenreDuration(double totalSeconds) {
    final secs = totalSeconds.round().clamp(0, 86400 * 10);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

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
                      _formatGenreDuration(genre.totalDuration),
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
        const leftPad = 20.0;
        const rightPad = 16.0;
        const toggleSlotW = 48.0;
        const dividerW = 12.0;
        final rawUsableW =
            constraints.maxWidth - leftPad - rightPad - toggleSlotW - dividerW * 2;
        final usableW = rawUsableW > 0 ? rawUsableW : 0.0;

        final maxSideW = (usableW - 140.0).clamp(0.0, usableW);
        final minDur = maxSideW >= 64.0 ? 64.0 : 0.0;
        final minCount = maxSideW >= 152.0 ? 88.0 : 0.0;
        final effTrackCountW = trackCountW.clamp(
          minCount,
          (maxSideW - minDur).clamp(minCount, maxSideW),
        );
        final effDurW = durationW.clamp(
          minDur,
          (maxSideW - effTrackCountW).clamp(minDur, maxSideW),
        );
        final genreNameW =
            (usableW - effTrackCountW - effDurW).clamp(0.0, usableW);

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
