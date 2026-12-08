import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/sort_menu_panel.dart';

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

    Widget inner;
    if (count == 0) {
      final trimmed = genre.name.trim();
      final initial =
          trimmed.isNotEmpty ? trimmed.characters.first.toUpperCase() : '?';
      inner = Container(
        width: size,
        height: size,
        color: palette.surfaceSelected,
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            color: palette.accent,
            fontWeight: FontWeight.w700,
            fontSize: (size * 0.42).clamp(16.0, 52.0),
          ),
        ),
      );
    } else if (count == 1) {
      inner = ArtworkWidget(
        track: covers[0],
        size: size,
        borderRadius: 0,
      );
    } else if (count == 2 || count == 3) {
      final halfW = size / 2.0;
      inner = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCroppedTile(covers[0], halfW, size),
          _buildCroppedTile(covers[1], halfW, size),
        ],
      );
    } else {
      final half = size / 2.0;
      inner = Column(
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
    }

    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(child: inner),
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
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _sortButtonKey = GlobalKey();

  double? _dragTrackCountWidth;
  double? _dragDurationWidth;

  @override
  void dispose() {
    _scrollController.dispose();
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

  /// Temporary genre click action: directly plays all tracks belonging to this
  /// genre in order. Kept isolated so it can be replaced with Genre Detail
  /// navigation later.
  void _onGenreTap(GenreGroup genre) {
    final paths = genre.tracks.map((t) => t.path).toList();
    if (paths.isEmpty) return;
    ref.read(playbackControllerProvider).playAll(paths);
  }

  void _openSortMenu(BuildContext context, bool isDesktop) {
    final settings = ref.read(libraryProvider).settings;
    void onApply(GenreSortField field, bool ascending) {
      ref.read(libraryProvider.notifier).setGenreSort(field, ascending);
    }

    if (isDesktop) {
      showAnchoredSortPopover<GenreSortField>(
        context: context,
        anchorKey: _sortButtonKey,
        fields: GenreSortField.values,
        labelBuilder: _sortFieldLabel,
        initialField: settings.genreSortField,
        initialAscending: settings.genreSortAscending,
        onApply: onApply,
      );
    } else {
      showSortBottomSheet<GenreSortField>(
        context: context,
        fields: GenreSortField.values,
        labelBuilder: _sortFieldLabel,
        initialField: settings.genreSortField,
        initialAscending: settings.genreSortAscending,
        onApply: onApply,
      );
    }
  }

  Widget _buildViewModeToggleButton(
    AuraPalette palette,
    GenreViewMode viewMode,
  ) {
    final isGrid = viewMode == GenreViewMode.grid;
    return IconButton(
      key: const Key('genres_view_mode_toggle'),
      tooltip: isGrid ? 'Switch to List view' : 'Switch to Grid view',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(
        minWidth: 36,
        minHeight: 36,
        maxWidth: 36,
        maxHeight: 36,
      ),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        enabledMouseCursor: SystemMouseCursors.click,
      ),
      icon: Icon(
        isGrid
            ? Icons.format_list_bulleted_rounded
            : Icons.view_module_rounded,
        size: 21,
        color: palette.textSecondary,
      ),
      onPressed: () =>
          ref.read(libraryProvider.notifier).toggleGenreViewMode(),
    );
  }

  Widget _buildSortTriggerButton(
    BuildContext context,
    AuraPalette palette,
    GenreSortField sortField,
    bool sortAscending,
    bool isDesktop,
  ) {
    return InkWell(
      key: _sortButtonKey,
      borderRadius: BorderRadius.circular(8),
      onTap: () => _openSortMenu(context, isDesktop),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              sortAscending
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              size: 16,
              color: palette.accent,
            ),
            const SizedBox(width: 5),
            Text(
              _sortFieldLabel(sortField),
              style: TextStyle(
                color: palette.accent,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopControlRow({
    required BuildContext context,
    required AuraPalette palette,
    required bool isDesktop,
    required GenreViewMode viewMode,
    required GenreSortField sortField,
    required bool sortAscending,
    required double genreNameW,
    required double trackCountW,
    required double durationW,
  }) {
    final notifier = ref.read(libraryProvider.notifier);
    final isDesktopList = isDesktop && viewMode == GenreViewMode.list;

    void resizeAdjacent(int leftIdx, double dx) {
      final rawW = <double>[genreNameW, trackCountW, durationW];
      const minW = <double>[140.0, 88.0, 64.0];
      const maxW = <double>[double.infinity, 240.0, 180.0];

      final minDeltaL = minW[leftIdx] - rawW[leftIdx];
      final maxDeltaL = maxW[leftIdx] - rawW[leftIdx];
      final minDeltaR = rawW[leftIdx + 1] - maxW[leftIdx + 1];
      final maxDeltaR = rawW[leftIdx + 1] - minW[leftIdx + 1];

      final minDelta = minDeltaL > minDeltaR ? minDeltaL : minDeltaR;
      final maxDelta = maxDeltaL < maxDeltaR ? maxDeltaL : maxDeltaR;
      if (minDelta > maxDelta) return;

      final actualDelta = dx.clamp(minDelta, maxDelta);
      if (actualDelta == 0.0) return;

      setState(() {
        if (leftIdx == 0) {
          _dragTrackCountWidth = rawW[1] - actualDelta;
        } else {
          _dragTrackCountWidth = rawW[1] + actualDelta;
          _dragDurationWidth = rawW[2] - actualDelta;
        }
      });
    }

    void commitColumnWidths() {
      final tc = _dragTrackCountWidth ?? trackCountW;
      final dur = _dragDurationWidth ?? durationW;
      _dragTrackCountWidth = null;
      _dragDurationWidth = null;
      notifier.setGenreColumnWidths(tc, dur);
    }

    return Container(
      height: 44,
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 20 : 16,
        0,
        isDesktop ? 16 : 12,
        0,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDesktopList ? palette.border : Colors.transparent,
          ),
        ),
      ),
      child: Row(
        children: [
          if (isDesktopList) ...[
            SizedBox(
              width: genreNameW,
              child: _GenreTableSortHeader(
                label: 'Genre',
                isActive: sortField == GenreSortField.name,
                ascending: sortAscending,
                onTap: () => notifier.toggleGenreColumnSort(
                  GenreSortField.name,
                ),
              ),
            ),
            _GenreColumnResizeDivider(
              key: const Key('genres_divider_name_count'),
              onDragDelta: (dx) => resizeAdjacent(0, dx),
              onDragEnd: commitColumnWidths,
            ),
            SizedBox(
              width: trackCountW,
              child: _GenreTableSortHeader(
                label: 'Track Count',
                isActive: sortField == GenreSortField.trackCount,
                ascending: sortAscending,
                onTap: () => notifier.toggleGenreColumnSort(
                  GenreSortField.trackCount,
                ),
              ),
            ),
            _GenreColumnResizeDivider(
              key: const Key('genres_divider_count_duration'),
              onDragDelta: (dx) => resizeAdjacent(1, dx),
              onDragEnd: commitColumnWidths,
            ),
            SizedBox(
              width: durationW,
              child: _GenreTableSortHeader(
                label: 'Duration',
                isActive: sortField == GenreSortField.duration,
                ascending: sortAscending,
                onTap: () => notifier.toggleGenreColumnSort(
                  GenreSortField.duration,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ] else ...[
            _buildSortTriggerButton(
              context,
              palette,
              sortField,
              sortAscending,
              isDesktop,
            ),
            const Spacer(),
          ],
          _buildViewModeToggleButton(palette, viewMode),
        ],
      ),
    );
  }

  Widget _buildGridView(AuraPalette palette, List<GenreGroup> genres) {
    return GridView.builder(
      controller: _scrollController,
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
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _onGenreTap(genre),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, box) => GenreAvatarCollage(
                        genre: genre,
                        size: box.biggest.shortestSide,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
      controller: _scrollController,
      itemExtent: 62,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        return InkWell(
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
                      GenreAvatarCollage(genre: genre, size: 42),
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
                // Matches the 8px gap + 36px toggle button in the top header row.
                const SizedBox(width: 44),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileListView(AuraPalette palette, List<GenreGroup> genres) {
    return ListView.builder(
      controller: _scrollController,
      itemExtent: 64,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onGenreTap(genre),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  GenreAvatarCollage(genre: genre, size: 46),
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
    final settings = ref.watch(libraryProvider.select((s) => s.settings));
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
        const toggleGap = 8.0;
        const toggleW = 36.0;
        const dividerW = 12.0;
        final usableW = (constraints.maxWidth -
                leftPad -
                rightPad -
                toggleGap -
                toggleW -
                dividerW * 2)
            .clamp(300.0, double.infinity);

        final maxSideW = (usableW - 140.0).clamp(152.0, usableW);
        final effTrackCountW =
            trackCountW.clamp(88.0, (maxSideW - 64.0).clamp(88.0, maxSideW));
        final effDurW = durationW.clamp(
          64.0,
          (maxSideW - effTrackCountW).clamp(64.0, maxSideW),
        );
        final genreNameW =
            (usableW - effTrackCountW - effDurW).clamp(140.0, usableW);

        return Column(
          children: [
            _buildTopControlRow(
              context: context,
              palette: palette,
              isDesktop: isDesktop,
              viewMode: viewMode,
              sortField: sortField,
              sortAscending: sortAscending,
              genreNameW: genreNameW,
              trackCountW: effTrackCountW,
              durationW: effDurW,
            ),
            Expanded(
              child: AuraFastScrollBar(
                controller: _scrollController,
                itemCount: genres.length,
                labelBuilder: labelBuilder,
                child: viewMode == GenreViewMode.grid
                    ? _buildGridView(palette, genres)
                    : (isDesktop
                        ? _buildDesktopListView(
                            palette,
                            genres,
                            genreNameW,
                            effTrackCountW,
                            effDurW,
                          )
                        : _buildMobileListView(palette, genres)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GenreTableSortHeader extends StatefulWidget {
  final String label;
  final bool isActive;
  final bool ascending;
  final VoidCallback onTap;

  const _GenreTableSortHeader({
    required this.label,
    required this.isActive,
    required this.ascending,
    required this.onTap,
  });

  @override
  State<_GenreTableSortHeader> createState() => _GenreTableSortHeaderState();
}

class _GenreTableSortHeaderState extends State<_GenreTableSortHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final textColor = widget.isActive
        ? palette.accent
        : (_hovered ? palette.textPrimary : palette.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              if (widget.isActive) ...[
                Icon(
                  widget.ascending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 13,
                  color: palette.accent,
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draggable vertical column divider handle between desktop Genres table
/// headers, matching the Desktop Tracks, Albums, and Artists divider behavior.
class _GenreColumnResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;

  const _GenreColumnResizeDivider({
    super.key,
    required this.onDragDelta,
    required this.onDragEnd,
  });

  @override
  State<_GenreColumnResizeDivider> createState() =>
      _GenreColumnResizeDividerState();
}

class _GenreColumnResizeDividerState extends State<_GenreColumnResizeDivider> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: (details) =>
            widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onDragEnd();
        },
        onHorizontalDragCancel: () {
          setState(() => _dragging = false);
          widget.onDragEnd();
        },
        child: SizedBox(
          width: 12,
          height: 20,
          child: Center(
            child: Container(
              width: (_hovered || _dragging) ? 2 : 1,
              height: 14,
              color: (_hovered || _dragging) ? palette.accent : palette.border,
            ),
          ),
        ),
      ),
    );
  }
}
