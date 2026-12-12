import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/player_state_model.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../detail/multi_select_lock.dart';
import '../library/resizable_table_header.dart';
import '../sort_menu_panel.dart';
import 'playlist_track_row.dart';

/// Virtualized sliver track section for `PlaylistDetailView` supporting:
/// - **Category 1 (Smart Playlists):** No sort controls, disabled column
///   header sorting, no drag handles, no remove-from-playlist action.
/// - **Category 2 (Favorites) & Category 3 (Custom Playlists):**
///   - Desktop: Always-visible 6-dot drag handles + sortable/resizable columns
///     (`Title`/`Artist` 4-state, `Album`, `Genre`, `Duration`). Dragging while
///     sorted clears the column highlight and persists the new custom order.
///   - Mobile: Sort menu with `Custom` (no arrow; selecting `Custom` even when
///     already active enters Manual Reorder Mode with drag handles & `Done`
///     button, blocking multi-select while active).
class PlaylistTrackSection extends ConsumerStatefulWidget {
  final List<Track> tracks;
  final List<String> trackPaths;
  final bool isDesktop;
  final bool allowSort;
  final bool allowReorder;
  final bool isMobileReorderMode;
  final PlaylistDetailSortField sortField;
  final bool sortAscending;
  final bool hideFavoriteToggleInMenu;
  final String? removeFromPlaylistLabel;
  final ValueChanged<Track>? onRemoveTrack;
  final ValueChanged<PlaylistDetailSortField> onToggleColumnSort;
  final void Function(PlaylistDetailSortField field, bool ascending)
      onApplyMobileSort;
  final VoidCallback onEnterMobileReorderMode;
  final VoidCallback onFinishMobileReorder;
  final void Function(int oldIndex, int newIndex) onReorderTracks;
  final ValueChanged<Track> onPlayTrack;
  final ValueChanged<Track> onOpenTrackAlbum;
  final GlobalKey? sectionHeaderKey;

  const PlaylistTrackSection({
    super.key,
    required this.tracks,
    required this.trackPaths,
    required this.isDesktop,
    required this.allowSort,
    required this.allowReorder,
    required this.isMobileReorderMode,
    required this.sortField,
    required this.sortAscending,
    this.hideFavoriteToggleInMenu = false,
    this.removeFromPlaylistLabel,
    this.onRemoveTrack,
    required this.onToggleColumnSort,
    required this.onApplyMobileSort,
    required this.onEnterMobileReorderMode,
    required this.onFinishMobileReorder,
    required this.onReorderTracks,
    required this.onPlayTrack,
    required this.onOpenTrackAlbum,
    this.sectionHeaderKey,
  });

  @override
  ConsumerState<PlaylistTrackSection> createState() =>
      _PlaylistTrackSectionState();
}

class _PlaylistTrackSectionState extends ConsumerState<PlaylistTrackSection> {
  double _albumWidth = 190.0;
  double _genreWidth = 130.0;
  double _durationWidth = 84.0;
  String? _focusedTrackPath;

  static const double _kDragHandleW = 28.0;
  static const double _kTrailingW = 68.0;
  static const double _kDividerW = 12.0;
  static const double _kMobileRowExtent = 60.0;
  static const double _kDesktopRowExtent = 56.0;

  static String _sortLabel(PlaylistDetailSortField field) => switch (field) {
        PlaylistDetailSortField.custom => 'Custom',
        PlaylistDetailSortField.title => 'Title',
        PlaylistDetailSortField.artist => 'Artist',
        PlaylistDetailSortField.album => 'Album',
        PlaylistDetailSortField.genre => 'Genre',
        PlaylistDetailSortField.duration => 'Duration',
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

    if (widget.tracks.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    if (!widget.isDesktop) {
      return _buildMobileSliver(
        context: context,
        palette: palette,
        currentTrackPath: currentTrackPath,
        isPlaying: isPlaying,
        favorites: favorites,
        selection: selection,
        selNotifier: selNotifier,
        isMultiSelect: isMultiSelect,
      );
    }

    return _buildDesktopSliver(
      context: context,
      palette: palette,
      currentTrackPath: currentTrackPath,
      isPlaying: isPlaying,
      favorites: favorites,
      selection: selection,
      selNotifier: selNotifier,
      isMultiSelect: isMultiSelect,
    );
  }

  Widget _buildMobileSliver({
    required BuildContext context,
    required AuraPalette palette,
    required String? currentTrackPath,
    required bool isPlaying,
    required Set<String> favorites,
    required TrackSelectionState selection,
    required TrackSelectionNotifier selNotifier,
    required bool isMultiSelect,
  }) {
    final isCustom = widget.sortField == PlaylistDetailSortField.custom;

    Widget buildMobileRow(BuildContext context, int index) {
      final track = widget.tracks[index];
      return MobilePlaylistTrackRow(
        key: ValueKey<String>('pl_mob_${track.path}'),
        track: track,
        rowIndex: index,
        isReorderMode: widget.isMobileReorderMode,
        isCurrent: currentTrackPath == track.path,
        isPlaying: currentTrackPath == track.path && isPlaying,
        isMultiSelectMode: isMultiSelect,
        isMultiSelected: selection.isSelected(track.path),
        isFavorited: favorites.contains(track.path),
        hideFavoriteToggleInMenu: widget.hideFavoriteToggleInMenu,
        removeFromPlaylistLabel: widget.removeFromPlaylistLabel,
        onRemoveFromPlaylist: widget.onRemoveTrack != null
            ? () => widget.onRemoveTrack!(track)
            : null,
        onTap: () {
          if (isMultiSelect) {
            selNotifier.toggle(track.path);
          } else {
            widget.onPlayTrack(track);
          }
        },
        onLongPress: () => selNotifier.toggle(track.path),
        onToggleFavorite: () =>
            ref.read(libraryProvider.notifier).toggleFavorite(track.path),
        onAlbumTap: () => widget.onOpenTrackAlbum(track),
      );
    }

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
                  if (widget.allowSort && widget.isMobileReorderMode)
                    FilledButton(
                      key: const Key('playlist_reorder_done_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: widget.onFinishMobileReorder,
                      child: const Text(
                        'Done',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else if (widget.allowSort)
                    InkWell(
                      key: const Key('playlist_mobile_sort_button'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showSortBottomSheet<PlaylistDetailSortField>(
                        context: context,
                        fields: PlaylistDetailSortField.values,
                        labelBuilder: _sortLabel,
                        initialField: widget.sortField,
                        initialAscending: widget.sortAscending,
                        instantSelectField: PlaylistDetailSortField.custom,
                        onApply: (field, ascending) {
                          if (field == PlaylistDetailSortField.custom) {
                            widget.onEnterMobileReorderMode();
                          } else {
                            widget.onApplyMobileSort(field, ascending);
                          }
                        },
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isCustom) ...[
                              Icon(
                                widget.sortAscending
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                size: 15,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 4),
                            ],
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
        if (widget.isMobileReorderMode)
          SliverReorderableList(
            itemCount: widget.tracks.length,
            onReorderItem: widget.onReorderTracks,
            itemBuilder: buildMobileRow,
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: _kMobileRowExtent,
            itemCount: widget.tracks.length,
            itemBuilder: buildMobileRow,
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _buildDesktopSliver({
    required BuildContext context,
    required AuraPalette palette,
    required String? currentTrackPath,
    required bool isPlaying,
    required Set<String> favorites,
    required TrackSelectionState selection,
    required TrackSelectionNotifier selNotifier,
    required bool isMultiSelect,
  }) {
    final showDragHandle = widget.allowReorder;
    final dragW = showDragHandle ? _kDragHandleW : 0.0;
    final useReorderable = showDragHandle && !isMultiSelect;

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final rawUsable = constraints.crossAxisExtent -
            50.0 - // 20 left + 30 right padding
            dragW -
            (_kDividerW * 3) -
            _kTrailingW;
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

        final isTitleOrArtist = widget.allowSort &&
            (widget.sortField == PlaylistDetailSortField.title ||
                widget.sortField == PlaylistDetailSortField.artist);
        final titleColLabel =
            widget.sortField == PlaylistDetailSortField.artist
                ? 'Artist'
                : 'Title';

        Widget buildDesktopRow(BuildContext context, int index) {
          final track = widget.tracks[index];
          return DesktopPlaylistTrackRow(
            key: ValueKey<String>('pl_desk_${track.path}'),
            track: track,
            rowIndex: index,
            showDragHandle: showDragHandle,
            dragHandleWidth: dragW,
            titleWidth: titleW,
            albumWidth: effAlbumW,
            genreWidth: effGenreW,
            durationWidth: effDurW,
            dividerWidth: _kDividerW,
            trailingWidth: _kTrailingW,
            isCurrent: currentTrackPath == track.path,
            isPlaying: currentTrackPath == track.path && isPlaying,
            isFocused: _focusedTrackPath == track.path,
            isMultiSelectMode: isMultiSelect,
            isMultiSelected: selection.isSelected(track.path),
            isFavorited: favorites.contains(track.path),
            hideFavoriteToggleInMenu: widget.hideFavoriteToggleInMenu,
            removeFromPlaylistLabel: widget.removeFromPlaylistLabel,
            onRemoveFromPlaylist: widget.onRemoveTrack != null
                ? () => widget.onRemoveTrack!(track)
                : null,
            onSelect: () {
              final keys = HardwareKeyboard.instance.logicalKeysPressed;
              final isCtrl =
                  keys.contains(LogicalKeyboardKey.controlLeft) ||
                      keys.contains(LogicalKeyboardKey.controlRight) ||
                      keys.contains(LogicalKeyboardKey.metaLeft) ||
                      keys.contains(LogicalKeyboardKey.metaRight);
              final isShift = keys.contains(LogicalKeyboardKey.shiftLeft) ||
                  keys.contains(LogicalKeyboardKey.shiftRight);
              if (isShift) {
                selNotifier.selectRange(track.path, widget.trackPaths);
              } else if (isCtrl || isMultiSelect) {
                selNotifier.toggle(track.path);
              } else {
                setState(() => _focusedTrackPath = track.path);
              }
            },
            onPlay: () => widget.onPlayTrack(track),
            onAlbumTap: () => widget.onOpenTrackAlbum(track),
            onToggleFavorite: () =>
                ref.read(libraryProvider.notifier).toggleFavorite(track.path),
          );
        }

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
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 30, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 36,
                        child: Row(
                          children: [
                            if (showDragHandle) SizedBox(width: dragW),
                            Expanded(
                              child: ResizableTableHeaderRow(
                                onResizeAdjacent: resizeAdjacent,
                                trailing: const SizedBox(width: _kTrailingW),
                                columns: [
                                  ResizableTableColumn(
                                    label: widget.allowSort
                                        ? titleColLabel
                                        : 'Title',
                                    width: titleW,
                                    isActive: isTitleOrArtist,
                                    ascending: widget.sortAscending,
                                    onTap: widget.allowSort
                                        ? () => widget.onToggleColumnSort(
                                              PlaylistDetailSortField.title,
                                            )
                                        : () {},
                                  ),
                                  ResizableTableColumn(
                                    label: 'Album',
                                    width: effAlbumW,
                                    isActive: widget.allowSort &&
                                        widget.sortField ==
                                            PlaylistDetailSortField.album,
                                    ascending: widget.sortAscending,
                                    onTap: widget.allowSort
                                        ? () => widget.onToggleColumnSort(
                                              PlaylistDetailSortField.album,
                                            )
                                        : () {},
                                  ),
                                  ResizableTableColumn(
                                    label: 'Genre',
                                    width: effGenreW,
                                    isActive: widget.allowSort &&
                                        widget.sortField ==
                                            PlaylistDetailSortField.genre,
                                    ascending: widget.sortAscending,
                                    onTap: widget.allowSort
                                        ? () => widget.onToggleColumnSort(
                                              PlaylistDetailSortField.genre,
                                            )
                                        : () {},
                                  ),
                                  ResizableTableColumn(
                                    label: 'Duration',
                                    width: effDurW,
                                    isActive: widget.allowSort &&
                                        widget.sortField ==
                                            PlaylistDetailSortField.duration,
                                    ascending: widget.sortAscending,
                                    onTap: widget.allowSort
                                        ? () => widget.onToggleColumnSort(
                                              PlaylistDetailSortField.duration,
                                            )
                                        : () {},
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: palette.border),
                    ],
                  ),
                ),
              ),
            ),
            if (useReorderable)
              SliverReorderableList(
                itemCount: widget.tracks.length,
                onReorderItem: widget.onReorderTracks,
                itemBuilder: buildDesktopRow,
              )
            else
              SliverFixedExtentList.builder(
                itemExtent: _kDesktopRowExtent,
                itemCount: widget.tracks.length,
                itemBuilder: buildDesktopRow,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        );
      },
    );
  }
}
