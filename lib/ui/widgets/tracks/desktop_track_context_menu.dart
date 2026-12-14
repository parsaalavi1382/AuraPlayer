import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artist/choose_artist_sheet.dart';
import '../genre/choose_genre_sheet.dart';
import '../lyrics/lyrics_editor_modal.dart';
import '../metadata/metadata_editor_modal.dart';
import '../playlist/add_to_playlist_picker.dart';
import 'desktop_properties_window.dart';
import 'mobile_track_action_sheet.dart';

/// Unified, sleek Desktop right-click track context menu matching the clean
/// icon + label aesthetic of `showMobileTrackActionSheet`:
/// - `Go to album` is shown **ONLY** when [showGoToAlbum] is `true` (`Search`).
/// - Includes `Share`, `Properties`, and destructive `Delete from files`.
Future<void> showDesktopTrackContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Track track,
  required Offset globalPosition,
  VoidCallback? onPlay,
  bool showGoToAlbum = false,
  bool showGoToArtist = false,
  bool showGoToGenre = false,
  bool showEditLyrics = true,
  bool hideFavoriteToggle = false,
  String? removeFromPlaylistLabel,
  VoidCallback? onRemoveFromPlaylist,
  VoidCallback? onOpenAlbum,
  VoidCallback? beforeNavigate,
  bool skipEntranceAnimation = false,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true)
      .context
      .findRenderObject() as RenderBox?;
  if (overlay == null) return;

  final palette = context.auraColors;
  final isFav = ref.read(libraryProvider).favoritePaths.contains(track.path);

  PopupMenuItem<String> buildItem(
    String value,
    IconData icon,
    String label, {
    bool destructive = false,
    Color? iconColor,
  }) {
    final fg = destructive ? palette.danger : palette.textPrimary;
    return PopupMenuItem<String>(
      value: value,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(
            icon,
            size: 17,
            color:
                iconColor ?? (destructive ? palette.danger : palette.textSecondary),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  final groups = <List<PopupMenuEntry<String>>>[
    // Group 1: Queue
    [
      buildItem('play_next', Icons.playlist_play_rounded, 'Play next'),
      buildItem('add_queue', Icons.queue_music_rounded, 'Add to queue'),
    ],
    // Group 2: Library & Favorites
    [
      buildItem('add_playlist', Icons.playlist_add_rounded, 'Add to playlist'),
      if (!hideFavoriteToggle)
        buildItem(
          'favorite',
          isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          isFav ? 'Remove from favorites' : 'Add to favorites',
          iconColor: isFav ? palette.danger : null,
        ),
    ],
    // Group 3: Navigation
    [
      if (showGoToAlbum)
        buildItem('go_to_album', Icons.album_outlined, 'Go to album'),
      if (showGoToArtist)
        buildItem('go_to_artist', Icons.person_outline_rounded, 'Go to artist'),
      if (showGoToGenre)
        buildItem('go_to_genre', Icons.category_outlined, 'Go to genre'),
    ],
    // Group 4: Metadata / Sharing
    [
      buildItem('edit_metadata', Icons.edit_outlined, 'Edit metadata'),
      if (showEditLyrics)
        buildItem('edit_lyrics', Icons.edit_note_outlined, 'Edit lyrics'),
      buildItem('properties', Icons.info_outline_rounded, 'Properties'),
      buildItem('share', Icons.share_outlined, 'Share'),
    ],
    // Group 5: Destructive
    [
      if (removeFromPlaylistLabel != null && onRemoveFromPlaylist != null)
        buildItem(
          'remove_from_playlist',
          Icons.playlist_remove_rounded,
          removeFromPlaylistLabel,
        ),
      buildItem(
        'delete',
        Icons.delete_outline_rounded,
        'Delete from files',
        destructive: true,
      ),
    ],
  ];

  final menuItems = <PopupMenuEntry<String>>[];
  for (final group in groups) {
    if (group.isEmpty) continue;
    if (menuItems.isNotEmpty) {
      menuItems.add(const PopupMenuDivider(height: 8));
    }
    menuItems.addAll(group);
  }

  final selected = await showMenu<String>(
    context: context,
    useRootNavigator: true,
    color: palette.surface,
    elevation: 10,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: palette.border),
    ),
    position: RelativeRect.fromRect(
      globalPosition & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: menuItems,
  );

  if (!context.mounted || selected == null) return;
  final ctrl = ref.read(playbackControllerProvider);
  switch (selected) {
    case 'play_next':
      ctrl.playNext(track.path);
    case 'add_queue':
      ctrl.addToQueue(track.path);
    case 'add_playlist':
      await showAddToPlaylistPicker(context, trackPaths: [track.path]);
    case 'go_to_album':
      if (onOpenAlbum != null) {
        onOpenAlbum();
      } else {
        beforeNavigate?.call();
        ref.read(detailNavigationProvider.notifier).openAlbum(
              track.albumKey,
              enableHeroTransition: false,
              skipEntranceAnimation: skipEntranceAnimation,
            );
      }
    case 'go_to_artist':
      await handleMobileGoToArtist(
        context: context,
        ref: ref,
        track: track,
        beforeNavigate: beforeNavigate,
        skipEntranceAnimation: skipEntranceAnimation,
      );
    case 'go_to_genre':
      await handleMobileGoToGenre(
        context: context,
        ref: ref,
        track: track,
        beforeNavigate: beforeNavigate,
        skipEntranceAnimation: skipEntranceAnimation,
      );
    case 'favorite':
      ref.read(libraryProvider.notifier).toggleFavorite(track.path);
    case 'edit_metadata':
      await showMetadataEditorModal(context, track: track);
    case 'edit_lyrics':
      await showLyricsEditorModal(context, track: track);
    case 'share':
      await shareAudioFiles([track.path]);
    case 'properties':
      await showTrackProperties(context, track);
    case 'remove_from_playlist':
      onRemoveFromPlaylist?.call();
    case 'delete':
      await confirmAndDeleteTrackFiles(
        context: context,
        ref: ref,
        paths: [track.path],
      );
  }
}
