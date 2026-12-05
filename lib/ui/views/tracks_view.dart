import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/fast_scroll_bar.dart';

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
  // Resizable desktop column proportions/widths (TITLE | ALBUM | GENRE | DURATION)
  double _titleFlex = 0.42;
  double _albumFlex = 0.28;
  double _genreFlex = 0.18;
  double _durationWidth = 76.0;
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
    final palette = context.auraColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final lib = sheetRef.watch(libraryProvider);
            final notifier = sheetRef.read(libraryProvider.notifier);

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 6),
                      child: Text(
                        'Sort by',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final field in TrackSortField.values)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          notifier.setSort(field, lib.sortAscending);
                          Navigator.of(ctx).pop();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                lib.sortField == field
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 20,
                                color: lib.sortField == field
                                    ? palette.accent
                                    : palette.textSecondary,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _sortFieldLabel(field),
                                style: TextStyle(
                                  color: lib.sortField == field
                                      ? palette.accent
                                      : palette.textPrimary,
                                  fontSize: 14,
                                  fontWeight: lib.sortField == field
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Divider(height: 16, color: palette.border),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              notifier.setSort(lib.sortField, true);
                              Navigator.of(ctx).pop();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: lib.sortAscending
                                    ? palette.surfaceSelected
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 16,
                                    color: lib.sortAscending
                                        ? palette.accent
                                        : palette.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Ascending',
                                    style: TextStyle(
                                      color: lib.sortAscending
                                          ? palette.accent
                                          : palette.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: lib.sortAscending
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              notifier.setSort(lib.sortField, false);
                              Navigator.of(ctx).pop();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: !lib.sortAscending
                                    ? palette.surfaceSelected
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.arrow_downward_rounded,
                                    size: 16,
                                    color: !lib.sortAscending
                                        ? palette.accent
                                        : palette.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Descending',
                                    style: TextStyle(
                                      color: !lib.sortAscending
                                          ? palette.accent
                                          : palette.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: !lib.sortAscending
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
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
                              Text(
                                '${lib.sortAscending ? '↑' : '↓'} ${_sortFieldLabel(lib.sortField)}',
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

        final durW = _durationWidth.clamp(60.0, 130.0);
        final flexPool = (usableW - durW).clamp(240.0, double.infinity);
        final totalFlex = _titleFlex + _albumFlex + _genreFlex;
        final titleW = (flexPool * (_titleFlex / totalFlex)).clamp(140.0, flexPool);
        final albumW = (flexPool * (_albumFlex / totalFlex)).clamp(80.0, flexPool);
        final genreW = (flexPool - titleW - albumW).clamp(60.0, flexPool);

        final firstHeaderLabel =
            lib.sortField == TrackSortField.artist ? 'ARTIST' : 'TITLE';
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
                    onDragDelta: (dx) {
                      setState(() {
                        final delta = dx / flexPool;
                        final nextTitle = (_titleFlex + delta).clamp(0.20, 0.70);
                        final diff = nextTitle - _titleFlex;
                        if (_albumFlex - diff >= 0.12) {
                          _titleFlex = nextTitle;
                          _albumFlex -= diff;
                        }
                      });
                    },
                  ),
                  SizedBox(
                    width: albumW,
                    child: _CleanSortHeader(
                      label: 'ALBUM',
                      active: lib.sortField == TrackSortField.album,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.album),
                    ),
                  ),
                  _ColumnResizeDivider(
                    key: const Key('divider_album_genre'),
                    onDragDelta: (dx) {
                      setState(() {
                        final delta = dx / flexPool;
                        final nextAlbum = (_albumFlex + delta).clamp(0.12, 0.55);
                        final diff = nextAlbum - _albumFlex;
                        if (_genreFlex - diff >= 0.10) {
                          _albumFlex = nextAlbum;
                          _genreFlex -= diff;
                        }
                      });
                    },
                  ),
                  SizedBox(
                    width: genreW,
                    child: _CleanSortHeader(
                      label: 'GENRE',
                      active: lib.sortField == TrackSortField.genre,
                      ascending: lib.sortAscending,
                      onTap: () => ref
                          .read(libraryProvider.notifier)
                          .toggleSort(TrackSortField.genre),
                    ),
                  ),
                  _ColumnResizeDivider(
                    key: const Key('divider_genre_duration'),
                    onDragDelta: (dx) {
                      setState(() {
                        _durationWidth = (_durationWidth - dx).clamp(60.0, 130.0);
                      });
                    },
                  ),
                  SizedBox(
                    width: durW,
                    child: _CleanSortHeader(
                      label: 'DURATION',
                      active: lib.sortField == TrackSortField.duration,
                      ascending: lib.sortAscending,
                      alignEnd: true,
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
class _CleanSortHeader extends StatefulWidget {
  final String label;
  final bool active;
  final bool ascending;
  final bool alignEnd;
  final VoidCallback onTap;

  const _CleanSortHeader({
    super.key,
    required this.label,
    required this.active,
    required this.ascending,
    required this.onTap,
    this.alignEnd = false,
  });

  @override
  State<_CleanSortHeader> createState() => _CleanSortHeaderState();
}

class _CleanSortHeaderState extends State<_CleanSortHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final arrow = widget.active ? (widget.ascending ? '↑ ' : '↓ ') : '';
    final color = widget.active
        ? palette.accent
        : (_hovered ? palette.textPrimary : palette.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Align(
          alignment:
              widget.alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            '$arrow${widget.label}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ),
    );
  }
}

/// Draggable vertical column divider handle between desktop table headers.
class _ColumnResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDragDelta;

  const _ColumnResizeDivider({
    super.key,
    required this.onDragDelta,
  });

  @override
  State<_ColumnResizeDivider> createState() => _ColumnResizeDividerState();
}

class _ColumnResizeDividerState extends State<_ColumnResizeDivider> {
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
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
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

/// Desktop track row matching `python/ui/views/tracks_view.py`:
/// - Hovering the row blurs/dims the cover thumbnail and overlays a Play icon.
/// - Playback triggers ONLY on cover single-click OR row double-click.
class _DesktopTrackRowTile extends ConsumerStatefulWidget {
  final Track track;
  final double titleWidth;
  final double albumWidth;
  final double genreWidth;
  final double durationWidth;
  final double dividerWidth;
  final double actionsWidth;
  final bool isCurrent;
  final bool isSelected;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isPlaying;
  final bool isFavorited;
  final VoidCallback onSelect;
  final VoidCallback onPlay;

  const _DesktopTrackRowTile({
    required this.track,
    required this.titleWidth,
    required this.albumWidth,
    required this.genreWidth,
    required this.durationWidth,
    required this.dividerWidth,
    required this.actionsWidth,
    required this.isCurrent,
    required this.isSelected,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isPlaying,
    required this.isFavorited,
    required this.onSelect,
    required this.onPlay,
  });

  @override
  ConsumerState<_DesktopTrackRowTile> createState() =>
      _DesktopTrackRowTileState();
}

class _DesktopTrackRowTileState extends ConsumerState<_DesktopTrackRowTile> {
  bool _rowHovered = false;

  Future<void> _showDesktopContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    widget.onSelect();
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'play', child: Text('Play')),
        const PopupMenuItem(value: 'play_next', child: Text('Play Next')),
        const PopupMenuItem(value: 'add_queue', child: Text('Add to Queue')),
        PopupMenuItem(
          value: 'favorite',
          child: Text(
            widget.isFavorited ? 'Remove from Favorites' : 'Add to Favorites',
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'details', child: Text('Track Details')),
        const PopupMenuItem(
          value: 'remove',
          child: Text('Remove from Library'),
        ),
      ],
    );

    if (!context.mounted || selected == null) return;
    final ctrl = ref.read(playbackControllerProvider);
    switch (selected) {
      case 'play':
        widget.onPlay();
      case 'play_next':
        ctrl.playNext(widget.track.path);
      case 'add_queue':
        ctrl.addToQueue(widget.track.path);
      case 'favorite':
        ref.read(libraryProvider.notifier).toggleFavorite(widget.track.path);
      case 'details':
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(widget.track.title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Artist: ${widget.track.artistsDisplay}'),
                Text('Album: ${widget.track.album}'),
                if (widget.track.genre.isNotEmpty)
                  Text('Genre: ${widget.track.genre}'),
                Text('Duration: ${formatTrackDuration(widget.track.duration)}'),
                const SizedBox(height: 6),
                Text(
                  widget.track.path,
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      case 'remove':
        ref
            .read(libraryProvider.notifier)
            .removeTrackFromLibrary(widget.track.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final titleColor = widget.track.fileMissing
        ? palette.danger
        : (widget.isCurrent ? palette.accent : palette.textPrimary);

    final bgColor = widget.isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (widget.isCurrent
            ? palette.surfaceSelected
            : (widget.isSelected
                ? palette.surfaceHover
                : (_rowHovered
                    ? palette.surfaceHover.withValues(alpha: 0.7)
                    : Colors.transparent)));

    return MouseRegion(
      cursor: widget.isMultiSelectMode
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _rowHovered = true),
      onExit: (_) => setState(() => _rowHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onDoubleTap: widget.isMultiSelectMode ? null : widget.onPlay,
        onSecondaryTapDown: widget.isMultiSelectMode
            ? null
            : (details) =>
                _showDesktopContextMenu(context, details.globalPosition),
        child: Container(
          color: bgColor,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              // Merged Cover + Title + Artist column
              SizedBox(
                width: widget.titleWidth,
                child: Row(
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: Key('desktop_cover_play_${widget.track.path}'),
                        onTap: widget.onPlay,
                        child: ArtworkWidget(
                          track: widget.track,
                          size: 44,
                          borderRadius: 6,
                          isPlayingOverlay: widget.isPlaying,
                          isHoverPlayOverlay:
                              !widget.isMultiSelectMode && _rowHovered,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: titleColor,
                              fontWeight: widget.isCurrent
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.track.artistsDisplay,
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
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.albumWidth,
                child: Text(
                  widget.track.album,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.genreWidth,
                child: Text(
                  widget.track.genre.isEmpty ? '—' : widget.track.genre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.durationWidth,
                child: Text(
                  formatTrackDuration(widget.track.duration),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12.5),
                ),
              ),
              SizedBox(
                width: widget.actionsWidth,
                child: IgnorePointer(
                  ignoring: widget.isMultiSelectMode,
                  child: Opacity(
                    opacity: widget.isMultiSelectMode ? 0.35 : 1.0,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        icon: Icon(
                          widget.isFavorited
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: widget.isFavorited
                              ? palette.danger
                              : palette.textSecondary,
                        ),
                        tooltip: 'Favorite',
                        onPressed: () => ref
                            .read(libraryProvider.notifier)
                            .toggleFavorite(widget.track.path),
                      ),
                    ),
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

class _MobileTrackRowTile extends ConsumerWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorited;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final VoidCallback onLongPress;
  final VoidCallback onTap;

  const _MobileTrackRowTile({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorited,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.onLongPress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final titleColor = track.fileMissing
        ? palette.danger
        : (isCurrent ? palette.accent : palette.textPrimary);

    final rowBg = isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (isCurrent ? palette.surfaceSelected : Colors.transparent);

    return Material(
      color: rowBg,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              ArtworkWidget(
                track: track,
                size: 46,
                borderRadius: 6,
                isPlayingOverlay: isPlaying,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontWeight:
                            isCurrent ? FontWeight.w600 : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.artistsDisplay} • ${track.album}',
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
              IgnorePointer(
                ignoring: isMultiSelectMode,
                child: Opacity(
                  opacity: isMultiSelectMode ? 0.35 : 1.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 19,
                        icon: Icon(
                          isFavorited
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isFavorited
                              ? palette.danger
                              : palette.textSecondary,
                        ),
                        onPressed: () => ref
                            .read(libraryProvider.notifier)
                            .toggleFavorite(track.path),
                      ),
                      _TrackContextMenuButton(track: track),
                    ],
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

class _TrackContextMenuButton extends ConsumerWidget {
  final Track track;

  const _TrackContextMenuButton({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: Icon(Icons.more_vert_rounded, color: palette.textSecondary),
      onSelected: (action) {
        final ctrl = ref.read(playbackControllerProvider);
        switch (action) {
          case 'play_next':
            ctrl.playNext(track.path);
          case 'add_queue':
            ctrl.addToQueue(track.path);
          case 'remove':
            ref
                .read(libraryProvider.notifier)
                .removeTrackFromLibrary(track.path);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'play_next', child: Text('Play Next')),
        PopupMenuItem(value: 'add_queue', child: Text('Add to Queue')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'remove', child: Text('Remove from Library')),
      ],
    );
  }
}

class _EmptyLibraryState extends StatelessWidget {
  final bool showSelectFolder;
  final VoidCallback onSelectFolder;

  const _EmptyLibraryState({
    required this.showSelectFolder,
    required this.onSelectFolder,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.library_music_outlined,
              size: 64,
              color: palette.textSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No music in your library yet',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              showSelectFolder
                  ? 'Select a local music folder to extract metadata, album art, and synced lyrics.'
                  : 'Add or rescan your music folders in Settings.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
              ),
            ),
            if (showSelectFolder) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('empty_state_select_music_folder_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                onPressed: onSelectFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('Select Music Folder'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
