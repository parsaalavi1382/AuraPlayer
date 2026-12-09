import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../library/resizable_table_header.dart';
import 'mobile_album_track_list.dart';

/// Sorts an album's tracks naturally by `discNumber` ascending, then
/// `trackNumber` ascending (untagged track numbers sort last), then `title`.
List<Track> sortAlbumTracksNaturally(List<Track> tracks) {
  final sorted = List<Track>.of(tracks);
  sorted.sort((a, b) {
    final discCmp = a.discNumber.compareTo(b.discNumber);
    if (discCmp != 0) return discCmp;
    final aNum = a.trackNumber ?? 1 << 30;
    final bNum = b.trackNumber ?? 1 << 30;
    final numCmp = aNum.compareTo(bNum);
    if (numCmp != 0) return numCmp;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return sorted;
}

/// Flattened display entry for [AlbumTrackTable] and [MobileAlbumTrackList].
sealed class AlbumDisplayEntry {
  const AlbumDisplayEntry();
}

class DiscHeaderEntry extends AlbumDisplayEntry {
  final int discNumber;
  const DiscHeaderEntry(this.discNumber);
}

class TrackRowEntry extends AlbumDisplayEntry {
  final Track track;
  const TrackRowEntry(this.track);
}

List<AlbumDisplayEntry> buildAlbumDisplayEntries(List<Track> sortedTracks) {
  final entries = <AlbumDisplayEntry>[];
  int? currentDisc;
  for (final t in sortedTracks) {
    final disc = t.discNumber > 0 ? t.discNumber : 1;
    if (disc != currentDisc) {
      currentDisc = disc;
      entries.add(DiscHeaderEntry(disc));
    }
    entries.add(TrackRowEntry(t));
  }
  return entries;
}

/// Computes clamped column widths (`titleW`, `genreW`, `durationW`) for the
/// Desktop album track table so both the sticky [DesktopAlbumTableHeaderBar]
/// and [AlbumTrackTable] body rows stay strictly aligned.
({double titleW, double genreW, double durationW}) computeAlbumTableColumns({
  required double totalWidth,
  required double genreWidth,
  required double durationWidth,
}) {
  const numberW = 44.0;
  const trailingHeartW = 44.0;
  const dividerW = 12.0;
  final rawUsable = totalWidth - 36.0 - (dividerW * 3) - trailingHeartW;
  final usableW = rawUsable > 0 ? rawUsable : 0.0;

  final maxGenre = (usableW - numberW - 160.0 - 64.0).clamp(0.0, 260.0);
  final minGenre = maxGenre >= 90.0 ? 90.0 : 0.0;
  final effGenreW = genreWidth.clamp(minGenre, maxGenre);
  final maxDur = (usableW - numberW - 160.0 - effGenreW).clamp(0.0, 140.0);
  final minDur = maxDur >= 64.0 ? 64.0 : 0.0;
  final effDurW = durationWidth.clamp(minDur, maxDur);
  final titleW = (usableW - numberW - effGenreW - effDurW).clamp(0.0, usableW);
  return (titleW: titleW, genreW: effGenreW, durationW: effDurW);
}

/// Sticky Desktop table column header bar (`# | TITLE | GENRE | DURATION`)
/// pinned directly beneath the 64px top bar in `AlbumDetailView`.
class DesktopAlbumTableHeaderBar extends StatelessWidget {
  final double genreWidth;
  final double durationWidth;
  final void Function(double nextGenreW, double nextDurationW) onColumnsResized;

  const DesktopAlbumTableHeaderBar({
    super.key,
    required this.genreWidth,
    required this.durationWidth,
    required this.onColumnsResized,
  });

  static const double _kNumberColW = 44.0;
  static const double _kTrailingHeartW = 44.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = computeAlbumTableColumns(
          totalWidth: constraints.maxWidth,
          genreWidth: genreWidth,
          durationWidth: durationWidth,
        );

        void resizeAdjacent(int leftIdx, double dx) {
          final next = computeBidirectionalAdjacentResize(
            currentWidths: [_kNumberColW, cols.titleW, cols.genreW, cols.durationW],
            minWidths: const [_kNumberColW, 160.0, 90.0, 64.0],
            maxWidths: const [_kNumberColW, double.infinity, 260.0, 140.0],
            leftIndex: leftIdx,
            deltaX: dx,
          );
          if (next == null) return;
          onColumnsResized(next[2], next[3]);
        }

        return Container(
          key: const Key('desktop_album_sticky_column_header'),
          height: 36,
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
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
                label: '#',
                width: _kNumberColW,
                isActive: false,
                ascending: true,
                alignment: MainAxisAlignment.center,
                onTap: () {},
              ),
              ResizableTableColumn(
                dividerKey: const Key('album_table_divider_title_genre'),
                label: 'TITLE',
                width: cols.titleW,
                isActive: false,
                ascending: true,
                onTap: () {},
              ),
              ResizableTableColumn(
                dividerKey: const Key('album_table_divider_genre_duration'),
                label: 'GENRE',
                width: cols.genreW,
                isActive: false,
                ascending: true,
                onTap: () {},
              ),
              ResizableTableColumn(
                label: 'DURATION',
                width: cols.durationW,
                isActive: false,
                ascending: true,
                onTap: () {},
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Multi-disc track table / list for `AlbumDetailView`:
/// - Desktop: `ResizableTableHeaderRow` (`#`, `TITLE`, `GENRE`, `DURATION`,
///   trailing Favorite heart), animated blue equalizer on active playing track,
///   single/double-click playback, right-click context menu, Ctrl/Shift
///   multi-select integrated with `SelectionActionBar`.
/// - Mobile: Compact rows with `#` / active equalizer, Title + Artist subtitle,
///   Favorite toggle, `...` context menu, and long-press multi-select.
class AlbumTrackTable extends ConsumerStatefulWidget {
  final List<Track> sortedTracks;
  final bool isDesktop;
  final bool showHeader;
  final double? genreWidth;
  final double? durationWidth;
  final ValueChanged<Track> onPlayTrack;

  const AlbumTrackTable({
    super.key,
    required this.sortedTracks,
    required this.isDesktop,
    this.showHeader = true,
    this.genreWidth,
    this.durationWidth,
    required this.onPlayTrack,
  });

  @override
  ConsumerState<AlbumTrackTable> createState() => _AlbumTrackTableState();
}

class _AlbumTrackTableState extends ConsumerState<AlbumTrackTable> {
  // Normalized column widths for [#, TITLE, GENRE, DURATION].
  double _genreWidth = 150.0;
  double _durationWidth = 86.0;
  String? _focusedTrackPath;

  static const double _kNumberColW = 44.0;
  static const double _kTrailingHeartW = 44.0;
  static const double _kDividerW = 12.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final playback = ref.watch(playbackStateProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final selection = ref.watch(trackSelectionProvider);
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final isMultiSelect = selection.isActive;
    final visiblePaths =
        widget.sortedTracks.map((t) => t.path).toList(growable: false);
    final entries = buildAlbumDisplayEntries(widget.sortedTracks);

    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(
            'No tracks in this album',
            style: TextStyle(color: palette.textSecondary, fontSize: 13),
          ),
        ),
      );
    }

    if (!widget.isDesktop) {
      return MobileAlbumTrackList(
        entries: entries,
        onPlayTrack: widget.onPlayTrack,
      );
    }

    // Desktop table with optional ResizableTableHeaderRow
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = computeAlbumTableColumns(
          totalWidth: constraints.maxWidth,
          genreWidth: widget.genreWidth ?? _genreWidth,
          durationWidth: widget.durationWidth ?? _durationWidth,
        );
        final titleW = cols.titleW;
        final effGenreW = cols.genreW;
        final effDurW = cols.durationW;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHeader)
              DesktopAlbumTableHeaderBar(
                genreWidth: effGenreW,
                durationWidth: effDurW,
                onColumnsResized: (g, d) {
                  setState(() {
                    _genreWidth = g;
                    _durationWidth = d;
                  });
                },
              ),
            for (final entry in entries)
              switch (entry) {
                DiscHeaderEntry(:final discNumber) => DiscSectionDivider(
                    discNumber: discNumber,
                    isDesktop: true,
                  ),
                TrackRowEntry(:final track) => _DesktopAlbumTrackRow(
                    track: track,
                    numberWidth: _kNumberColW,
                    titleWidth: titleW,
                    genreWidth: effGenreW,
                    durationWidth: effDurW,
                    dividerWidth: _kDividerW,
                    trailingWidth: _kTrailingHeartW,
                    isCurrent: playback.currentTrackPath == track.path,
                    isPlaying: playback.currentTrackPath == track.path &&
                        playback.isPlaying,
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
                    onToggleFavorite: () => ref
                        .read(libraryProvider.notifier)
                        .toggleFavorite(track.path),
                  ),
              },
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class DiscSectionDivider extends StatelessWidget {
  final int discNumber;
  final bool isDesktop;

  const DiscSectionDivider({
    super.key,
    required this.discNumber,
    required this.isDesktop,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 20 : 16,
        16,
        isDesktop ? 16 : 16,
        6,
      ),
      child: Row(
        children: [
          Icon(
            Icons.album_outlined,
            size: 16,
            color: palette.textSecondary,
          ),
          const SizedBox(width: 8),
          Text(
            'Disc $discNumber',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Divider(
              height: 1,
              color: palette.border.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopAlbumTrackRow extends ConsumerStatefulWidget {
  final Track track;
  final double numberWidth;
  final double titleWidth;
  final double genreWidth;
  final double durationWidth;
  final double dividerWidth;
  final double trailingWidth;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFocused;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final bool isFavorited;
  final VoidCallback onSelect;
  final VoidCallback onPlay;
  final VoidCallback onToggleFavorite;

  const _DesktopAlbumTrackRow({
    required this.track,
    required this.numberWidth,
    required this.titleWidth,
    required this.genreWidth,
    required this.durationWidth,
    required this.dividerWidth,
    required this.trailingWidth,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFocused,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.isFavorited,
    required this.onSelect,
    required this.onPlay,
    required this.onToggleFavorite,
  });

  @override
  ConsumerState<_DesktopAlbumTrackRow> createState() =>
      _DesktopAlbumTrackRowState();
}

class _DesktopAlbumTrackRowState extends ConsumerState<_DesktopAlbumTrackRow> {
  bool _hovered = false;

  Future<void> _showContextMenu(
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
        widget.onToggleFavorite();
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
            : (widget.isFocused
                ? palette.surfaceHover
                : (_hovered
                    ? palette.surfaceHover.withValues(alpha: 0.7)
                    : Colors.transparent)));

    Widget leadingIndicator;
    if (widget.isPlaying) {
      leadingIndicator = PlayingEqualizerBars(
        color: palette.accent,
        size: 15,
      );
    } else if (_hovered && !widget.isMultiSelectMode) {
      leadingIndicator = InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onPlay,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(
            Icons.play_arrow_rounded,
            size: 19,
            color: palette.accent,
          ),
        ),
      );
    } else {
      leadingIndicator = Text(
        widget.track.trackNumber != null ? '${widget.track.trackNumber}' : '-',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: widget.isCurrent ? palette.accent : palette.textSecondary,
          fontSize: 13,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    return MouseRegion(
      cursor: widget.isMultiSelectMode
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onDoubleTap: widget.isMultiSelectMode ? null : widget.onPlay,
        onSecondaryTapDown: widget.isMultiSelectMode
            ? null
            : (details) => _showContextMenu(context, details.globalPosition),
        child: Container(
          height: 52,
          color: bgColor,
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
          child: Row(
            children: [
              SizedBox(
                width: widget.numberWidth,
                child: Align(
                  alignment: Alignment.center,
                  child: leadingIndicator,
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.titleWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.track.artistsDisplay,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.genreWidth,
                child: Text(
                  widget.track.genre.isNotEmpty ? widget.track.genre : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ),
              SizedBox(width: widget.dividerWidth),
              SizedBox(
                width: widget.durationWidth,
                child: Text(
                  formatTrackDuration(widget.track.duration),
                  maxLines: 1,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              SizedBox(
                width: widget.trailingWidth,
                child: Center(
                  child: IconButton(
                    tooltip: widget.isFavorited
                        ? 'Remove from Favorites'
                        : 'Add to Favorites',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    icon: Icon(
                      widget.isFavorited
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 18,
                      color: widget.isFavorited
                          ? palette.danger
                          : (_hovered
                              ? palette.textSecondary
                              : palette.textSecondary.withValues(alpha: 0.45)),
                    ),
                    onPressed: widget.isMultiSelectMode
                        ? null
                        : widget.onToggleFavorite,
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
