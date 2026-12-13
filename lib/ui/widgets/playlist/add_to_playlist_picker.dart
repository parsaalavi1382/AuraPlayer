import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/playlist.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import 'create_playlist_dialog.dart';
import 'playlist_cover_artwork.dart';

/// Opens the responsive **Add to Playlist** picker across Desktop & Mobile:
/// - **Desktop (`>= 700px`):** centered compact `Dialog` (`maxWidth: 420`,
///   `maxHeight: 520`).
/// - **Mobile (`< 700px`):** `showModalBottomSheet` (`isScrollControlled: true`,
///   `useSafeArea: true`).
///
/// Returns `true` if tracks were added to one or more playlists, or `false` if
/// cancelled.
Future<bool> showAddToPlaylistPicker(
  BuildContext context, {
  required List<String> trackPaths,
}) async {
  if (trackPaths.isEmpty || !context.mounted) return false;
  final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

  bool? result;
  if (isDesktop) {
    result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.auraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.auraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
          child: _AddToPlaylistPickerBody(
            trackPaths: trackPaths,
            isMobileSheet: false,
          ),
        ),
      ),
    );
  } else {
    result = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.auraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final media = MediaQuery.of(ctx);
        return Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: media.size.height * 0.78),
            child: _AddToPlaylistPickerBody(
              trackPaths: trackPaths,
              isMobileSheet: true,
            ),
          ),
        );
      },
    );
  }
  return result == true;
}

class _AddToPlaylistPickerBody extends ConsumerStatefulWidget {
  final List<String> trackPaths;
  final bool isMobileSheet;

  const _AddToPlaylistPickerBody({
    required this.trackPaths,
    required this.isMobileSheet,
  });

  @override
  ConsumerState<_AddToPlaylistPickerBody> createState() =>
      _AddToPlaylistPickerBodyState();
}

class _AddToPlaylistPickerBodyState
    extends ConsumerState<_AddToPlaylistPickerBody> {
  final Set<String> _selectedIds = <String>{};
  bool _submitting = false;

  void _toggleSelection(String playlistId) {
    setState(() {
      if (!_selectedIds.remove(playlistId)) {
        _selectedIds.add(playlistId);
      }
    });
  }

  Future<void> _handleCreateNewPlaylist() async {
    if (_submitting) return;
    final name = await showCreatePlaylistDialog(context);
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ref.read(libraryProvider.notifier).createPlaylist(name);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _handleConfirm(List<Playlist> allCustomPlaylists) async {
    if (_submitting || _selectedIds.isEmpty) return;
    setState(() => _submitting = true);
    final notifier = ref.read(libraryProvider.notifier);

    var totalAdded = 0;
    var totalDuplicates = 0;
    final targetNames = <String>[];

    for (final pl in allCustomPlaylists) {
      if (!_selectedIds.contains(pl.id)) continue;
      targetNames.add(pl.name);
      final res = await notifier.addTracksToPlaylist(pl.id, widget.trackPaths);
      totalAdded += res.addedCount;
      totalDuplicates += res.duplicateCount;
    }

    if (!mounted) return;
    final String summary;
    if (targetNames.length == 1) {
      final target = targetNames.first;
      if (totalAdded == 0 && totalDuplicates > 0) {
        summary = 'Already in "$target"';
      } else if (totalDuplicates > 0) {
        summary =
            'Added $totalAdded ${totalAdded == 1 ? 'track' : 'tracks'} to "$target" ($totalDuplicates skipped)';
      } else if (widget.trackPaths.length == 1) {
        summary = 'Added to "$target"';
      } else {
        summary = 'Added $totalAdded tracks to "$target"';
      }
    } else if (totalAdded == 0) {
      summary = 'Already in selected playlists';
    } else if (totalDuplicates > 0) {
      summary =
          'Added $totalAdded ${totalAdded == 1 ? 'track' : 'tracks'} across ${targetNames.length} playlists ($totalDuplicates skipped)';
    } else {
      summary = 'Added to ${targetNames.length} playlists';
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(summary),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final customPlaylists = lib.playlists
        .where((p) => !SmartPlaylistIds.isSmart(p.id))
        .toList(growable: false);

    final isSingleTrack = widget.trackPaths.length == 1;
    final singlePath = isSingleTrack ? widget.trackPaths.first : null;
    final canConfirm = !_submitting && _selectedIds.isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        widget.isMobileSheet ? 14 : 18,
        18,
        16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Add to playlist',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 32, height: 32),
                icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Top action row: + New Playlist
          InkWell(
            key: const Key('add_to_playlist_new_button'),
            borderRadius: BorderRadius.circular(10),
            onTap: _handleCreateNewPlaylist,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: palette.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.add_rounded, size: 20, color: palette.accent),
                  const SizedBox(width: 10),
                  Text(
                    'New Playlist',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: customPlaylists.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'No custom playlists yet.\nTap "New Playlist" above to create one.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: customPlaylists.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final pl = customPlaylists[index];
                      final alreadyIn = singlePath != null &&
                          pl.trackPaths.contains(singlePath);
                      final selected = _selectedIds.contains(pl.id);
                      final covers =
                          resolvePlaylistCoverTracks(pl, lib.trackByPath);
                      final count = pl.trackPaths.length;

                      return InkWell(
                        key: Key('add_to_playlist_item_${pl.id}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: alreadyIn ? null : () => _toggleSelection(pl.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: alreadyIn ? true : selected,
                                activeColor: alreadyIn
                                    ? palette.textSecondary
                                        .withValues(alpha: 0.45)
                                    : palette.accent,
                                onChanged: alreadyIn
                                    ? null
                                    : (_) => _toggleSelection(pl.id),
                              ),
                              SizedBox(
                                width: 42,
                                height: 42,
                                child: PlaylistCoverArtwork(
                                  playlist: pl,
                                  coverTracks: covers,
                                  borderRadius: 7,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pl.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '$count ${count == 1 ? 'track' : 'tracks'}',
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (alreadyIn)
                                Container(
                                  key: Key('add_to_playlist_added_${pl.id}'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.surfaceHover,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    'Added',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('add_to_playlist_confirm_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: Colors.white,
                ),
                onPressed:
                    canConfirm ? () => _handleConfirm(customPlaylists) : null,
                child: const Text('Add'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
