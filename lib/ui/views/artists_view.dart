import 'dart:io';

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
import '../widgets/library/library_toolbar.dart';
import '../widgets/library/resizable_table_header.dart';
import '../widgets/metadata/artist_cover_editor_modal.dart';

/// Circular multi-album artist avatar collage:
/// - `N == 0`: capitalized first letter of the artist's name centered in a circle.
/// - `N == 1`: single album cover filling the entire circle.
/// - `N == 2` or `3`: vertical 2-half split (left: 1st added, right: 2nd added).
/// - `N >= 4`: 2x2 quadrant grid (TL: 1st, TR: 2nd, BL: 3rd, BR: 4th).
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
    final covers = artist.collageArtworkTracks;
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
            final customPath = ignoreCustomCover ? null : artist.customCoverPath;
            if (customPath != null &&
                customPath.isNotEmpty &&
                File(customPath).existsSync()) {
              return Image.file(
                File(customPath),
                key: ValueKey('artist_custom_cover_$customPath'),
                width: side,
                height: side,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _buildAutomaticFallback(
                  palette: palette,
                  covers: covers,
                  count: count,
                  side: side,
                ),
              );
            }
            return _buildAutomaticFallback(
              palette: palette,
              covers: covers,
              count: count,
              side: side,
            );
          },
        ),
      ),
    );
  }

  Widget _buildAutomaticFallback({
    required AuraPalette palette,
    required List<Track> covers,
    required int count,
    required double side,
  }) {
    if (count == 0) {
      final trimmed = artist.name.trim();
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

  static String _formatArtistDuration(double totalSeconds) {
    final secs = totalSeconds.round().clamp(0, 86400 * 10);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// Opens `ArtistDetailView` inside `MainShell` with circular avatar Hero flight.
  void _onArtistTap(ArtistGroup artist) {
    ref.read(detailNavigationProvider.notifier).openArtist(
          artist.name,
          originTab: DetailOriginTab.artists,
          enableHeroTransition: true,
        );
  }

  void _playArtist(ArtistGroup artist, {required bool shuffle}) {
    final paths = artist.tracks.map((t) => t.path).toList(growable: false);
    if (paths.isEmpty) return;
    ref.read(playbackControllerProvider).playAll(paths, shuffle: shuffle);
  }

  Future<void> _showDesktopArtistMenu(
    BuildContext context,
    ArtistGroup artist,
    Offset globalPosition,
  ) async {
    final palette = context.auraColors;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final size = overlay?.size ?? MediaQuery.sizeOf(context);
    final action = await showMenu<String>(
      context: context,
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.border),
      ),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & size,
      ),
      items: [
        PopupMenuItem<String>(
          value: 'play',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.play_arrow_rounded, size: 17, color: palette.textPrimary),
              const SizedBox(width: 10),
              Text('Play Artist', style: TextStyle(color: palette.textPrimary, fontSize: 13)),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'shuffle',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.shuffle_rounded, size: 16, color: palette.textPrimary),
              const SizedBox(width: 10),
              Text('Shuffle Artist', style: TextStyle(color: palette.textPrimary, fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuDivider(height: 8),
        PopupMenuItem<String>(
          value: 'edit_cover',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.photo_camera_outlined, size: 16, color: palette.textPrimary),
              const SizedBox(width: 10),
              Text('Edit Artist Cover', style: TextStyle(color: palette.textPrimary, fontSize: 13)),
            ],
          ),
        ),
      ],
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'play':
        _playArtist(artist, shuffle: false);
      case 'shuffle':
        _playArtist(artist, shuffle: true);
      case 'edit_cover':
        await showArtistCoverEditorModal(context, artist: artist);
    }
  }

  Future<void> _showMobileArtistSheet(
    BuildContext context,
    ArtistGroup artist,
  ) async {
    final palette = context.auraColors;
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  ArtistAvatarCollage(artist: artist, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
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
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            ListTile(
              leading: Icon(Icons.play_arrow_rounded, color: palette.textPrimary),
              title: Text('Play Artist', style: TextStyle(color: palette.textPrimary)),
              onTap: () => Navigator.of(sheetCtx).pop('play'),
            ),
            ListTile(
              leading: Icon(Icons.shuffle_rounded, color: palette.textPrimary),
              title: Text('Shuffle Artist', style: TextStyle(color: palette.textPrimary)),
              onTap: () => Navigator.of(sheetCtx).pop('shuffle'),
            ),
            ListTile(
              key: const Key('artist_sheet_edit_cover'),
              leading: Icon(Icons.photo_camera_outlined, color: palette.textPrimary),
              title: Text('Edit Artist Cover', style: TextStyle(color: palette.textPrimary)),
              onTap: () => Navigator.of(sheetCtx).pop('edit_cover'),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'play':
        _playArtist(artist, shuffle: false);
      case 'shuffle':
        _playArtist(artist, shuffle: true);
      case 'edit_cover':
        await showArtistCoverEditorModal(context, artist: artist);
    }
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
        return GestureDetector(
          onSecondaryTapDown: (details) =>
              _showDesktopArtistMenu(context, artist, details.globalPosition),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _onArtistTap(artist),
            onLongPress: () => _showMobileArtistSheet(context, artist),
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
                  ),
                ),
                const SizedBox(height: 10),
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
          ),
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
                    _formatArtistDuration(artist.totalDuration),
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
                SizedBox(
                  width: 48,
                  child: IconButton(
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: palette.textSecondary,
                    ),
                    tooltip: 'Artist options',
                    onPressed: () {
                      final box = context.findRenderObject() as RenderBox?;
                      final pos = box != null
                          ? box.localToGlobal(
                              Offset(box.size.width - 24, box.size.height / 2),
                            )
                          : Offset.zero;
                      _showDesktopArtistMenu(context, artist, pos);
                    },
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
        final artistNameW =
            (usableW - effTrackCountW - effDurW).clamp(0.0, usableW);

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
