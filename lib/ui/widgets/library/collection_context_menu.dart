import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../theme/aura_theme.dart';
import '../playlist/add_to_playlist_picker.dart';

/// Unified Desktop right-click & Mobile bottom-sheet context menu for
/// collection entities (`Albums`, `Artists`, `Genres`, `Playlists`):
///
/// - **Group 1 (Playback):** `Play`, `Shuffle`
/// - **Group 2 (Library):** `Add to playlist` (when applicable)
/// - **Group 4 (Metadata / Edit):** `Edit ...` (Albums, Artists, Favorites,
///   and Custom Playlists — omitted for Genres)
/// - **Group 5 (Destructive):** `Delete playlist` (Custom Playlists only)
///
/// Dividers are rendered strictly between non-empty adjacent groups.
Future<void> showDesktopCollectionContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Offset globalPosition,
  required List<String> trackPaths,
  bool showAddToPlaylist = true,
  String? editLabel,
  IconData editIcon = Icons.edit_outlined,
  VoidCallback? onEdit,
  String? deleteLabel,
  VoidCallback? onDelete,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true)
      .context
      .findRenderObject() as RenderBox?;
  if (overlay == null) return;

  final palette = context.auraColors;
  final hasTracks = trackPaths.isNotEmpty;

  PopupMenuItem<String> buildItem(
    String value,
    IconData icon,
    String label, {
    bool destructive = false,
    bool enabled = true,
  }) {
    final fg = !enabled
        ? palette.textSecondary.withValues(alpha: 0.45)
        : (destructive ? palette.danger : palette.textPrimary);
    return PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(
            icon,
            size: 17,
            color: !enabled
                ? palette.textSecondary.withValues(alpha: 0.45)
                : (destructive ? palette.danger : palette.textSecondary),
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
    [
      buildItem('play', Icons.play_arrow_rounded, 'Play', enabled: hasTracks),
      buildItem('shuffle', Icons.shuffle_rounded, 'Shuffle', enabled: hasTracks),
    ],
    [
      if (showAddToPlaylist)
        buildItem(
          'add_playlist',
          Icons.playlist_add_rounded,
          'Add to playlist',
          enabled: hasTracks,
        ),
    ],
    [
      if (editLabel != null && onEdit != null)
        buildItem('edit', editIcon, editLabel),
    ],
    [
      if (deleteLabel != null && onDelete != null)
        buildItem(
          'delete',
          Icons.delete_outline_rounded,
          deleteLabel,
          destructive: true,
        ),
    ],
  ];

  final items = <PopupMenuEntry<String>>[];
  for (final group in groups) {
    if (group.isEmpty) continue;
    if (items.isNotEmpty) items.add(const PopupMenuDivider(height: 8));
    items.addAll(group);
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
    items: items,
  );

  if (!context.mounted || selected == null) return;
  final ctrl = ref.read(playbackControllerProvider);
  switch (selected) {
    case 'play':
      await ctrl.playAll(trackPaths, shuffle: false);
    case 'shuffle':
      await ctrl.playAll(trackPaths, shuffle: true);
    case 'add_playlist':
      await showAddToPlaylistPicker(context, trackPaths: trackPaths);
    case 'edit':
      onEdit?.call();
    case 'delete':
      onDelete?.call();
  }
}

/// Unified Mobile bottom sheet for collection entities (`Albums`, `Artists`,
/// `Genres`, `Playlists`) with logical `Divider`s mirroring Desktop grouping.
Future<void> showMobileCollectionActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required Widget leadingArtwork,
  required String title,
  required String subtitle,
  required List<String> trackPaths,
  bool showAddToPlaylist = true,
  String? editLabel,
  IconData editIcon = Icons.edit_outlined,
  VoidCallback? onEdit,
  String? deleteLabel,
  VoidCallback? onDelete,
}) async {
  final palette = context.auraColors;
  final hasTracks = trackPaths.isNotEmpty;

  final action = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) {
      final groups = <List<Widget>>[
        if (hasTracks)
          [
            _CollectionSheetTile(
              icon: Icons.play_arrow_rounded,
              label: 'Play',
              onTap: () => Navigator.of(sheetCtx).pop('play'),
            ),
            _CollectionSheetTile(
              icon: Icons.shuffle_rounded,
              label: 'Shuffle',
              onTap: () => Navigator.of(sheetCtx).pop('shuffle'),
            ),
          ],
        if (showAddToPlaylist && hasTracks)
          [
            _CollectionSheetTile(
              icon: Icons.playlist_add_rounded,
              label: 'Add to playlist',
              onTap: () => Navigator.of(sheetCtx).pop('add_playlist'),
            ),
          ],
        if (editLabel != null && onEdit != null)
          [
            _CollectionSheetTile(
              key: const Key('collection_sheet_edit_action'),
              icon: editIcon,
              label: editLabel,
              onTap: () => Navigator.of(sheetCtx).pop('edit'),
            ),
          ],
        if (deleteLabel != null && onDelete != null)
          [
            _CollectionSheetTile(
              key: const Key('collection_sheet_delete_action'),
              icon: Icons.delete_outline_rounded,
              label: deleteLabel,
              isDestructive: true,
              onTap: () => Navigator.of(sheetCtx).pop('delete'),
            ),
          ],
      ];

      final actionWidgets = <Widget>[];
      for (final group in groups) {
        if (group.isEmpty) continue;
        if (actionWidgets.isNotEmpty) {
          actionWidgets.add(Divider(height: 1, color: palette.border));
        }
        actionWidgets.addAll(group);
      }

      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  leadingArtwork,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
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
                ],
              ),
            ),
            if (actionWidgets.isNotEmpty)
              Divider(height: 1, color: palette.border),
            ...actionWidgets,
            const SizedBox(height: 6),
          ],
        ),
      );
    },
  );

  if (!context.mounted || action == null) return;
  final ctrl = ref.read(playbackControllerProvider);
  switch (action) {
    case 'play':
      await ctrl.playAll(trackPaths, shuffle: false);
    case 'shuffle':
      await ctrl.playAll(trackPaths, shuffle: true);
    case 'add_playlist':
      await showAddToPlaylistPicker(context, trackPaths: trackPaths);
    case 'edit':
      onEdit?.call();
    case 'delete':
      onDelete?.call();
  }
}

class _CollectionSheetTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;

  const _CollectionSheetTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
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
        color: isDestructive ? palette.danger : palette.textSecondary,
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
