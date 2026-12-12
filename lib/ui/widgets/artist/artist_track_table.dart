import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../detail/multi_select_lock.dart';
import '../library/resizable_table_header.dart';
import '../sort_menu_panel.dart';
import 'artist_track_table_row.dart';

/// Sortable & resizable Tracks sliver section for `ArtistDetailView` and
/// `GenreDetailView`:
/// - Uses true `SliverMainAxisGroup` + `SliverFixedExtentList.builder` so
///   500–5,000+ track lists render only visible rows at 60/120fps.
/// - **Desktop:** Title-Case sortable & resizable column header (`Title` with
///   4-state Title/Artist cycle, `Album`, `Genre`, `Duration`, plus trailing
///   Heart alignment slot) and multi-select row highlighting.
/// - **Mobile:** Section header with full-blue Sort button opening
///   [showSortBottomSheet] + virtualized mobile rows (`Artist • Duration` or
///   subtitle, Heart, `...`).
class ArtistTrackTable extends ConsumerStatefulWidget {
  final List<Track> sortedTracks;
  final List<String>? sortedPaths;
  final bool isDesktop;
  final TrackSortField sortField;
  final bool sortAscending;
  final ValueChanged<TrackSortField> onToggleColumnSort;
  final void Function(TrackSortField field, bool ascending) onApplySort;
  final ValueChanged<Track> onPlayTrack;
  final ValueChanged<Track> onOpenTrackAlbum;
  final GlobalKey? sectionHeaderKey;
  final bool showSortControls;

  const ArtistTrackTable({
    super.key,
    required this.sortedTracks,
    this.sortedPaths,
    required this.isDesktop,
    required this.sortField,
    required this.sortAscending,
    required this.onToggleColumnSort,
    required this.onApplySort,
    required this.onPlayTrack,
    required this.onOpenTrackAlbum,
    this.sectionHeaderKey,
    this.showSortControls = true,
  });

  @override
  ConsumerState<ArtistTrackTable> createState() => _ArtistTrackTableState();
}

class _ArtistTrackTableState extends ConsumerState<ArtistTrackTable> {
  double _albumWidth = 190.0;
  double _genreWidth = 130.0;
  double _durationWidth = 84.0;
  String? _focusedTrackPath;

  static const double _kTrailingHeartW = 48.0;
  static const double _kDividerW = 12.0;
  static const double _kMobileRowExtent = 60.0;
  static const double _kDesktopRowExtent = 56.0;

  static String _sortLabel(TrackSortField field) => switch (field) {
        TrackSortField.title => 'Title',
        TrackSortField.artist => 'Artist',
        TrackSortField.album => 'Album',
        TrackSortField.genre => 'Genre',
        TrackSortField.duration => 'Duration',
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final currentTrackPath = ref.watch(
      playbackStateProvider.select((s) => s.currentTrackPath),
    );
    final isPlaying = ref.watch(
      playbackStateProvider.select((s) => s.isPlaying),
    );
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final selection = ref.watch(trackSelectionProvider);
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final isMultiSelect = selection.isActive;

    if (widget.sortedTracks.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    final visiblePaths = widget.sortedPaths ??
        widget.sortedTracks.map((t) => t.path).toList(growable: false);

    if (!widget.isDesktop) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: MultiSelectInteractionLock(
              locked: isMultiSelect,
              child: Padding(
                key: widget.sectionHeaderKey,
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
                child: Row(
                  children: [
                    Text(
                      'Tracks',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const Spacer(),
                    if (widget.showSortControls)
                      InkWell(
                        key: const Key('artist_mobile_sort_button'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showSortBottomSheet<TrackSortField>(
                          context: context,
                          fields: TrackSortField.values,
                          labelBuilder: _sortLabel,
                          initialField: widget.sortField,
                          initialAscending: widget.sortAscending,
                          onApply: widget.onApplySort,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.sortAscending
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                size: 15,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _sortLabel(widget.sortField),
                                style: TextStyle(
                                  color: palette.accent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SliverFixedExtentList.builder(
            itemExtent: _kMobileRowExtent,
            itemCount: widget.sortedTracks.length,
            itemBuilder: (context, index) {
              final track = widget.sortedTracks[index];
              return MobileArtistTrackRow(
                track: track,
                isCurrent: currentTrackPath == track.path,
                isPlaying: currentTrackPath == track.path && isPlaying,
                isMultiSelectMode: isMultiSelect,
                isMultiSelected: selection.isSelected(track.path),
                isFavorited: favorites.contains(track.path),
                onTap: () {
                  if (isMultiSelect) {
                    selNotifier.toggle(track.path);
                  } else {
                    widget.onPlayTrack(track);
                  }
                },
                onLongPress: () => selNotifier.toggle(track.path),
                onToggleFavorite: () => ref
                    .read(libraryProvider.notifier)
                    .toggleFavorite(track.path),
                onAlbumTap: () => widget.onOpenTrackAlbum(track),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    }

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final rawUsable = constraints.crossAxisExtent -
            40.0 -
            (_kDividerW * 3) -
            _kTrailingHeartW;
        final usableW = rawUsable > 0 ? rawUsable : 0.0;

        final maxAlbum = (usableW - 180.0 - 90.0 - 64.0).clamp(0.0, 280.0);
        final minAlbum = maxAlbum >= 100.0 ? 100.0 : 0.0;
        final effAlbumW = _albumWidth.clamp(minAlbum, maxAlbum);

        final maxGenre =
            (usableW - 180.0 - effAlbumW - 64.0).clamp(0.0, 220.0);
        final minGenre = maxGenre >= 80.0 ? 80.0 : 0.0;
        final effGenreW = _genreWidth.clamp(minGenre, maxGenre);

        final maxDur =
            (usableW - 180.0 - effAlbumW - effGenreW).clamp(0.0, 140.0);
        final minDur = maxDur >= 64.0 ? 64.0 : 0.0;
        final effDurW = _durationWidth.clamp(minDur, maxDur);

        final titleW =
            (usableW - effAlbumW - effGenreW - effDurW).clamp(0.0, usableW);

        void resizeAdjacent(int leftIdx, double dx) {
          final next = computeBidirectionalAdjacentResize(
            currentWidths: [titleW, effAlbumW, effGenreW, effDurW],
            minWidths: const [180.0, 100.0, 80.0, 64.0],
            maxWidths: const [double.infinity, 280.0, 220.0, 140.0],
            leftIndex: leftIdx,
            deltaX: dx,
          );
          if (next == null) return;
          setState(() {
            _albumWidth = next[1];
            _genreWidth = next[2];
            _durationWidth = next[3];
          });
        }

        final isTitleOrArtist = widget.sortField == TrackSortField.title ||
            widget.sortField == TrackSortField.artist;
        final titleColLabel =
            widget.sortField == TrackSortField.artist ? 'Artist' : 'Title';

        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                key: widget.sectionHeaderKey,
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Text(
                  'Tracks',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: MultiSelectInteractionLock(
                locked: isMultiSelect,
                child: Container(
                  key: const Key('artist_desktop_tracks_header'),
                  height: 36,
                  padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
                  decoration: BoxDecoration(
                    color: palette.bg,
                    border: Border(
                      top: BorderSide(color: palette.border.withValues(alpha: 0.6)),
                      bottom: BorderSide(color: palette.border),
                    ),
                  ),
                  child: ResizableTableHeaderRow(
                    onResizeAdjacent: resizeAdjacent,
                    trailing: const SizedBox(width: _kTrailingHeartW),
                    columns: [
                      ResizableTableColumn(
                        dividerKey:
                            const Key('artist_tracks_divider_title_album'),
                        label: widget.showSortControls ? titleColLabel : 'Title',
                        width: titleW,
                        isActive: widget.showSortControls && isTitleOrArtist,
                        ascending: widget.sortAscending,
                        onTap: widget.showSortControls
                            ? () => widget.onToggleColumnSort(TrackSortField.title)
                            : () {},
                      ),
                      ResizableTableColumn(
                        dividerKey:
                            const Key('artist_tracks_divider_album_genre'),
                        label: 'Album',
                        width: effAlbumW,
                        isActive: widget.showSortControls &&
                            widget.sortField == TrackSortField.album,
                        ascending: widget.sortAscending,
                        onTap: widget.showSortControls
                            ? () => widget.onToggleColumnSort(TrackSortField.album)
                            : () {},
                      ),
                      ResizableTableColumn(
                        dividerKey:
                            const Key('artist_tracks_divider_genre_duration'),
                        label: 'Genre',
                        width: effGenreW,
                        isActive: widget.showSortControls &&
                            widget.sortField == TrackSortField.genre,
                        ascending: widget.sortAscending,
                        onTap: widget.showSortControls
                            ? () => widget.onToggleColumnSort(TrackSortField.genre)
                            : () {},
                      ),
                      ResizableTableColumn(
                        label: 'Duration',
                        width: effDurW,
                        isActive: widget.showSortControls &&
                            widget.sortField == TrackSortField.duration,
                        ascending: widget.sortAscending,
                        onTap: widget.showSortControls
                            ? () => widget.onToggleColumnSort(
                                  TrackSortField.duration,
                                )
                            : () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverFixedExtentList.builder(
              itemExtent: _kDesktopRowExtent,
              itemCount: widget.sortedTracks.length,
              itemBuilder: (context, index) {
                final track = widget.sortedTracks[index];
                return DesktopArtistTrackRow(
                  track: track,
                  titleWidth: titleW,
                  albumWidth: effAlbumW,
                  genreWidth: effGenreW,
                  durationWidth: effDurW,
                  dividerWidth: _kDividerW,
                  trailingWidth: _kTrailingHeartW,
                  isCurrent: currentTrackPath == track.path,
                  isPlaying: currentTrackPath == track.path && isPlaying,
                  isFocused: _focusedTrackPath == track.path,
                  isMultiSelectMode: isMultiSelect,
                  isMultiSelected: selection.isSelected(track.path),
                  isFavorited: favorites.contains(track.path),
                  onSelect: () {
                    final keys = HardwareKeyboard.instance.logicalKeysPressed;
                    final isCtrl =
                        keys.contains(LogicalKeyboardKey.controlLeft) ||
                            keys.contains(LogicalKeyboardKey.controlRight) ||
                            keys.contains(LogicalKeyboardKey.metaLeft) ||
                            keys.contains(LogicalKeyboardKey.metaRight);
                    final isShift =
                        keys.contains(LogicalKeyboardKey.shiftLeft) ||
                            keys.contains(LogicalKeyboardKey.shiftRight);
                    if (isShift) {
                      selNotifier.selectRange(track.path, visiblePaths);
                    } else if (isCtrl || isMultiSelect) {
                      selNotifier.toggle(track.path);
                    } else {
                      setState(() => _focusedTrackPath = track.path);
                    }
                  },
                  onPlay: () => widget.onPlayTrack(track),
                  onAlbumTap: () => widget.onOpenTrackAlbum(track),
                  onToggleFavorite: () => ref
                      .read(libraryProvider.notifier)
                      .toggleFavorite(track.path),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }
}
