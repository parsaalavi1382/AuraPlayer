part of '../../views/tracks_view.dart';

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
          case 'go_to_album':
            ref
                .read(detailNavigationProvider.notifier)
                .openAlbum(track.albumKey);
          case 'remove':
            ref
                .read(libraryProvider.notifier)
                .removeTrackFromLibrary(track.path);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'play_next', child: Text('Play Next')),
        PopupMenuItem(value: 'add_queue', child: Text('Add to Queue')),
        PopupMenuItem(value: 'go_to_album', child: Text('Go to Album')),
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
