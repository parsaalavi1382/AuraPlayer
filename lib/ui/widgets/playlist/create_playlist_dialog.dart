import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../theme/aura_theme.dart';
import 'playlist_name_validator.dart';

/// Opens the shared Create Playlist dialog with real-time case-sensitive
/// validation via [validateCustomPlaylistName]. Returns the trimmed playlist
/// name if created, or `null` if cancelled.
Future<String?> showCreatePlaylistDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (_) => const CreatePlaylistDialog(),
  );
}

/// Reusable dialog for creating a new custom playlist from `PlaylistsView` or
/// any track-action "New Playlist" prompt.
class CreatePlaylistDialog extends ConsumerStatefulWidget {
  const CreatePlaylistDialog({super.key});

  @override
  ConsumerState<CreatePlaylistDialog> createState() =>
      _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends ConsumerState<CreatePlaylistDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final playlists = ref.watch(libraryProvider.select((s) => s.playlists));
    final nameError = validateCustomPlaylistName(
      rawName: _ctrl.text,
      existingPlaylists: playlists,
    );
    final canCreate = nameError == null;

    return AlertDialog(
      title: const Text('New Playlist'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('create_playlist_name_field'),
              controller: _ctrl,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (value) {
                if (canCreate) {
                  Navigator.of(context).pop(value.trim());
                }
              },
              style: TextStyle(color: palette.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Playlist name',
                hintStyle: TextStyle(color: palette.textSecondary),
                isDense: true,
                filled: true,
                fillColor: palette.bg,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: palette.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: nameError != null ? palette.danger : palette.border,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: nameError != null ? palette.danger : palette.accent,
                    width: 1.4,
                  ),
                ),
              ),
            ),
            if (nameError != null) ...[
              const SizedBox(height: 6),
              Text(
                nameError,
                key: const Key('create_playlist_name_error'),
                style: TextStyle(
                  color: palette.danger,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('create_playlist_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: Colors.white,
          ),
          onPressed:
              canCreate ? () => Navigator.of(context).pop(_ctrl.text.trim()) : null,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
