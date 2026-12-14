import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artist/choose_artist_sheet.dart';
import '../artwork_widget.dart';
import '../genre/choose_genre_sheet.dart';
import '../lyrics/lyrics_editor_modal.dart';
import '../metadata/metadata_editor_modal.dart';
import '../playlist/add_to_playlist_picker.dart';
import '../selection_action_bar.dart';
import 'desktop_properties_window.dart';

/// Shares one or more audio files via the OS share sheet (`share_plus`).
Future<void> shareAudioFiles(List<String> paths) async {
  final xFiles = <XFile>[];
  final isBatch = paths.length > 1;
  for (final path in paths) {
    if (await File(path).exists()) {
      xFiles.add(
        XFile(
          path,
          name: p.basename(path),
          mimeType: isBatch ? 'audio/*' : resolveAudioMimeType(path),
        ),
      );
    }
  }
  if (xFiles.isEmpty) return;
  try {
    await SharePlus.instance.share(ShareParams(files: xFiles));
  } catch (_) {}
}

/// Shows a destructive confirmation dialog, permanently deletes [paths] from
/// disk, removes them from SQLite/library, and updates playback/queue state.
Future<bool> confirmAndDeleteTrackFiles({
  required BuildContext context,
  required WidgetRef ref,
  required List<String> paths,
}) async {
  if (paths.isEmpty || !context.mounted) return false;
  final count = paths.length;
  final confirmed = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialogCtx) {
      final palette = dialogCtx.auraColors;
      return AlertDialog(
        title: Text(count == 1 ? 'Delete from files' : 'Delete $count files'),
        content: Text(
          count == 1
              ? 'Are you sure you want to permanently delete this file from your device?'
              : 'Are you sure you want to permanently delete $count files from your device?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      );
    },
  );
  if (confirmed != true) return false;

  final result = await ref
      .read(libraryProvider.notifier)
      .deleteTrackFilesFromDevice(paths);

  if (context.mounted) {
    final String? snackMessage;
    if (result.cancelled) {
      snackMessage = 'Deletion cancelled.';
    } else if (result.hasFailures && result.hasDeleted) {
      snackMessage =
          'Deleted ${result.deletedCount} ${result.deletedCount == 1 ? 'file' : 'files'}; ${result.failedCount} could not be deleted.';
    } else if (result.hasFailures) {
      snackMessage =
          result.errorMessage ?? 'Could not delete selected files.';
    } else if (result.hasDeleted) {
      snackMessage =
          'Deleted ${result.deletedCount} ${result.deletedCount == 1 ? 'file' : 'files'} from device.';
    } else {
      snackMessage = null;
    }

    if (snackMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(snackMessage),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
  return result.hasDeleted;
}

/// Unified Mobile single-track `...` bottom sheet shared across `TracksView`,
/// `AlbumDetailView`, `ArtistDetailView`, `GenreDetailView`, `SearchOverlay`,
/// and `Queue`. Uses `useRootNavigator: true` so `BottomNavBar` never hides.
Future<void> showMobileTrackActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required Track track,
  bool showGoToAlbum = true,
  bool showEditLyrics = true,
  bool hideFavoriteToggle = false,
  String? removeFromPlaylistLabel,
  VoidCallback? onRemoveFromPlaylist,
  VoidCallback? onOpenAlbum,
  VoidCallback? beforeNavigate,
  bool skipEntranceAnimation = false,
}) {
  final palette = context.auraColors;
  final favorites = ref.read(libraryProvider).favoritePaths;
  final isFav = favorites.contains(track.path);
  final ctrl = ref.read(playbackControllerProvider);

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Track header (cover + title + artist)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                child: Row(
                  children: [
                    ArtworkWidget(track: track, size: 44, borderRadius: 6),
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
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artistsDisplay,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: palette.border),
              // Group 1: Queue
              _SheetActionTile(
                icon: Icons.playlist_play_rounded,
                label: 'Play next',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  ctrl.playNext(track.path);
                },
              ),
              _SheetActionTile(
                icon: Icons.queue_music_rounded,
                label: 'Add to queue',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  ctrl.addToQueue(track.path);
                },
              ),
              Divider(height: 1, color: palette.border),
              // Group 2: Library & Favorites
              _SheetActionTile(
                icon: Icons.playlist_add_rounded,
                label: 'Add to playlist',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showAddToPlaylistPicker(context, trackPaths: [track.path]);
                },
              ),
              if (!hideFavoriteToggle)
                _SheetActionTile(
                  icon: isFav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  iconColor: isFav ? palette.danger : null,
                  label: isFav ? 'Remove from favorites' : 'Add to favorites',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    ref
                        .read(libraryProvider.notifier)
                        .toggleFavorite(track.path);
                  },
                ),
              Divider(height: 1, color: palette.border),
              // Group 3: Navigation
              if (showGoToAlbum)
                _SheetActionTile(
                  icon: Icons.album_outlined,
                  label: 'Go to album',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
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
                  },
                ),
              _SheetActionTile(
                icon: Icons.person_outline_rounded,
                label: 'Go to artist',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  handleMobileGoToArtist(
                    context: context,
                    ref: ref,
                    track: track,
                    beforeNavigate: beforeNavigate,
                    skipEntranceAnimation: skipEntranceAnimation,
                  );
                },
              ),
              _SheetActionTile(
                icon: Icons.category_outlined,
                label: 'Go to genre',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  handleMobileGoToGenre(
                    context: context,
                    ref: ref,
                    track: track,
                    beforeNavigate: beforeNavigate,
                    skipEntranceAnimation: skipEntranceAnimation,
                  );
                },
              ),
              Divider(height: 1, color: palette.border),
              // Group 4: Metadata / Sharing
              _SheetActionTile(
                icon: Icons.edit_outlined,
                label: 'Edit metadata',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showMetadataEditorModal(context, track: track);
                },
              ),
              if (showEditLyrics)
                _SheetActionTile(
                  icon: Icons.edit_note_outlined,
                  label: 'Edit lyrics',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    showLyricsEditorModal(context, track: track);
                  },
                ),
              _SheetActionTile(
                icon: Icons.info_outline_rounded,
                label: 'Properties',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showTrackProperties(context, track);
                },
              ),
              _SheetActionTile(
                icon: Icons.share_outlined,
                label: 'Share',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  shareAudioFiles([track.path]);
                },
              ),
              Divider(height: 1, color: palette.border),
              // Group 5: Destructive
              if (removeFromPlaylistLabel != null &&
                  onRemoveFromPlaylist != null)
                _SheetActionTile(
                  icon: Icons.playlist_remove_rounded,
                  label: removeFromPlaylistLabel,
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onRemoveFromPlaylist();
                  },
                ),
              _SheetActionTile(
                icon: Icons.delete_outline_rounded,
                label: 'Delete from files',
                isDestructive: true,
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  confirmAndDeleteTrackFiles(
                    context: context,
                    ref: ref,
                    paths: [track.path],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Unified Mobile Multi-Select `...` action sheet opened from
/// `TrackSelectionBar` on Mobile (`< 700px`).
Future<void> showMobileMultiSelectActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required List<String> selectedPaths,
  List<String> availablePaths = const [],
  String? removeFromPlaylistLabel,
  Future<void> Function(List<String> paths)? onRemoveFromPlaylist,
}) {
  final palette = context.auraColors;
  final ctrl = ref.read(playbackControllerProvider);
  final selNotifier = ref.read(trackSelectionProvider.notifier);
  final count = selectedPaths.length;

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text(
                '$count ${count == 1 ? 'track' : 'tracks'} selected',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                ),
              ),
            ),
            Divider(height: 1, color: palette.border),
            _SheetActionTile(
              icon: Icons.playlist_play_rounded,
              label: 'Play next',
              onTap: () {
                Navigator.of(sheetCtx).pop();
                ctrl.playNextTracks(selectedPaths);
                selNotifier.clear();
              },
            ),
            _SheetActionTile(
              icon: Icons.queue_music_rounded,
              label: 'Add to queue',
              onTap: () {
                Navigator.of(sheetCtx).pop();
                ctrl.addTracksToQueue(selectedPaths);
                selNotifier.clear();
              },
            ),
            Divider(height: 1, color: palette.border),
            _SheetActionTile(
              icon: Icons.playlist_add_rounded,
              label: 'Add to playlist',
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                final added = await showAddToPlaylistPicker(
                  context,
                  trackPaths: selectedPaths,
                );
                if (added) selNotifier.clear();
              },
            ),
            _SheetActionTile(
              icon: Icons.favorite_border_rounded,
              label: 'Add to favorites',
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                final favs = ref.read(libraryProvider).favoritePaths;
                final libNotifier = ref.read(libraryProvider.notifier);
                for (final path in selectedPaths) {
                  if (!favs.contains(path)) {
                    await libNotifier.toggleFavorite(path);
                  }
                }
                selNotifier.clear();
              },
            ),
            _SheetActionTile(
              icon: Icons.share_outlined,
              label: 'Share',
              onTap: () {
                Navigator.of(sheetCtx).pop();
                shareAudioFiles(selectedPaths);
                selNotifier.clear();
              },
            ),
            if (availablePaths.isNotEmpty)
              _SheetActionTile(
                icon: Icons.select_all_rounded,
                label: 'Select all',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  selNotifier.selectAll(availablePaths);
                },
              ),
            Divider(height: 1, color: palette.border),
            if (removeFromPlaylistLabel != null &&
                onRemoveFromPlaylist != null)
              _SheetActionTile(
                icon: Icons.playlist_remove_rounded,
                label: removeFromPlaylistLabel,
                onTap: () async {
                  Navigator.of(sheetCtx).pop();
                  await onRemoveFromPlaylist(selectedPaths);
                  selNotifier.clear();
                },
              ),
            _SheetActionTile(
              icon: Icons.delete_outline_rounded,
              label: 'Delete from files',
              isDestructive: true,
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                await confirmAndDeleteTrackFiles(
                  context: context,
                  ref: ref,
                  paths: selectedPaths,
                );
                selNotifier.clear();
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _SheetActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;
  final Color? iconColor;

  const _SheetActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final fg = isDestructive ? palette.danger : palette.textPrimary;
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -0.5),
      leading: Icon(
        icon,
        size: 20,
        color: iconColor ?? (isDestructive ? palette.danger : palette.textSecondary),
      ),
      title: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      onTap: onTap,
    );
  }
}
