import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import 'album_track_table.dart';

/// Mobile track list for `AlbumDetailView`:
/// Shows disc headers, track `#` (or animated blue equalizer), Title + Artist
/// subtitle, trailing formatted duration, Favorite heart toggle, and `...`
/// context menu with long-press multi-select support.
class MobileAlbumTrackList extends ConsumerWidget {
  final List<AlbumDisplayEntry> entries;
  final ValueChanged<Track> onPlayTrack;

  const MobileAlbumTrackList({
    super.key,
    required this.entries,
    required this.onPlayTrack,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackStateProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final selection = ref.watch(trackSelectionProvider);
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final isMultiSelect = selection.isActive;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in entries)
          switch (entry) {
            DiscHeaderEntry(:final discNumber) => DiscSectionDivider(
                discNumber: discNumber,
                isDesktop: false,
              ),
            TrackRowEntry(:final track) => _MobileAlbumTrackRow(
                track: track,
                isCurrent: playback.currentTrackPath == track.path,
                isPlaying: playback.currentTrackPath == track.path &&
                    playback.isPlaying,
                isFavorited: favorites.contains(track.path),
                isMultiSelectMode: isMultiSelect,
                isMultiSelected: selection.isSelected(track.path),
                onTap: () {
                  if (isMultiSelect) {
                    selNotifier.toggle(track.path);
                  } else {
                    onPlayTrack(track);
                  }
                },
                onLongPress: () => selNotifier.toggle(track.path),
                onToggleFavorite: () => ref
                    .read(libraryProvider.notifier)
                    .toggleFavorite(track.path),
              ),
          },
        SizedBox(height: MediaQuery.viewPaddingOf(context).bottom + 92.0),
      ],
    );
  }
}

class _MobileAlbumTrackRow extends ConsumerWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorited;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;

  const _MobileAlbumTrackRow({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorited,
    required this.isMultiSelectMode,
    required this.isMultiSelected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final titleColor = track.fileMissing
        ? palette.danger
        : (isCurrent ? palette.accent : palette.textPrimary);

    final bgColor = isMultiSelected
        ? palette.accent.withValues(alpha: 0.22)
        : (isCurrent ? palette.surfaceSelected : Colors.transparent);

    return Material(
      color: bgColor,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Center(
                  child: isPlaying
                      ? PlayingEqualizerBars(
                          color: palette.accent,
                          size: 15,
                        )
                      : Text(
                          track.trackNumber != null
                              ? '${track.trackNumber}'
                              : '-',
                          style: TextStyle(
                            color: isCurrent
                                ? palette.accent
                                : palette.textSecondary,
                            fontSize: 13,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.artistsDisplay} • ${formatTrackDuration(track.duration)}',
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
              if (!isMultiSelectMode) ...[
                const SizedBox(width: 4),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 34,
                  ),
                  icon: Icon(
                    isFavorited
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 18,
                    color: isFavorited
                        ? palette.danger
                        : palette.textSecondary,
                  ),
                  onPressed: onToggleFavorite,
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: palette.textSecondary,
                  ),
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
                    PopupMenuItem(
                      value: 'play_next',
                      child: Text('Play Next'),
                    ),
                    PopupMenuItem(
                      value: 'add_queue',
                      child: Text('Add to Queue'),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text('Remove from Library'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
