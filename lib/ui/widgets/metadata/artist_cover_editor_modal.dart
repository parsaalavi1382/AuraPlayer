import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/album_cover_collector.dart';
import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import '../../views/artists_view.dart';

/// Opens the responsive **Edit Artist Cover** modal/sheet across Desktop &
/// Mobile, matching the unified design system of `Edit Metadata` and
/// `Edit Album Metadata`.
Future<bool> showArtistCoverEditorModal(
  BuildContext context, {
  required ArtistGroup artist,
  AlbumGroup? firstOwnAlbumWithArt,
}) async {
  if (!context.mounted) return false;
  final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

  if (isDesktop) {
    final res = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.auraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.auraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: _ArtistCoverEditorBody(
            artist: artist,
            hasOwnAlbumArt: firstOwnAlbumWithArt != null ||
                artist.collageArtworkTracks.isNotEmpty,
            isMobile: false,
          ),
        ),
      ),
    );
    return res == true;
  }

  final res = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.auraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: _ArtistCoverEditorBody(
        artist: artist,
        hasOwnAlbumArt: firstOwnAlbumWithArt != null ||
            artist.collageArtworkTracks.isNotEmpty,
        isMobile: true,
      ),
    ),
  );
  return res == true;
}

class _ArtistCoverEditorBody extends ConsumerStatefulWidget {
  final ArtistGroup artist;
  final bool hasOwnAlbumArt;
  final bool isMobile;

  const _ArtistCoverEditorBody({
    required this.artist,
    required this.hasOwnAlbumArt,
    required this.isMobile,
  });

  @override
  ConsumerState<_ArtistCoverEditorBody> createState() =>
      _ArtistCoverEditorBodyState();
}

class _ArtistCoverEditorBodyState
    extends ConsumerState<_ArtistCoverEditorBody> {
  Uint8List? _stagedBytes;
  String? _resolutionLabel;
  bool _removedCustom = false;
  bool _saving = false;

  bool get _hasExistingSavedCustom {
    final p = widget.artist.customCoverPath;
    return p != null && p.isNotEmpty && File(p).existsSync();
  }

  bool get _hasActiveCustomCover =>
      _stagedBytes != null || (!_removedCustom && _hasExistingSavedCustom);

  @override
  void initState() {
    super.initState();
    _measureSavedCustomCover();
  }

  Future<void> _measureSavedCustomCover() async {
    if (!_hasExistingSavedCustom) return;
    try {
      final bytes = await File(widget.artist.customCoverPath!).readAsBytes();
      final dims = await decodeImageDimensions(bytes);
      if (!mounted) return;
      if (dims.width > 0 && dims.height > 0) {
        setState(() => _resolutionLabel = '${dims.width} × ${dims.height}');
      }
    } catch (_) {}
  }

  Future<void> _pickCoverImage() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      final path = files.isNotEmpty ? files.first.path : null;
      if (path == null || path.isEmpty) return;
      final bytes = await File(path).readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final dims = await decodeImageDimensions(bytes);
      if (!mounted) return;
      setState(() {
        _stagedBytes = bytes;
        _removedCustom = false;
        _resolutionLabel = (dims.width > 0 && dims.height > 0)
            ? '${dims.width} × ${dims.height}'
            : null;
      });
    } catch (_) {}
  }

  void _removeCover() {
    setState(() {
      _stagedBytes = null;
      _removedCustom = true;
      _resolutionLabel = null;
    });
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);

    try {
      final notifier = ref.read(libraryProvider.notifier);
      String msg;
      if (_stagedBytes != null) {
        await notifier.applyCustomArtistCover(
          widget.artist.name,
          _stagedBytes!,
        );
        msg = 'Artist cover updated';
      } else if (_removedCustom && _hasExistingSavedCustom) {
        await notifier.removeCustomArtistCover(widget.artist.name);
        msg = 'Custom artist cover removed';
      } else {
        if (mounted) Navigator.of(context).pop(false);
        return;
      }

      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final palette = context.auraColors;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update artist cover: $e'),
          backgroundColor: palette.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildAvatarPreview(AuraPalette palette, double size) {
    Widget inner;
    if (_stagedBytes != null) {
      inner = Image.memory(
        _stagedBytes!,
        key: const Key('artist_cover_staged_preview'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    } else if (!_removedCustom && _hasExistingSavedCustom) {
      inner = Image.file(
        File(widget.artist.customCoverPath!),
        key: const Key('artist_cover_saved_preview'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    } else {
      inner = ArtistAvatarCollage(
        key: const Key('artist_cover_auto_preview'),
        artist: widget.artist,
        size: size,
        ignoreCustomCover: true,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const Key('artist_cover_preview_tap'),
        onTap: _pickCoverImage,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: palette.border, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipOval(child: inner),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasCustom = _hasActiveCustomCover;
    final previewSize = widget.isMobile ? 140.0 : 164.0;

    final String statusLabel;
    final String coverSizeLabel;
    if (hasCustom) {
      statusLabel = 'Custom Artist Cover';
      coverSizeLabel = 'Cover Size: ${_resolutionLabel ?? 'Custom'}';
    } else if (widget.hasOwnAlbumArt) {
      statusLabel = 'Automatic (from own album)';
      coverSizeLabel = 'Cover Size: Default (From Album)';
    } else {
      statusLabel = 'Automatic (default monogram)';
      coverSizeLabel = 'Cover Size: None';
    }

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 9);

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          widget.isMobile ? 16 : 18,
          20,
          16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Edit Artist Cover',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.artist.name,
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
                IconButton(
                  key: const Key('artist_cover_editor_close_button'),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                  tooltip: 'Close',
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: 18),
            // Body
            IgnorePointer(
              ignoring: _saving,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: _saving ? 0.6 : 1.0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(child: _buildAvatarPreview(palette, previewSize)),
                    const SizedBox(height: 14),
                    Container(
                      key: const Key('artist_cover_status_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: hasCustom
                            ? palette.accent.withValues(alpha: 0.14)
                            : palette.bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: hasCustom
                              ? palette.accent.withValues(alpha: 0.4)
                              : palette.border,
                        ),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: hasCustom
                              ? palette.accent
                              : palette.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      coverSizeLabel,
                      key: const Key('artist_cover_size_label'),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('artist_cover_change_button'),
                            style: OutlinedButton.styleFrom(
                              padding: buttonPadding,
                              minimumSize: const Size(0, 38),
                              shape: buttonShape,
                              side: BorderSide(color: palette.border),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _pickCoverImage,
                            icon: const Icon(Icons.image_outlined, size: 16),
                            label: const Text(
                              'Change Cover',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          key: const Key('artist_cover_remove_button'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: hasCustom
                                ? palette.danger
                                : palette.textSecondary.withValues(alpha: 0.45),
                            disabledForegroundColor:
                                palette.textSecondary.withValues(alpha: 0.45),
                            padding: buttonPadding,
                            minimumSize: const Size(0, 38),
                            shape: buttonShape,
                            side: BorderSide(
                              color: hasCustom
                                  ? palette.danger.withValues(alpha: 0.45)
                                  : palette.border.withValues(alpha: 0.5),
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: hasCustom ? _removeCover : null,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: hasCustom
                                ? palette.danger
                                : palette.textSecondary.withValues(alpha: 0.45),
                          ),
                          label: const Text(
                            'Remove',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: 12),
            // Footer
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('artist_cover_cancel_button'),
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('artist_cover_save_button'),
                  onPressed: _saving ? null : _handleSave,
                  child: _saving
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(width: 8),
                            Text('Saving...'),
                          ],
                        )
                      : const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
