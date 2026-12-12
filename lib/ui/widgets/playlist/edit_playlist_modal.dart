import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import 'edit_playlist_track_picker.dart';
import 'playlist_cover_artwork.dart';
import 'playlist_detail_header.dart';

enum EditPlaylistModalResult {
  saved,
  deleted,
}

/// Opens the Edit Playlist modal/dialog for Category 2 (`Favorites`) or
/// Category 3 (`Custom Playlists`).
///
/// - **Category 2 (`Favorites`):** Shows ONLY the Track Management section.
/// - **Category 3 (`Custom Playlists`):** Shows case-sensitive validated Name
///   field, custom cover preview + Change/Remove Cover controls, Track
///   Management section, and `Delete Playlist` confirmation flow.
Future<EditPlaylistModalResult?> showEditPlaylistModal({
  required BuildContext context,
  required PlaylistCategory category,
  required String playlistId,
  required String currentName,
  String? currentCoverPath,
  required List<String> initialOrderedTrackPaths,
  Future<String?> Function()? onPickCoverOverride,
}) {
  assert(category != PlaylistCategory.smart);
  final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

  if (isDesktop) {
    return showDialog<EditPlaylistModalResult>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.auraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.auraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
          child: _EditPlaylistModalBody(
            category: category,
            playlistId: playlistId,
            currentName: currentName,
            currentCoverPath: currentCoverPath,
            initialOrderedTrackPaths: initialOrderedTrackPaths,
            isMobileSheet: false,
            onPickCoverOverride: onPickCoverOverride,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<EditPlaylistModalResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.auraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      final media = MediaQuery.of(ctx);
      return Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: media.size.height * 0.85,
            child: _EditPlaylistModalBody(
              category: category,
              playlistId: playlistId,
              currentName: currentName,
              currentCoverPath: currentCoverPath,
              initialOrderedTrackPaths: initialOrderedTrackPaths,
              isMobileSheet: true,
              onPickCoverOverride: onPickCoverOverride,
            ),
          ),
        ),
      );
    },
  );
}

class _EditPlaylistModalBody extends ConsumerStatefulWidget {
  final PlaylistCategory category;
  final String playlistId;
  final String currentName;
  final String? currentCoverPath;
  final List<String> initialOrderedTrackPaths;
  final bool isMobileSheet;
  final Future<String?> Function()? onPickCoverOverride;

  const _EditPlaylistModalBody({
    required this.category,
    required this.playlistId,
    required this.currentName,
    required this.currentCoverPath,
    required this.initialOrderedTrackPaths,
    required this.isMobileSheet,
    this.onPickCoverOverride,
  });

  @override
  ConsumerState<_EditPlaylistModalBody> createState() =>
      _EditPlaylistModalBodyState();
}

class _EditPlaylistModalBodyState
    extends ConsumerState<_EditPlaylistModalBody> {
  late final TextEditingController _nameCtrl;
  late String? _draftCoverPath;
  late final List<String> _orderedSelectedPaths;
  late final Set<String> _selectedSet;
  bool _saving = false;

  bool get _isCustom => widget.category == PlaylistCategory.custom;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.currentName);
    _draftCoverPath = widget.currentCoverPath;
    _orderedSelectedPaths = List<String>.of(widget.initialOrderedTrackPaths);
    _selectedSet = Set<String>.of(_orderedSelectedPaths);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String? _validateName(List<Playlist> allPlaylists) {
    if (!_isCustom) return null;
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) {
      return 'Playlist name cannot be empty';
    }
    for (final pl in allPlaylists) {
      if (SmartPlaylistIds.isSmart(pl.id) || pl.id == widget.playlistId) {
        continue;
      }
      // Strict case-sensitive duplicate check against other custom playlists.
      if (pl.name.trim() == trimmed) {
        return 'A playlist with this exact name already exists';
      }
    }
    return null;
  }

  void _toggleTrack(String path) {
    setState(() {
      if (_selectedSet.contains(path)) {
        _selectedSet.remove(path);
        _orderedSelectedPaths.remove(path);
      } else {
        _selectedSet.add(path);
        _orderedSelectedPaths.add(path);
      }
    });
  }

  Future<void> _pickCoverImage() async {
    String? picked;
    if (widget.onPickCoverOverride != null) {
      picked = await widget.onPickCoverOverride!();
    } else {
      try {
        final files = await FilePicker.pickFiles(type: FileType.image);
        picked = files.isNotEmpty ? files.first.path : null;
      } catch (_) {}
    }
    if (!mounted || picked == null || picked.trim().isEmpty) return;
    setState(() => _draftCoverPath = picked);
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    await ref.read(libraryProvider.notifier).savePlaylistEdits(
          playlistId: widget.playlistId,
          name: _isCustom ? _nameCtrl.text.trim() : null,
          coverPath: _isCustom ? () => _draftCoverPath : null,
          orderedTrackPaths: List<String>.of(_orderedSelectedPaths),
        );
    if (mounted) {
      Navigator.of(context).pop(EditPlaylistModalResult.saved);
    }
  }

  Future<void> _handleDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) {
        final palette = dialogCtx.auraColors;
        return AlertDialog(
          title: const Text('Delete Playlist'),
          content: const Text(
            'Are you sure you want to delete this playlist?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_delete_playlist_button'),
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
    if (confirmed != true || !mounted) return;
    await ref.read(libraryProvider.notifier).deletePlaylist(widget.playlistId);
    if (mounted) {
      Navigator.of(context).pop(EditPlaylistModalResult.deleted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final nameError = _validateName(lib.playlists);
    final canSave = !_saving && nameError == null;

    final previewTracks = <Track>[
      for (final path in _orderedSelectedPaths)
        if (lib.trackByPath(path) != null) lib.trackByPath(path)!,
    ];
    final previewPlaylist = Playlist(
      id: widget.playlistId,
      name: _nameCtrl.text.trim().isEmpty
          ? widget.currentName
          : _nameCtrl.text.trim(),
      coverPath: _draftCoverPath,
      trackPaths: _orderedSelectedPaths,
    );
    final previewCovers = resolvePlaylistCoverTracksFromList(previewTracks);
    final hasCustomCover =
        _draftCoverPath != null && _draftCoverPath!.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        widget.isMobileSheet ? 14 : 18,
        20,
        16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                _isCustom ? 'Edit Playlist' : 'Edit Favorites',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 32, height: 32),
                icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_isCustom) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  height: 76,
                  child: PlaylistCoverArtwork(
                    playlist: previewPlaylist,
                    coverTracks: previewCovers,
                    borderRadius: 10,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        key: const Key('edit_playlist_name_field'),
                        controller: _nameCtrl,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Playlist Name',
                          labelStyle: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12.5,
                          ),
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
                              color: nameError != null
                                  ? palette.danger
                                  : palette.border,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: nameError != null
                                  ? palette.danger
                                  : palette.accent,
                              width: 1.4,
                            ),
                          ),
                        ),
                      ),
                      if (nameError != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          nameError,
                          key: const Key('edit_playlist_name_error'),
                          style: TextStyle(
                            color: palette.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('edit_playlist_change_cover_button'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.textPrimary,
                              side: BorderSide(color: palette.border),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _pickCoverImage,
                            icon: const Icon(Icons.image_outlined, size: 15),
                            label: const Text(
                              'Change Cover',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (hasCustomCover)
                            OutlinedButton.icon(
                              key:
                                  const Key('edit_playlist_remove_cover_button'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: palette.danger,
                                side: BorderSide(
                                  color: palette.danger.withValues(alpha: 0.45),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 32),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () =>
                                  setState(() => _draftCoverPath = null),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 15,
                              ),
                              label: const Text(
                                'Remove Cover',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Expanded(
            child: EditPlaylistTrackPicker(
              allTracks: lib.tracks,
              selectedPaths: _selectedSet,
              onToggleTrack: _toggleTrack,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (_isCustom)
                TextButton.icon(
                  key: const Key('edit_playlist_delete_button'),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.danger,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _handleDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Delete Playlist'),
                ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('edit_playlist_save_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: canSave ? _handleSave : null,
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
