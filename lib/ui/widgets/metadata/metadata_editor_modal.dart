import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/embedded_metadata_writer.dart';
import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../../models/track.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import 'metadata_chip_input.dart';
import 'metadata_cover_panel.dart';

/// Opens the responsive **Edit Metadata** editor across Desktop & Mobile:
/// - **Desktop (`>= 700px`):** centered `Dialog` (`maxWidth: 780`,
///   `maxHeight: 680`) with a left cover/info column and right form column.
/// - **Mobile (`< 700px`):** opaque full-screen `MaterialPageRoute` with solid
///   theme surface background for smooth native-speed keyboard animation.
Future<bool> showMetadataEditorModal(
  BuildContext context, {
  required Track track,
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
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 680),
          child: _MetadataEditorBody(track: track, isMobile: false),
        ),
      ),
    );
    return res == true;
  }

  final res = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (routeCtx) => Scaffold(
        key: const Key('metadata_editor_mobile_scaffold'),
        backgroundColor: Theme.of(routeCtx).colorScheme.surface,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: _MetadataEditorBody(track: track, isMobile: true),
        ),
      ),
    ),
  );
  return res == true;
}

class _MetadataEditorBody extends ConsumerStatefulWidget {
  final Track track;
  final bool isMobile;

  const _MetadataEditorBody({
    required this.track,
    required this.isMobile,
  });

  @override
  ConsumerState<_MetadataEditorBody> createState() =>
      _MetadataEditorBodyState();
}

class _MetadataEditorBodyState extends ConsumerState<_MetadataEditorBody> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _albumCtrl;
  late final TextEditingController _yearCtrl;
  late final TextEditingController _trackNumCtrl;
  late final TextEditingController _discNumCtrl;

  final TextEditingController _artistInputCtrl = TextEditingController();
  final TextEditingController _albumArtistInputCtrl = TextEditingController();
  final TextEditingController _genreInputCtrl = TextEditingController();

  late List<String> _artists;
  late List<String> _albumArtists;
  late List<String> _genres;

  String? _pickedCoverPath;
  bool _coverRemoved = false;
  bool _coverChanged = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final t = widget.track;
    _titleCtrl = TextEditingController(text: t.title);
    _albumCtrl = TextEditingController(text: t.album);
    _yearCtrl = TextEditingController(text: t.year);
    _trackNumCtrl = TextEditingController(
      text: t.trackNumber != null && t.trackNumber! > 0
          ? t.trackNumber.toString()
          : '',
    );
    _discNumCtrl = TextEditingController(
      text: t.discNumber > 0 ? t.discNumber.toString() : '',
    );
    _artists = List<String>.of(
      t.artists.where((a) => a.trim().isNotEmpty && a != 'Unknown Artist'),
    );
    _albumArtists = List<String>.of(
      t.albumArtists.where((a) => a.trim().isNotEmpty && a != 'Unknown Artist'),
    );
    final settings = ref.read(libraryProvider).settings;
    _genres = splitGenres(
      t.genre,
      userEdited: t.isMetadataUserEdited,
      multiGenreEnabled: settings.multiGenreEnabled,
      activeSeparators: settings.activeGenreSeparators,
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _albumCtrl.dispose();
    _yearCtrl.dispose();
    _trackNumCtrl.dispose();
    _discNumCtrl.dispose();
    _artistInputCtrl.dispose();
    _albumArtistInputCtrl.dispose();
    _genreInputCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCoverImage() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      final path = files.isNotEmpty ? files.first.path : null;
      if (path != null && path.isNotEmpty && mounted) {
        setState(() {
          _pickedCoverPath = path;
          _coverRemoved = false;
          _coverChanged = true;
        });
      }
    } catch (_) {}
  }

  void _removeCover() {
    setState(() {
      _pickedCoverPath = null;
      _coverRemoved = true;
      _coverChanged = true;
    });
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

    final finalArtists = _commitPendingInput(_artists, _artistInputCtrl);
    final finalAlbumArtists =
        _commitPendingInput(_albumArtists, _albumArtistInputCtrl);
    final finalGenres = _commitPendingInput(_genres, _genreInputCtrl);

    final title = _titleCtrl.text.trim();
    final album = _albumCtrl.text.trim();
    final year = _yearCtrl.text.trim();
    final trackNum = int.tryParse(_trackNumCtrl.text.trim());
    final discNum = int.tryParse(_discNumCtrl.text.trim());

    final patch = MetadataPatch(
      title: title.isNotEmpty ? title : widget.track.title,
      artists: finalArtists.isNotEmpty ? finalArtists : const ['Unknown Artist'],
      album: album.isNotEmpty ? album : 'Unknown Album',
      albumArtists: finalAlbumArtists.isNotEmpty
          ? finalAlbumArtists
          : (finalArtists.isNotEmpty ? finalArtists : const ['Unknown Artist']),
      genres: finalGenres,
      year: year,
      updateTrackNumber: true,
      trackNumber: (trackNum != null && trackNum > 0) ? trackNum : null,
      updateDiscNumber: true,
      discNumber: (discNum != null && discNum > 0) ? discNum : 0,
      updateCover: _coverChanged,
      removeCover: _coverRemoved,
      coverFilePath: _pickedCoverPath,
    );

    final res = await ref.read(libraryProvider.notifier).saveTrackMetadata(
          track: widget.track,
          patch: patch,
        );

    if (!mounted) return;
    setState(() => _saving = false);

    final palette = context.auraColors;
    final msg = res.error ??
        (res.deferred
            ? 'Metadata updated (will write to file when track changes)'
            : 'Metadata saved');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: res.success ? null : palette.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
    if (res.success) {
      Navigator.of(context).pop(true);
    }
  }

  Widget _buildLabeledField({
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
    String? hint,
    TextInputType? keyboardType,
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
          keyboardType: keyboardType,
          style: TextStyle(color: palette.textPrimary, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: palette.textSecondary.withValues(alpha: 0.6),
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
              borderSide: BorderSide(color: palette.accent, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFormFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildLabeledField(
          fieldKey: const Key('metadata_title_field'),
          label: 'Track Title',
          controller: _titleCtrl,
          hint: 'Track title',
        ),
        const SizedBox(height: 12),
        MetadataChipInput(
          label: 'Artist(s)',
          hintText: 'Add artist and press Enter or +',
          chips: _artists,
          inputController: _artistInputCtrl,
          fieldKeyPrefix: 'metadata_artists',
          onChanged: (next) => setState(() => _artists = next),
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          fieldKey: const Key('metadata_album_field'),
          label: 'Album Title',
          controller: _albumCtrl,
          hint: 'Album title',
        ),
        const SizedBox(height: 12),
        MetadataChipInput(
          label: 'Album Artist(s)',
          hintText: 'Add album artist and press Enter or +',
          chips: _albumArtists,
          inputController: _albumArtistInputCtrl,
          fieldKeyPrefix: 'metadata_album_artists',
          onChanged: (next) => setState(() => _albumArtists = next),
        ),
        const SizedBox(height: 12),
        MetadataChipInput(
          label: 'Genre(s)',
          hintText: 'Add genre and press Enter or +',
          chips: _genres,
          inputController: _genreInputCtrl,
          fieldKeyPrefix: 'metadata_genres',
          onChanged: (next) => setState(() => _genres = next),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildLabeledField(
                fieldKey: const Key('metadata_year_field'),
                label: 'Year',
                controller: _yearCtrl,
                hint: 'YYYY',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildLabeledField(
                fieldKey: const Key('metadata_track_num_field'),
                label: 'Track #',
                controller: _trackNumCtrl,
                hint: '—',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildLabeledField(
                fieldKey: const Key('metadata_disc_num_field'),
                label: 'Disc #',
                controller: _discNumCtrl,
                hint: '—',
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final coverPanel = MetadataCoverPanel(
      track: widget.track,
      pickedCoverPath: _pickedCoverPath,
      coverRemoved: _coverRemoved,
      isMobile: widget.isMobile,
      onPickCover: _pickCoverImage,
      onRemoveCover: _removeCover,
    );

    return Padding(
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
                      'Edit Metadata',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.fileName,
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
                key: const Key('metadata_editor_close_button'),
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 34, height: 34),
                icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.border),
          const SizedBox(height: 12),
          // Body
          Expanded(
            child: widget.isMobile
                ? SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        coverPanel,
                        const SizedBox(height: 14),
                        _buildFormFields(),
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
                          padding: const EdgeInsets.only(right: 4, bottom: 8),
                          child: _buildFormFields(),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          // Footer
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('metadata_editor_save_button'),
                onPressed: _saving ? null : _handleSave,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
