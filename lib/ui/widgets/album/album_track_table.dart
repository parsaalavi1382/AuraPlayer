import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../library/resizable_table_header.dart';
import 'album_track_table_row.dart';
import 'mobile_album_track_list.dart';

export 'album_track_table_row.dart';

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
                label: 'Title',
                width: cols.titleW,
                isActive: false,
                ascending: true,
                onTap: () {},
              ),
              ResizableTableColumn(
                dividerKey: const Key('album_table_divider_genre_duration'),
                label: 'Genre',
                width: cols.genreW,
                isActive: false,
                ascending: true,
                onTap: () {},
              ),
              ResizableTableColumn(
                label: 'Duration',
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
    final visiblePaths =
        widget.sortedTracks.map((t) => t.path).toList(growable: false);
    final entries = buildAlbumDisplayEntries(widget.sortedTracks);

    if (entries.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              'No tracks in this album',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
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
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final cols = computeAlbumTableColumns(
          totalWidth: constraints.crossAxisExtent,
          genreWidth: widget.genreWidth ?? _genreWidth,
          durationWidth: widget.durationWidth ?? _durationWidth,
        );
        final titleW = cols.titleW;
        final effGenreW = cols.genreW;
        final effDurW = cols.durationW;

        return SliverMainAxisGroup(
          slivers: [
            if (widget.showHeader)
              SliverToBoxAdapter(
                child: DesktopAlbumTableHeaderBar(
                  genreWidth: effGenreW,
                  durationWidth: effDurW,
                  onColumnsResized: (g, d) {
                    setState(() {
                      _genreWidth = g;
                      _durationWidth = d;
                    });
                  },
                ),
              ),
            SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                return switch (entry) {
                  DiscHeaderEntry(:final discNumber) => DiscSectionDivider(
                      discNumber: discNumber,
                      isDesktop: true,
                    ),
                  TrackRowEntry(:final track) => DesktopAlbumTrackRow(
                      track: track,
                      numberWidth: _kNumberColW,
                      titleWidth: titleW,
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
                        final keys =
                            HardwareKeyboard.instance.logicalKeysPressed;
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
                };
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }
}
