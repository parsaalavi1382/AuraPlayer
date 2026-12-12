import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import 'tracks/mobile_track_action_sheet.dart';

String resolveAudioMimeType(String filePath) {
  return switch (p.extension(filePath).toLowerCase()) {
    '.mp3' => 'audio/mpeg',
    '.m4a' || '.aac' => 'audio/mp4',
    _ => 'audio/*',
  };
}

enum _SelectionMenuAction {
  playSelected,
  playNext,
  addToQueue,
  addToPlaylist,
  removeFromPlaylist,
  share,
  selectAll,
  deleteFromDevice,
}

/// Shared contextual top bar shown during Track Multi-Select Mode on both
/// Mobile (replacing the AppBar) and Desktop (replacing the top Search Bar).
class TrackSelectionBar extends ConsumerWidget implements PreferredSizeWidget {
  final double height;
  final List<String>? availablePaths;
  final String? removeFromPlaylistLabel;
  final Future<void> Function(List<String> paths)? onRemoveFromPlaylist;

  const TrackSelectionBar({
    super.key,
    this.height = kToolbarHeight,
    this.availablePaths,
    this.removeFromPlaylistLabel,
    this.onRemoveFromPlaylist,
  });

  @override
  Size get preferredSize => Size.fromHeight(height);

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    _SelectionMenuAction action,
  ) async {
    final visiblePaths = availablePaths ??
        ref.read(filteredTracksProvider).map((t) => t.path).toList();
    final selection = ref.read(trackSelectionProvider);
    final selNotifier = ref.read(trackSelectionProvider.notifier);
    final selectedPaths = selection.orderedPaths(visiblePaths);
    if (selectedPaths.isEmpty) {
      selNotifier.clear();
      return;
    }

    final playbackCtrl = ref.read(playbackControllerProvider);

    switch (action) {
      case _SelectionMenuAction.playSelected:
        await playbackCtrl.playAll(selectedPaths, shuffle: false);
        selNotifier.clear();
      case _SelectionMenuAction.playNext:
        await playbackCtrl.playNextTracks(selectedPaths);
        selNotifier.clear();
      case _SelectionMenuAction.addToQueue:
        await playbackCtrl.addTracksToQueue(selectedPaths);
        selNotifier.clear();
      case _SelectionMenuAction.addToPlaylist:
        // Intentionally left as a visible no-op stub to be wired up later.
        break;
      case _SelectionMenuAction.removeFromPlaylist:
        if (onRemoveFromPlaylist != null) {
          await onRemoveFromPlaylist!(selectedPaths);
        }
        selNotifier.clear();
      case _SelectionMenuAction.share:
        final xFiles = <XFile>[];
        final isBatch = selectedPaths.length > 1;
        for (final path in selectedPaths) {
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
        if (xFiles.isNotEmpty) {
          try {
            await SharePlus.instance.share(ShareParams(files: xFiles));
          } catch (_) {}
        }
        selNotifier.clear();
      case _SelectionMenuAction.selectAll:
        selNotifier.selectAll(visiblePaths);
      case _SelectionMenuAction.deleteFromDevice:
        if (!context.mounted) return;
        final count = selectedPaths.length;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogCtx) {
            final palette = dialogCtx.auraColors;
            return AlertDialog(
              title: const Text('Delete files from device'),
              content: Text(
                'Delete $count ${count == 1 ? 'file' : 'files'} permanently from device?',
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
        if (confirmed == true) {
          final deleted = await ref
              .read(libraryProvider.notifier)
              .deleteTrackFilesFromDevice(selectedPaths);
          selNotifier.clear();
          if (context.mounted && deleted > 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Deleted $deleted ${deleted == 1 ? 'file' : 'files'} from device.',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final count = ref.watch(trackSelectionProvider.select((s) => s.count));

    return Material(
      key: const Key('track_selection_bar'),
      color: palette.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const Key('selection_close_button'),
                      style: IconButton.styleFrom(
                        enabledMouseCursor: SystemMouseCursors.click,
                      ),
                      tooltip: 'Cancel selection',
                      icon: Icon(Icons.close_rounded, color: palette.textPrimary),
                      onPressed: () =>
                          ref.read(trackSelectionProvider.notifier).clear(),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$count Selected',
                      key: const Key('selection_count_label'),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (MediaQuery.sizeOf(context).width < 700.0)
                      IconButton(
                        key: const Key('selection_overflow_menu'),
                        tooltip: 'Selection actions',
                        icon: Icon(
                          Icons.more_vert_rounded,
                          color: palette.textPrimary,
                        ),
                        onPressed: () {
                          final visiblePaths = availablePaths ??
                              ref
                                  .read(filteredTracksProvider)
                                  .map((t) => t.path)
                                  .toList();
                          final selectedPaths = ref
                              .read(trackSelectionProvider)
                              .orderedPaths(visiblePaths);
                          if (selectedPaths.isEmpty) return;
                          showMobileMultiSelectActionSheet(
                            context: context,
                            ref: ref,
                            selectedPaths: selectedPaths,
                            removeFromPlaylistLabel: removeFromPlaylistLabel,
                            onRemoveFromPlaylist: onRemoveFromPlaylist,
                          );
                        },
                      )
                    else
                      PopupMenuButton<_SelectionMenuAction>(
                      key: const Key('selection_overflow_menu'),
                      tooltip: 'Selection actions',
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: palette.textPrimary,
                      ),
                      onSelected: (action) => _handleAction(context, ref, action),
                      itemBuilder: (ctx) {
                        final p = ctx.auraColors;
                        return [
                          const PopupMenuItem(
                            value: _SelectionMenuAction.playSelected,
                            child: Text('Play selected'),
                          ),
                          const PopupMenuItem(
                            value: _SelectionMenuAction.playNext,
                            child: Text('Play next'),
                          ),
                          const PopupMenuItem(
                            value: _SelectionMenuAction.addToQueue,
                            child: Text('Add to queue'),
                          ),
                          const PopupMenuItem(
                            value: _SelectionMenuAction.addToPlaylist,
                            child: Text('Add to playlist'),
                          ),
                          const PopupMenuItem(
                            value: _SelectionMenuAction.share,
                            child: Text('Share'),
                          ),
                          const PopupMenuItem(
                            value: _SelectionMenuAction.selectAll,
                            child: Text('Select all'),
                          ),
                          if (removeFromPlaylistLabel != null &&
                              onRemoveFromPlaylist != null)
                            PopupMenuItem(
                              value: _SelectionMenuAction.removeFromPlaylist,
                              child: Text(removeFromPlaylistLabel!),
                            ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: _SelectionMenuAction.deleteFromDevice,
                            child: Text(
                              'Delete files from device',
                              style: TextStyle(color: p.danger),
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: palette.border),
          ],
        ),
      ),
    );
  }
}
