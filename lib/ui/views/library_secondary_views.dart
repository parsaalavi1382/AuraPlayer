import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../widgets/artwork_widget.dart';

/// Derived Albums grid view (`album::primaryArtist`).
class AlbumsView extends ConsumerWidget {
  const AlbumsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final albums = ref.watch(albumGroupsProvider);

    if (albums.isEmpty) {
      return Center(
        child: Text(
          'No albums yet. Select a music folder to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.76,
      ),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final artTrack = album.representativeArtworkTrack;

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            final paths = album.tracks.map((t) => t.path).toList();
            ref.read(playbackControllerProvider).playAll(paths);
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => ArtworkWidget(
                      track: artTrack,
                      size: box.biggest.shortestSide,
                      borderRadius: 8,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  album.albumName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${album.albumArtists.join(', ')} • ${album.tracks.length} tracks',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Derived Artists list view powered by multi-artist tag splitting.
class ArtistsView extends ConsumerWidget {
  const ArtistsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final artists = ref.watch(artistGroupsProvider);

    if (artists.isEmpty) {
      return Center(
        child: Text(
          'No artists yet. Select a music folder to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: artists.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: palette.border),
      itemBuilder: (context, index) {
        final artist = artists[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: palette.surfaceSelected,
            child: Text(
              artist.name.characters.first.toUpperCase(),
              style: TextStyle(
                color: palette.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          title: Text(
            artist.name,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
          trailing: IconButton(
            icon: Icon(Icons.play_circle_fill_rounded, color: palette.accent),
            tooltip: 'Play Artist',
            onPressed: () {
              final paths = artist.tracks.map((t) => t.path).toList();
              ref.read(playbackControllerProvider).playAll(paths);
            },
          ),
          onTap: () {
            final paths = artist.tracks.map((t) => t.path).toList();
            ref.read(playbackControllerProvider).playAll(paths);
          },
        );
      },
    );
  }
}

/// Derived Genres list view powered by `genreGroupsProvider`.
class GenresView extends ConsumerWidget {
  const GenresView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final genres = ref.watch(genreGroupsProvider);

    if (genres.isEmpty) {
      return Center(
        child: Text(
          'No genres yet. Select a music folder in Settings to populate your library.',
          style: TextStyle(color: palette.textSecondary),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: genres.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: palette.border),
      itemBuilder: (context, index) {
        final genre = genres[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: palette.surfaceSelected,
            child: Icon(
              Icons.category_rounded,
              color: palette.accent,
              size: 18,
            ),
          ),
          title: Text(
            genre.name,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
          trailing: IconButton(
            icon: Icon(Icons.play_circle_fill_rounded, color: palette.accent),
            tooltip: 'Play Genre',
            onPressed: () {
              final paths = genre.tracks.map((t) => t.path).toList();
              ref.read(playbackControllerProvider).playAll(paths);
            },
          ),
          onTap: () {
            final paths = genre.tracks.map((t) => t.path).toList();
            ref.read(playbackControllerProvider).playAll(paths);
          },
        );
      },
    );
  }
}

/// Smart & Custom Playlists view matching `python/ui/views/playlists_view.py`.
class PlaylistsView extends ConsumerWidget {
  const PlaylistsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);

    final favTracks = lib.tracks
        .where((t) => lib.favoritePaths.contains(t.path))
        .toList();
    final recentPlayed = lib.tracks
        .where((t) => t.lastPlayed != null)
        .toList()
      ..sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!));
    final mostPlayed = lib.tracks.where((t) => t.playCount > 0).toList()
      ..sort((a, b) => b.playCount.compareTo(a.playCount));

    final customPlaylists =
        lib.playlists.where((p) => !SmartPlaylistIds.isSmart(p.id)).toList();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'SMART PLAYLISTS',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _promptCreatePlaylist(context, ref),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New Playlist'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _SmartCard(
              title: 'Favorites',
              icon: Icons.favorite_rounded,
              tracks: favTracks,
              accent: palette.danger,
            ),
            _SmartCard(
              title: 'Recently Played',
              icon: Icons.history_rounded,
              tracks: recentPlayed,
              accent: palette.accent,
            ),
            _SmartCard(
              title: 'Most Played',
              icon: Icons.trending_up_rounded,
              tracks: mostPlayed,
              accent: Colors.tealAccent.shade700,
            ),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          'CUSTOM PLAYLISTS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        if (customPlaylists.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No custom playlists created yet.',
              style: TextStyle(color: palette.textSecondary),
            ),
          )
        else
          ...customPlaylists.map(
            (pl) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.queue_music_rounded, color: palette.accent),
              title: Text(
                pl.name,
                style: TextStyle(color: palette.textPrimary),
              ),
              subtitle: Text(
                '${pl.trackPaths.length} tracks',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              trailing: IconButton(
                icon: Icon(Icons.delete_outline, color: palette.textSecondary),
                onPressed: () =>
                    ref.read(libraryProvider.notifier).deletePlaylist(pl.id),
              ),
              onTap: pl.trackPaths.isNotEmpty
                  ? () => ref
                      .read(playbackControllerProvider)
                      .playAll(pl.trackPaths)
                  : null,
            ),
          ),
      ],
    );
  }

  Future<void> _promptCreatePlaylist(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final textCtrl = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Playlist'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != null && created.trim().isNotEmpty) {
      await ref.read(libraryProvider.notifier).createPlaylist(created);
    }
  }
}

class _SmartCard extends ConsumerWidget {
  final String title;
  final IconData icon;
  final List<Track> tracks;
  final Color accent;

  const _SmartCard({
    required this.title,
    required this.icon,
    required this.tracks,
    required this.accent,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: tracks.isNotEmpty
          ? () => ref
              .read(playbackControllerProvider)
              .playAll(tracks.map((t) => t.path).toList())
          : null,
      child: Container(
        width: 220,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${tracks.length} tracks',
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
    );
  }
}

/// Settings view: Music Folders, Theme Selector (4 palettes), and Artist Separators.
class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'MUSIC FOLDERS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
              ),
              onPressed:
                  lib.isScanning ? null : notifier.selectAndScanMusicFolder,
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Select Music Folder'),
            ),
            if (lib.settings.musicFolders.isNotEmpty)
              OutlinedButton.icon(
                onPressed: lib.isScanning ? null : notifier.rescanAllFolders,
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Sync Now'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (lib.settings.musicFolders.isEmpty)
          Text(
            'No folders added yet.',
            style: TextStyle(color: palette.textSecondary, fontSize: 13),
          )
        else
          ...lib.settings.musicFolders.map(
            (folder) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.folder_rounded, color: palette.accent),
                title: Text(
                  folder,
                  style: TextStyle(color: palette.textPrimary, fontSize: 13),
                ),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline, color: palette.danger),
                  tooltip: 'Remove folder from library',
                  onPressed: () => notifier.removeMusicFolder(folder),
                ),
              ),
            ),
          ),

        const SizedBox(height: 28),
        Text(
          'VISUAL THEME',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: AuraPalette.all.map((p) {
            final selected = lib.settings.theme == p.key;
            return ChoiceChip(
              label: Text(p.label),
              selected: selected,
              onSelected: (_) => notifier.setTheme(p.key),
            );
          }).toList(),
        ),

        const SizedBox(height: 28),
        Text(
          'MULTI-ARTIST SEPARATORS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Active separators automatically split collaborating artists during folder scans.',
          style: TextStyle(color: palette.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: lib.settings.artistSeparators.map((sep) {
            final enabled = !lib.settings.disabledSeparators.contains(sep);
            return FilterChip(
              label: Text(sep),
              selected: enabled,
              onSelected: (_) => notifier.toggleArtistSeparator(sep),
            );
          }).toList(),
        ),
      ],
    );
  }
}
