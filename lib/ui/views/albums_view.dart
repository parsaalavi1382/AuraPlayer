import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/sort_menu_panel.dart';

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
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _sortButtonKey = GlobalKey();

  double? _dragReleaseDateWidth;
  double? _dragDurationWidth;

  @override
  void dispose() {
    _scrollController.dispose();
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

  /// Temporary album click action: directly plays the album's tracks in order.
  /// Kept isolated so it can be replaced with Album Detail navigation later.
  void _onAlbumTap(AlbumGroup album) {
    final paths = album.tracks.map((t) => t.path).toList();
    if (paths.isEmpty) return;
    ref.read(playbackControllerProvider).playAll(paths);
  }

  void _openSortMenu(BuildContext context, bool isDesktop) {
    final settings = ref.read(libraryProvider).settings;
    void onApply(AlbumSortField field, bool ascending) {
      ref.read(libraryProvider.notifier).setAlbumSort(field, ascending);
    }

    if (isDesktop) {
      showAnchoredSortPopover<AlbumSortField>(
        context: context,
        anchorKey: _sortButtonKey,
        fields: AlbumSortField.values,
        labelBuilder: _sortFieldLabel,
        initialField: settings.albumSortField,
        initialAscending: settings.albumSortAscending,
        onApply: onApply,
      );
    } else {
      showSortBottomSheet<AlbumSortField>(
        context: context,
        fields: AlbumSortField.values,
        labelBuilder: _sortFieldLabel,
        initialField: settings.albumSortField,
        initialAscending: settings.albumSortAscending,
        onApply: onApply,
      );
    }
  }

  Widget _buildViewModeToggleButton(
    AuraPalette palette,
    AlbumViewMode viewMode,
  ) {
    final isGrid = viewMode == AlbumViewMode.grid;
    return IconButton(
      key: const Key('albums_view_mode_toggle'),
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
          ref.read(libraryProvider.notifier).toggleAlbumViewMode(),
    );
  }

  Widget _buildSortTriggerButton(
    BuildContext context,
    AuraPalette palette,
    AlbumSortField sortField,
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
    required AlbumViewMode viewMode,
    required AlbumSortField sortField,
    required bool sortAscending,
    required double albumNameW,
    required double releaseDateW,
    required double durationW,
  }) {
    final notifier = ref.read(libraryProvider.notifier);
    final isDesktopList = isDesktop && viewMode == AlbumViewMode.list;

    void resizeAdjacent(int leftIdx, double dx) {
      final rawW = <double>[albumNameW, releaseDateW, durationW];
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
          _dragReleaseDateWidth = rawW[1] - actualDelta;
        } else {
          _dragReleaseDateWidth = rawW[1] + actualDelta;
          _dragDurationWidth = rawW[2] - actualDelta;
        }
      });
    }

    void commitColumnWidths() {
      final rd = _dragReleaseDateWidth ?? releaseDateW;
      final dur = _dragDurationWidth ?? durationW;
      _dragReleaseDateWidth = null;
      _dragDurationWidth = null;
      notifier.setAlbumColumnWidths(rd, dur);
    }

    // Shared fixed height and outer horizontal padding keep the far-right
    // View Mode toggle button at the exact same screen coordinates in both
    // Grid and List modes.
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
              width: albumNameW,
              child: _AlbumTableSortHeader(
                label:
                    sortField == AlbumSortField.artist ? 'Artist' : 'Album Name',
                isActive: sortField == AlbumSortField.title ||
                    sortField == AlbumSortField.artist,
                ascending: sortAscending,
                onTap: () => notifier.toggleAlbumColumnSort(
                  AlbumSortField.title,
                ),
              ),
            ),
            _AlbumColumnResizeDivider(
              key: const Key('albums_divider_title_release'),
              onDragDelta: (dx) => resizeAdjacent(0, dx),
              onDragEnd: commitColumnWidths,
            ),
            SizedBox(
              width: releaseDateW,
              child: _AlbumTableSortHeader(
                label: 'Release Date',
                isActive: sortField == AlbumSortField.releaseDate,
                ascending: sortAscending,
                onTap: () => notifier.toggleAlbumColumnSort(
                  AlbumSortField.releaseDate,
                ),
              ),
            ),
            _AlbumColumnResizeDivider(
              key: const Key('albums_divider_release_duration'),
              onDragDelta: (dx) => resizeAdjacent(1, dx),
              onDragEnd: commitColumnWidths,
            ),
            SizedBox(
              width: durationW,
              child: _AlbumTableSortHeader(
                label: 'Duration',
                isActive: sortField == AlbumSortField.duration,
                ascending: sortAscending,
                onTap: () => notifier.toggleAlbumColumnSort(
                  AlbumSortField.duration,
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

  Widget _buildGridView(AuraPalette palette, List<AlbumGroup> albums) {
    return GridView.builder(
      controller: _scrollController,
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

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _onAlbumTap(album),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => ArtworkWidget(
                      track: artTrack,
                      size: box.biggest.shortestSide,
                      borderRadius: 8,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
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
                Text(
                  '${album.albumArtists.join(', ')} • ${album.tracks.length} tracks',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
    List<AlbumGroup> albums,
    double albumNameW,
    double releaseDateW,
    double durationW,
  ) {
    return ListView.builder(
      controller: _scrollController,
      itemExtent: 62,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final artTrack = album.representativeArtworkTrack;
        final releaseText =
            album.year.trim().isNotEmpty ? album.year.trim() : '—';

        return InkWell(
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
                      ArtworkWidget(
                        track: artTrack,
                        size: 44,
                        borderRadius: 6,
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
                // Matches the 8px gap + 36px toggle button in the top header row.
                const SizedBox(width: 44),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileListView(AuraPalette palette, List<AlbumGroup> albums) {
    return ListView.builder(
      controller: _scrollController,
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
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  ArtworkWidget(
                    track: artTrack,
                    size: 46,
                    borderRadius: 6,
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
    final settings = ref.watch(libraryProvider.select((s) => s.settings));
    final viewMode = settings.albumViewMode;
    final sortField = settings.albumSortField;
    final sortAscending = settings.albumSortAscending;
    final releaseDateW =
        (_dragReleaseDateWidth ?? settings.albumReleaseDateColWidth)
            .clamp(88.0, 240.0);
    final durationW =
        (_dragDurationWidth ?? settings.albumDurationColWidth)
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
      labelBuilder =
          (i) => fastScrollInitial(albums[i].albumArtists.join(', '));
    }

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
        final effReleaseW =
            releaseDateW.clamp(88.0, (maxSideW - 64.0).clamp(88.0, maxSideW));
        final effDurW =
            durationW.clamp(64.0, (maxSideW - effReleaseW).clamp(64.0, maxSideW));
        final albumNameW =
            (usableW - effReleaseW - effDurW).clamp(140.0, usableW);

        return Column(
          children: [
            _buildTopControlRow(
              context: context,
              palette: palette,
              isDesktop: isDesktop,
              viewMode: viewMode,
              sortField: sortField,
              sortAscending: sortAscending,
              albumNameW: albumNameW,
              releaseDateW: effReleaseW,
              durationW: effDurW,
            ),
            Expanded(
              child: AuraFastScrollBar(
                controller: _scrollController,
                itemCount: albums.length,
                labelBuilder: labelBuilder,
                child: viewMode == AlbumViewMode.grid
                    ? _buildGridView(palette, albums)
                    : (isDesktop
                        ? _buildDesktopListView(
                            palette,
                            albums,
                            albumNameW,
                            effReleaseW,
                            effDurW,
                          )
                        : _buildMobileListView(palette, albums)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AlbumTableSortHeader extends StatefulWidget {
  final String label;
  final bool isActive;
  final bool ascending;
  final VoidCallback onTap;

  const _AlbumTableSortHeader({
    required this.label,
    required this.isActive,
    required this.ascending,
    required this.onTap,
  });

  @override
  State<_AlbumTableSortHeader> createState() => _AlbumTableSortHeaderState();
}

class _AlbumTableSortHeaderState extends State<_AlbumTableSortHeader> {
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

/// Draggable vertical column divider handle between desktop Albums table
/// headers, matching the Desktop Tracks list divider behavior.
class _AlbumColumnResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;

  const _AlbumColumnResizeDivider({
    super.key,
    required this.onDragDelta,
    required this.onDragEnd,
  });

  @override
  State<_AlbumColumnResizeDivider> createState() =>
      _AlbumColumnResizeDividerState();
}

class _AlbumColumnResizeDividerState extends State<_AlbumColumnResizeDivider> {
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
