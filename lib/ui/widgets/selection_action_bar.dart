import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../core/providers/app_providers.dart';
import '../theme/aura_theme.dart';
import 'playlist/add_to_playlist_picker.dart';
import 'tracks/mobile_track_action_sheet.dart';

String resolveAudioMimeType(String filePath) {
  return switch (p.extension(filePath).toLowerCase()) {
    '.mp3' => 'audio/mpeg',
    '.m4a' || '.aac' => 'audio/mp4',
    _ => 'audio/*',
  };
}

enum _SelectionMenuAction {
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
      case _SelectionMenuAction.playNext:
        await playbackCtrl.playNextTracks(selectedPaths);
        selNotifier.clear();
      case _SelectionMenuAction.addToQueue:
        await playbackCtrl.addTracksToQueue(selectedPaths);
        selNotifier.clear();
      case _SelectionMenuAction.addToPlaylist:
        if (!context.mounted) return;
        final added = await showAddToPlaylistPicker(
          context,
          trackPaths: selectedPaths,
        );
        if (added) selNotifier.clear();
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
        await confirmAndDeleteTrackFiles(
          context: context,
          ref: ref,
          paths: selectedPaths,
        );
        selNotifier.clear();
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
        child: Container(
          height: height,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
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
                      availablePaths: visiblePaths,
                      removeFromPlaylistLabel: removeFromPlaylistLabel,
                      onRemoveFromPlaylist: onRemoveFromPlaylist,
                    );
                  },
                )
              else
                PopupMenuButton<_SelectionMenuAction>(
                  key: const Key('selection_overflow_menu'),
                  tooltip: 'Selection actions',
                  color: palette.surface,
                  elevation: 10,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: palette.border),
                  ),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: palette.textPrimary,
                  ),
                  onSelected: (action) => _handleAction(context, ref, action),
                  itemBuilder: (ctx) {
                    final p = ctx.auraColors;
                    PopupMenuItem<_SelectionMenuAction> buildItem(
                      _SelectionMenuAction value,
                      IconData icon,
                      String label, {
                      bool destructive = false,
                    }) {
                      final fg = destructive ? p.danger : p.textPrimary;
                      return PopupMenuItem<_SelectionMenuAction>(
                        value: value,
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            Icon(
                              icon,
                              size: 17,
                              color: destructive ? p.danger : p.textSecondary,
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

                    return [
                      buildItem(
                        _SelectionMenuAction.playNext,
                        Icons.playlist_play_rounded,
                        'Play next',
                      ),
                      buildItem(
                        _SelectionMenuAction.addToQueue,
                        Icons.queue_music_rounded,
                        'Add to queue',
                      ),
                      const PopupMenuDivider(height: 8),
                      buildItem(
                        _SelectionMenuAction.addToPlaylist,
                        Icons.playlist_add_rounded,
                        'Add to playlist',
                      ),
                      buildItem(
                        _SelectionMenuAction.share,
                        Icons.share_outlined,
                        'Share',
                      ),
                      buildItem(
                        _SelectionMenuAction.selectAll,
                        Icons.select_all_rounded,
                        'Select all',
                      ),
                      const PopupMenuDivider(height: 8),
                      if (removeFromPlaylistLabel != null &&
                          onRemoveFromPlaylist != null)
                        buildItem(
                          _SelectionMenuAction.removeFromPlaylist,
                          Icons.playlist_remove_rounded,
                          removeFromPlaylistLabel!,
                        ),
                      buildItem(
                        _SelectionMenuAction.deleteFromDevice,
                        Icons.delete_outline_rounded,
                        'Delete files from device',
                        destructive: true,
                      ),
                    ];
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
