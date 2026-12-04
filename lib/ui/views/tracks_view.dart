import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';

/// Primary Tracks Library View with "Select Music Folder", live scan progress,
/// search filtering, column sorting, Play All / Shuffle, and extracted artwork.
class TracksView extends ConsumerWidget {
  final bool isDesktop;

  const TracksView({
    super.key,
    required this.isDesktop,
  });

  Future<void> _handleSelectFolder(
    BuildContext context,
    WidgetRef ref,
  ) async {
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final filteredTracks = ref.watch(filteredTracksProvider);
    final playback = ref.watch(playbackStateProvider);
    final favorites = lib.favoritePaths;

    return Column(
      children: [
        // Action & Search Toolbar
        Padding(
          padding: EdgeInsets.fromLTRB(
            isDesktop ? 20 : 12,
            12,
            isDesktop ? 20 : 12,
            8,
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              SizedBox(
                width: isDesktop ? 280 : double.infinity,
                height: 38,
                child: TextField(
                  onChanged: (q) =>
                      ref.read(libraryProvider.notifier).setSearchQuery(q),
                  style: TextStyle(color: palette.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search tracks, artists, albums...',
                    hintStyle: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: palette.textSecondary,
                    ),
                    filled: true,
                    fillColor: palette.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: palette.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: palette.accent),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (filteredTracks.isNotEmpty) ...[
                    Text(
                      '${filteredTracks.length} track${filteredTracks.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        final paths =
                            filteredTracks.map((t) => t.path).toList();
                        ref
                            .read(playbackControllerProvider)
                            .playAll(paths, shuffle: false);
                      },
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Play All'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.textPrimary,
                        side: BorderSide(color: palette.border),
                      ),
                      onPressed: () {
                        final paths =
                            filteredTracks.map((t) => t.path).toList();
                        ref
                            .read(playbackControllerProvider)
                            .playAll(paths, shuffle: true);
                      },
                      icon: const Icon(Icons.shuffle_rounded, size: 17),
                      label: const Text('Shuffle'),
                    ),
                  ],
                  OutlinedButton.icon(
                    key: const Key('toolbar_select_music_folder_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.accent,
                      side: BorderSide(color: palette.accent),
                    ),
                    onPressed: lib.isScanning
                        ? null
                        : () => _handleSelectFolder(context, ref),
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: const Text('Select Music Folder'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Live scanning progress banner
        if (lib.isScanning)
          Container(
            margin: EdgeInsets.symmetric(
              horizontal: isDesktop ? 20 : 12,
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

        // Desktop Sortable Column Header
        if (isDesktop && filteredTracks.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.border)),
            ),
            child: Row(
              children: [
                const SizedBox(width: 56),
                Expanded(
                  flex: 4,
                  child: _SortHeaderButton(
                    label: 'TITLE',
                    field: TrackSortField.title,
                    currentField: lib.sortField,
                    ascending: lib.sortAscending,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: _SortHeaderButton(
                    label: 'ALBUM',
                    field: TrackSortField.album,
                    currentField: lib.sortField,
                    ascending: lib.sortAscending,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: _SortHeaderButton(
                    label: 'GENRE',
                    field: TrackSortField.genre,
                    currentField: lib.sortField,
                    ascending: lib.sortAscending,
                  ),
                ),
                SizedBox(
                  width: 72,
                  child: _SortHeaderButton(
                    label: 'TIME',
                    field: TrackSortField.duration,
                    currentField: lib.sortField,
                    ascending: lib.sortAscending,
                    alignEnd: true,
                  ),
                ),
                const SizedBox(width: 76),
              ],
            ),
          ),

        // Track list or Empty State
        Expanded(
          child: lib.tracks.isEmpty && !lib.isScanning
              ? _EmptyLibraryState(
                  onSelectFolder: () => _handleSelectFolder(context, ref),
                )
              : filteredTracks.isEmpty
                  ? Center(
                      child: Text(
                        'No tracks match "${lib.searchQuery}".',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: filteredTracks.length,
                      itemBuilder: (context, index) {
                        final track = filteredTracks[index];
                        final isCurrent =
                            playback.currentTrackPath == track.path;
                        final isFavorited = favorites.contains(track.path);

                        return _TrackRowTile(
                          track: track,
                          isDesktop: isDesktop,
                          isCurrent: isCurrent,
                          isPlaying: isCurrent && playback.isPlaying,
                          isFavorited: isFavorited,
                          onTap: () {
                            if (track.fileMissing) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'This audio file is missing on disk.',
                                  ),
                                ),
                              );
                              return;
                            }
                            final visiblePaths =
                                filteredTracks.map((t) => t.path).toList();
                            ref.read(playbackControllerProvider).playAll(
                                  visiblePaths,
                                  shuffle: playback.shuffle,
                                  startTrackPath: track.path,
                                );
                          },
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _SortHeaderButton extends ConsumerWidget {
  final String label;
  final TrackSortField field;
  final TrackSortField currentField;
  final bool ascending;
  final bool alignEnd;

  const _SortHeaderButton({
    required this.label,
    required this.field,
    required this.currentField,
    required this.ascending,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final active = field == currentField;
    final arrow = active ? (ascending ? ' ↑' : ' ↓') : '';

    return InkWell(
      onTap: () => ref.read(libraryProvider.notifier).toggleSort(field),
      child: Align(
        alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(
          '$label$arrow',
          style: TextStyle(
            color: active ? palette.accent : palette.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}

class _TrackRowTile extends ConsumerWidget {
  final Track track;
  final bool isDesktop;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorited;
  final VoidCallback onTap;

  const _TrackRowTile({
    required this.track,
    required this.isDesktop,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorited,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final primaryColor = track.fileMissing
        ? palette.danger
        : (isCurrent ? palette.accent : palette.textPrimary);

    return Material(
      color: isCurrent ? palette.surfaceSelected : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: palette.surfaceHover,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isDesktop ? 20 : 12,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: palette.border.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Row(
            children: [
              ArtworkWidget(
                track: track,
                size: 44,
                borderRadius: 6,
                isPlayingOverlay: isPlaying,
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: primaryColor,
                        fontWeight:
                            isCurrent ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isDesktop
                          ? track.artistsDisplay
                          : '${track.artistsDisplay} • ${track.album}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: track.fileMissing
                            ? palette.danger.withValues(alpha: 0.8)
                            : palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (isDesktop) ...[
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    track.genre.isEmpty ? '—' : track.genre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              SizedBox(
                width: isDesktop ? 72 : 48,
                child: Text(
                  track.formattedDuration,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  isFavorited
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 18,
                  color: isFavorited ? palette.danger : palette.textSecondary,
                ),
                onPressed: () => ref
                    .read(libraryProvider.notifier)
                    .toggleFavorite(track.path),
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
                color: palette.surface,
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
                  PopupMenuItem(
                    value: 'add_queue',
                    child: Text('Add to Queue'),
                  ),
                  PopupMenuItem(
                    value: 'remove',
                    child: Text('Remove from Library'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyLibraryState extends StatelessWidget {
  final VoidCallback onSelectFolder;

  const _EmptyLibraryState({required this.onSelectFolder});

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: palette.surface,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border),
              ),
              child: Icon(
                Icons.library_music_rounded,
                size: 36,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'No music folder selected',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose a local music directory to scan MP3, FLAC, M4A, OGG, and WAV files with embedded album artwork.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              key: const Key('empty_state_select_music_folder_button'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
              ),
              onPressed: onSelectFolder,
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Select Music Folder'),
            ),
          ],
        ),
      ),
    );
  }
}
