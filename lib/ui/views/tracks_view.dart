import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/fast_scroll_bar.dart';
import '../widgets/sort_menu_panel.dart';

part '../widgets/tracks/track_list_tile.dart';
part '../widgets/tracks/track_context_menu.dart';

/// Primary Tracks Library View:
/// - Desktop: Play All & Shuffle on far left, track count on far right,
///   sortable & draggable-resizable columns (`TITLE | ALBUM | GENRE | DURATION`)
///   with Title/Artist multi-state cycling, hover cover blur + play overlay,
///   and playback ONLY via cover single-click or row double-click.
/// - Mobile: Stats & Sort Row (`↑ Title` tappable sort sheet on left, track
///   count on right) above Play All / Shuffle buttons; no inline search bar.
/// - "Select Music Folder" appears ONLY on the initial empty-library welcome
///   screen (and in Settings).
class TracksView extends ConsumerStatefulWidget {
  final bool isDesktop;

  const TracksView({
    super.key,
    required this.isDesktop,
  });

  @override
  ConsumerState<TracksView> createState() => _TracksViewState();
}

class _TracksViewState extends ConsumerState<TracksView> {
  // Normalized column proportions: [Title/Artist, Album, Genre, Duration].
  // Dragging divider `i` strictly trades width only between column `i` and `i+1`.
  List<double> _colFlex = <double>[0.42, 0.28, 0.18, 0.12];
  static const List<double> _minColWidths = <double>[140.0, 80.0, 60.0, 60.0];
  String? _selectedTrackPath;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String? _fastScrollLabel(Track track, TrackSortField field) {
    return switch (field) {
      TrackSortField.title => fastScrollInitial(track.title),
      TrackSortField.artist => fastScrollInitial(track.artistsDisplay),
      TrackSortField.album => fastScrollInitial(track.album),
      TrackSortField.genre => fastScrollInitial(track.genre),
      TrackSortField.duration => null,
    };
  }

  Future<void> _handleSelectFolder(BuildContext context) async {
    final summary =
        await ref.read(libraryProvider.notifier).selectAndScanMusicFolder();
    if (summary != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Scan complete: ${summary.added} added, '
            '${summary.updated} updated, ${summary.skipped} unchanged.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _playTrack(Track track, List<Track> orderedTracks) {
    if (track.fileMissing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This audio file is missing on disk.'),
        ),
      );
      return;
    }
    final playback = ref.read(playbackStateProvider);
    final visiblePaths = orderedTracks.map((t) => t.path).toList();
    ref.read(playbackControllerProvider).playAll(
          visiblePaths,
          shuffle: playback.shuffle,
          startTrackPath: track.path,
        );
  }

  String _sortFieldLabel(TrackSortField field) => switch (field) {
        TrackSortField.title => 'Title',
        TrackSortField.artist => 'Artist',
        TrackSortField.album => 'Album',
        TrackSortField.genre => 'Genre',
        TrackSortField.duration => 'Duration',
      };

  void _showMobileSortSheet(BuildContext context) {
    final lib = ref.read(libraryProvider);
    showSortBottomSheet<TrackSortField>(
      context: context,
      fields: TrackSortField.values,
      labelBuilder: _sortFieldLabel,
      initialField: lib.sortField,
      initialAscending: lib.sortAscending,
      onApply: (field, ascending) {
        ref.read(libraryProvider.notifier).setSort(field, ascending);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final tracks = ref.watch(filteredTracksProvider);
    final playback = ref.watch(playbackStateProvider);
    final selection = ref.watch(trackSelectionProvider);
    final isMultiSelect = selection.isActive;
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final visiblePaths = tracks.map((t) => t.path).toList();
    final favorites = lib.favoritePaths;

    final trackCountLabel =
        '${tracks.length} track${tracks.length == 1 ? '' : 's'}';

    return Column(
      children: [
        // Sub-Toolbar: Desktop vs Mobile (locked during Multi-Select Mode)
        if (tracks.isNotEmpty)
          IgnorePointer(
            ignoring: isMultiSelect,
            child: Opacity(
              opacity: isMultiSelect ? 0.45 : 1.0,
              child: widget.isDesktop
                  ? Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              child: Row(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      final paths = tracks.map((t) => t.path).toList();
                      ref
                          .read(playbackControllerProvider)
                          .playAll(paths, shuffle: false);
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Play All'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.textPrimary,
                      side: BorderSide(color: palette.border),
                    ),
                    onPressed: () {
                      final paths = tracks.map((t) => t.path).toList();
                      ref
                          .read(playbackControllerProvider)
                          .playAll(paths, shuffle: true);
                    },
                    icon: const Icon(Icons.shuffle_rounded, size: 17),
                    label: const Text('Shuffle'),
                  ),
                  const Spacer(),
                  Text(
                    trackCountLabel,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            )
                  : Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Row 1: Tappable Sort Indicator (left) + Track Count (right)
                  Row(
                    children: [
                      GestureDetector(
                        key: const Key('mobile_sort_indicator_button'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _showMobileSortSheet(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                lib.sortAscending
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                size: 16,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _sortFieldLabel(lib.sortField),
                                style: TextStyle(
                                  color: palette.accent,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        trackCountLabel,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Row 2: Play All & Shuffle
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {
                            final paths = tracks.map((t) => t.path).toList();
                            ref
                                .read(playbackControllerProvider)
                                .playAll(paths, shuffle: false);
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Play All'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.textPrimary,
                            side: BorderSide(color: palette.border),
                          ),
                          onPressed: () {
                            final paths = tracks.map((t) => t.path).toList();
                            ref
                                .read(playbackControllerProvider)
                                .playAll(paths, shuffle: true);
                          },
                          icon: const Icon(Icons.shuffle_rounded, size: 17),
                          label: const Text('Shuffle'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ),
          ),

        // Live scanning progress banner (only shown during explicit folder add/rescan)
        if (lib.isScanning)
          Container(
            margin: EdgeInsets.symmetric(
              horizontal: widget.isDesktop ? 20 : 12,
              vertical: 6,
            ),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        lib.scanTotal > 0
                            ? 'Scanning (${lib.scanCurrent} / ${lib.scanTotal}): ${lib.scanCurrentFile}'
                            : 'Discovering audio files...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: lib.scanTotal > 0
                      ? (lib.scanCurrent / lib.scanTotal).clamp(0.0, 1.0)
                      : null,
                  color: palette.accent,
                  backgroundColor: palette.border,
                ),
              ],
            ),
          ),

        // Track list or Empty State
        Expanded(
          child: lib.tracks.isEmpty && !lib.isScanning
              ? _EmptyLibraryState(
                  showSelectFolder: lib.settings.musicFolders.isEmpty,
                  onSelectFolder: () => _handleSelectFolder(context),
                )
              : widget.isDesktop
                  ? _buildDesktopResizableTable(
                      tracks: tracks,
                      visiblePaths: visiblePaths,
                      lib: lib,
                      playback: playback,
                      favorites: favorites,
                      selection: selection,
                    )
                  : AuraFastScrollBar(
                      controller: _scrollController,
                      itemCount: tracks.length,
                      labelBuilder: lib.sortField == TrackSortField.duration
                          ? null
                          : (i) => _fastScrollLabel(tracks[i], lib.sortField),
                      child: ListView.builder(
                        controller: _scrollController,
                        itemExtent: 62.0,

                        padding: const EdgeInsets.only(bottom: 16),
                      itemCount: tracks.length,
                      itemBuilder: (context, index) {
                        final track = tracks[index];
                        final isCurrent =
                            playback.currentTrackPath == track.path;
                        final isFavorited = favorites.contains(track.path);
                        final isMultiSelected = selection.isSelected(track.path);

                        return _MobileTrackRowTile(
                          track: track,
                          isCurrent: isCurrent,
                          isPlaying: isCurrent && playback.isPlaying,
                          isFavorited: isFavorited,
                          isMultiSelectMode: isMultiSelect,
                          isMultiSelected: isMultiSelected,
                          onLongPress: () {
                            if (!isMultiSelect) {
                              selNotifier.toggle(track.path);
                            }
                          },
                          onTap: () {
                            if (isMultiSelect) {
                              selNotifier.toggle(track.path);
                            } else {
                              _playTrack(track, tracks);
                            }
                          },
                        );
                      },
                    ),
                    ),
        ),
      ],
    );
  }

  Widget _buildDesktopResizableTable({
    required List<Track> tracks,
    required List<String> visiblePaths,
    required LibraryState lib,
    required dynamic playback,
    required Set<String> favorites,
    required TrackSelectionState selection,
  }) {
    final palette = context.auraColors;
    final isMultiSelect = selection.isActive;
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalPad = 20.0;
        const actionsWidth = 44.0;
        const dividerW = 12.0;
        final usableW = (constraints.maxWidth -
                horizontalPad * 2 -
                actionsWidth -
                dividerW * 3)
            .clamp(360.0, double.infinity);

        final totalFlex = _colFlex.fold<double>(0.0, (s, v) => s + v);
        final rawW = _colFlex.map((f) => usableW * (f / totalFlex)).toList();
        final titleW = rawW[0];
        final albumW = rawW[1];
        final genreW = rawW[2];
        final durW = rawW[3];

        void resizeAdjacent(int leftIdx, double dx) {
          final pairTotal = rawW[leftIdx] + rawW[leftIdx + 1];
          final minL = _minColWidths[leftIdx];
          final minR = _minColWidths[leftIdx + 1];
          final maxL = (pairTotal - minR).clamp(minL, pairTotal);
          final newLeft = (rawW[leftIdx] + dx).clamp(minL, maxL);
          final actualDelta = newLeft - rawW[leftIdx];
          if (actualDelta == 0.0) return;
          setState(() {
            final next = List<double>.of(rawW);
            next[leftIdx] = newLeft;
            next[leftIdx + 1] = rawW[leftIdx + 1] - actualDelta;
            _colFlex = next.map((w) => w / usableW).toList();
          });
        }

        final firstHeaderLabel =
            lib.sortField == TrackSortField.artist ? 'Artist' : 'Title';
        final firstHeaderActive = lib.sortField == TrackSortField.title ||
            lib.sortField == TrackSortField.artist;

        return Column(
          children: [
            // Sortable & Resizable Column Headers (locked during Multi-Select Mode)
            IgnorePointer(
              ignoring: isMultiSelect,
              child: Opacity(
                opacity: isMultiSelect ? 0.45 : 1.0,
                child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette.border)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: titleW,
                    child: _CleanSortHeader(
                      key: const Key('header_sort_title_artist'),
                      label: firstHeaderLabel,
                      active: firstHeaderActive,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.title),
                    ),
                  ),
                  _ColumnResizeDivider(
                    key: const Key('divider_title_album'),
                    onDragDelta: (dx) => resizeAdjacent(0, dx),
                  ),
                  SizedBox(
                    width: albumW,
                    child: _CleanSortHeader(
                      label: 'Album',
                      active: lib.sortField == TrackSortField.album,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.album),
                    ),
                  ),
                  _ColumnResizeDivider(
                    key: const Key('divider_album_genre'),
                    onDragDelta: (dx) => resizeAdjacent(1, dx),
                  ),
                  SizedBox(
                    width: genreW,
                    child: _CleanSortHeader(
                      label: 'Genre',
                      active: lib.sortField == TrackSortField.genre,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.genre),
                    ),
                  ),
                  _ColumnResizeDivider(
                    key: const Key('divider_genre_duration'),
                    onDragDelta: (dx) => resizeAdjacent(2, dx),
                  ),
                  SizedBox(
                    width: durW,
                    child: _CleanSortHeader(
                      label: 'Duration',
                      active: lib.sortField == TrackSortField.duration,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.duration),
                    ),
                  ),
                  const SizedBox(width: actionsWidth),
                ],
              ),
            ),
              ),
            ),

            // Track Rows
            Expanded(
              child: AuraFastScrollBar(
                controller: _scrollController,
                itemCount: tracks.length,
                labelBuilder: lib.sortField == TrackSortField.duration
                    ? null
                    : (i) => _fastScrollLabel(tracks[i], lib.sortField),
                child: ListView.builder(
                  controller: _scrollController,
                  itemExtent: 56.0,

                  padding: const EdgeInsets.only(bottom: 16),
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  final isCurrent = playback.currentTrackPath == track.path;
                  final isFavorited = favorites.contains(track.path);
                  final isMultiSelected = selection.isSelected(track.path);

                  return _DesktopTrackRowTile(
                    track: track,
                    titleWidth: titleW,
                    albumWidth: albumW,
                    genreWidth: genreW,
                    durationWidth: durW,
                    dividerWidth: dividerW,
                    actionsWidth: actionsWidth,
                    isCurrent: isCurrent,
                    isSelected: _selectedTrackPath == track.path,
                    isMultiSelectMode: isMultiSelect,
                    isMultiSelected: isMultiSelected,
                    isPlaying: isCurrent && (playback.isPlaying as bool),
                    isFavorited: isFavorited,
                    onSelect: () {
                      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed;
                      final isShift = HardwareKeyboard.instance.isShiftPressed;
                      if (isShift) {
                        selNotifier.selectRange(track.path, visiblePaths);
                      } else if (isCtrl || isMultiSelect) {
                        selNotifier.toggle(track.path);
                      } else {
                        setState(() => _selectedTrackPath = track.path);
                      }
                    },
                    onPlay: () {
                      if (isMultiSelect) {
                        selNotifier.toggle(track.path);
                      } else {
                        _playTrack(track, tracks);
                      }
                    },
                  );
                },
              ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Borderless, splash-free column header matching `python/`'s clean header style.
