import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/album_cover_collector.dart';
import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import 'album_metadata_cover_panel.dart';
import 'metadata_chip_input.dart';

/// Opens the responsive **Edit Album Metadata** modal/screen across Desktop &
/// Mobile, returning the updated `albumKey` on save (or `null` if cancelled).
Future<String?> showAlbumMetadataEditorModal(
  BuildContext context, {
  required AlbumGroup album,
}) async {
  if (!context.mounted) return null;
  final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

  if (isDesktop) {
    return showDialog<String?>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.auraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.auraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 680),
          child: _AlbumMetadataEditorBody(album: album, isMobile: false),
        ),
      ),
    );
  }

  return Navigator.of(context, rootNavigator: true).push<String?>(
    MaterialPageRoute<String?>(
      fullscreenDialog: true,
      builder: (routeCtx) => Scaffold(
        key: const Key('album_metadata_editor_mobile_scaffold'),
        backgroundColor: Theme.of(routeCtx).colorScheme.surface,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: _AlbumMetadataEditorBody(album: album, isMobile: true),
        ),
      ),
    ),
  );
}

class _AlbumMetadataEditorBody extends ConsumerStatefulWidget {
  final AlbumGroup album;
  final bool isMobile;

  const _AlbumMetadataEditorBody({
    required this.album,
    required this.isMobile,
  });

  @override
  ConsumerState<_AlbumMetadataEditorBody> createState() =>
      _AlbumMetadataEditorBodyState();
}

class _AlbumMetadataEditorBodyState
    extends ConsumerState<_AlbumMetadataEditorBody> {
  late final TextEditingController _albumNameCtrl;
  late final TextEditingController _yearCtrl;
  final TextEditingController _albumArtistInputCtrl = TextEditingController();

  late List<String> _albumArtists;
  List<UniqueAlbumCover> _existingCovers = const [];
  bool _showExistingStrip = false;
  UniqueAlbumCover? _selectedExistingCover;
  String? _pickedCoverPath;
  String? _pickedResolutionLabel;
  bool _coverRemoved = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _albumNameCtrl = TextEditingController(text: widget.album.albumName);
    _yearCtrl = TextEditingController(text: widget.album.year);
    _albumArtists = List<String>.of(
      widget.album.albumArtists.where(
        (a) => a.trim().isNotEmpty && a != 'Unknown Artist',
      ),
    );
    _scanExistingCovers();
  }

  @override
  void dispose() {
    _albumNameCtrl.dispose();
    _yearCtrl.dispose();
    _albumArtistInputCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanExistingCovers() async {
    final result = await collectUniqueAlbumCovers(widget.album);
    if (!mounted) return;
    setState(() {
      _existingCovers = result.covers;
      _showExistingStrip = result.shouldShowExistingStrip;
      if (!_coverRemoved && _pickedCoverPath == null && result.covers.isNotEmpty) {
        _selectedExistingCover = result.covers.first;
      }
    });
  }

  Future<void> _pickCoverImage() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      final path = files.isNotEmpty ? files.first.path : null;
      if (path != null && path.isNotEmpty && mounted) {
        String? resLabel;
        try {
          final bytes = await File(path).readAsBytes();
          final dims = await decodeImageDimensions(bytes);
          if (dims.width > 0 && dims.height > 0) {
            resLabel = '${dims.width} × ${dims.height}';
          }
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _pickedCoverPath = path;
          _pickedResolutionLabel = resLabel;
          _selectedExistingCover = null;
          _coverRemoved = false;
        });
      }
    } catch (_) {}
  }

  void _removeCover() {
    setState(() {
      _pickedCoverPath = null;
      _pickedResolutionLabel = null;
      _selectedExistingCover = null;
      _coverRemoved = true;
    });
  }

  void _selectExistingCover(UniqueAlbumCover cover) {
    setState(() {
      _pickedCoverPath = null;
      _pickedResolutionLabel = null;
      _selectedExistingCover = cover;
      _coverRemoved = false;
    });
  }

  String? get _activeResolutionLabel {
    if (_coverRemoved) return null;
    if (_pickedCoverPath != null) return _pickedResolutionLabel;
    return _selectedExistingCover?.resolutionLabel;
  }

  List<String> _commitPendingInput(
    List<String> current,
    TextEditingController ctrl,
  ) {
    final pending = ctrl.text.trim();
    if (pending.isEmpty) return current;
    final exists =
        current.any((c) => c.toLowerCase() == pending.toLowerCase());
    return exists ? current : [...current, pending];
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);

    final finalAlbumArtists =
        _commitPendingInput(_albumArtists, _albumArtistInputCtrl);
    final albumName = _albumNameCtrl.text.trim();
    final year = _yearCtrl.text.trim();

    final res = await ref.read(libraryProvider.notifier).saveAlbumMetadata(
          album: widget.album,
          albumName:
              albumName.isNotEmpty ? albumName : widget.album.albumName,
          albumArtists: finalAlbumArtists.isNotEmpty
              ? finalAlbumArtists
              : const ['Unknown Artist'],
          year: year,
          removeCover: _coverRemoved,
          coverFilePath: _pickedCoverPath,
          coverBytes: _pickedCoverPath == null
              ? _selectedExistingCover?.bytes
              : null,
          coverMime: _pickedCoverPath == null
              ? _selectedExistingCover?.mime
              : null,
        );

    if (!mounted) return;
    setState(() => _saving = false);

    final palette = context.auraColors;
    final msg = res.error ??
        (res.deferredCount > 0
            ? 'Updated ${res.updatedCount} tracks (${res.deferredCount} will write when track changes)'
            : 'Updated ${res.updatedCount} tracks');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: res.success ? null : palette.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
    if (res.success) {
      final nextKey = res.newAlbumKey ?? widget.album.albumKey;
      if (nextKey != widget.album.albumKey) {
        ref
            .read(detailNavigationProvider.notifier)
            .updateAlbumKey(widget.album.albumKey, nextKey);
      }
      Navigator.of(context).pop(nextKey);
    }
  }

  Widget _buildLabeledField({
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
    String? hint,
  }) {
    final palette = context.auraColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          style: TextStyle(color: palette.textPrimary, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: palette.textSecondary.withValues(alpha: 0.55),
              fontSize: 13,
            ),
            isDense: true,
            filled: true,
            fillColor: palette.bg,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.accent),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWarningBanner(AuraPalette palette) {
    final count = widget.album.tracks.length;
    final hasMultipleCovers = _existingCovers.length > 1;
    final String warningText;
    if (hasMultipleCovers && _coverRemoved) {
      warningText =
          'This album contains ${_existingCovers.length} different covers. '
          'Tapping Save now will remove all existing track covers and apply '
          'these shared fields across all $count tracks.';
    } else if (hasMultipleCovers) {
      warningText =
          'This album contains ${_existingCovers.length} different covers. '
          'Tapping Save now will discard the other existing track covers and '
          'keep only the currently selected cover across all $count tracks.';
    } else {
      warningText =
          'Saving applies Album Name, Album Artist(s), Year Released, and the '
          'target cover across all $count tracks in this album. Individual '
          'track titles, artists, genres, track numbers, and lyrics stay intact.';
    }

    final tint = hasMultipleCovers ? Colors.amber : palette.accent;
    return Container(
      key: const Key('album_metadata_warning_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            hasMultipleCovers
                ? Icons.warning_amber_rounded
                : Icons.info_outline_rounded,
            size: 18,
            color: hasMultipleCovers ? Colors.amber.shade400 : palette.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              warningText,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
                height: 1.38,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormFields(AuraPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildLabeledField(
          fieldKey: const Key('album_metadata_name_field'),
          label: 'Album Name',
          controller: _albumNameCtrl,
          hint: 'Album name',
        ),
        const SizedBox(height: 12),
        MetadataChipInput(
          fieldKeyPrefix: 'album_metadata_artists',
          label: 'Album Artist(s)',
          hintText: 'Add album artist and press Enter...',
          chips: _albumArtists,
          inputController: _albumArtistInputCtrl,
          onChanged: (next) => setState(() => _albumArtists = next),
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          fieldKey: const Key('album_metadata_year_field'),
          label: 'Year Released',
          controller: _yearCtrl,
          hint: 'YYYY or YYYY-MM-DD',
        ),
        const SizedBox(height: 14),
        _buildWarningBanner(palette),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final trackCount = widget.album.tracks.length;
    final coverPanel = AlbumMetadataCoverPanel(
      album: widget.album,
      pickedCoverPath: _pickedCoverPath,
      selectedExistingCover: _selectedExistingCover,
      coverRemoved: _coverRemoved,
      resolutionLabel: _activeResolutionLabel,
      existingCovers: _existingCovers,
      showExistingStrip: _showExistingStrip,
      isMobile: widget.isMobile,
      onPickCover: _pickCoverImage,
      onRemoveCover: _removeCover,
      onSelectExistingCover: _selectExistingCover,
    );

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          widget.isMobile ? 12 : 18,
          18,
          14,
        ),
        child: Column(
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
                        'Edit Album Metadata',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.album.albumName} — $trackCount ${trackCount == 1 ? 'track' : 'tracks'}',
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
                  key: const Key('album_metadata_editor_close_button'),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                  tooltip: 'Close',
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(null),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: 12),
            // Body (disabled while batch save is in progress)
            Expanded(
              child: IgnorePointer(
                ignoring: _saving,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: _saving ? 0.6 : 1.0,
                  child: widget.isMobile
                      ? SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              coverPanel,
                              if (_showExistingStrip &&
                                  _existingCovers.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                coverPanel.buildExistingCoversSection(palette),
                              ],
                              const SizedBox(height: 14),
                              _buildFormFields(palette),
                              const SizedBox(height: 12),
                            ],
                          ),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SingleChildScrollView(child: coverPanel),
                            const SizedBox(width: 20),
                            Expanded(
                              child: SingleChildScrollView(
                                padding:
                                    const EdgeInsets.only(right: 4, bottom: 8),
                                child: _buildFormFields(palette),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Footer (Save always enabled unless currently saving)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('album_metadata_editor_cancel_button'),
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(null),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('album_metadata_editor_save_button'),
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
