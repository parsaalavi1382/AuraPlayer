import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';

/// Cover preview, Change/Remove controls, image resolution readout, and subtle
/// read-only File Info panel shared between Desktop (left column) and Mobile
/// (compact top card) layouts of `showMetadataEditorModal`.
class MetadataCoverPanel extends StatefulWidget {
  final Track track;
  final String? pickedCoverPath;
  final bool coverRemoved;
  final bool isMobile;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;

  const MetadataCoverPanel({
    super.key,
    required this.track,
    required this.pickedCoverPath,
    required this.coverRemoved,
    required this.isMobile,
    required this.onPickCover,
    required this.onRemoveCover,
  });

  @override
  State<MetadataCoverPanel> createState() => _MetadataCoverPanelState();
}

class _MetadataCoverPanelState extends State<MetadataCoverPanel> {
  String? _resolutionLabel;
  String? _lastMeasuredPath;

  @override
  void initState() {
    super.initState();
    _measureCoverResolution();
  }

  @override
  void didUpdateWidget(covariant MetadataCoverPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pickedCoverPath != widget.pickedCoverPath ||
        oldWidget.coverRemoved != widget.coverRemoved) {
      _measureCoverResolution();
    }
  }

  String? get _effectiveImagePath {
    if (widget.coverRemoved) return null;
    if (widget.pickedCoverPath != null) return widget.pickedCoverPath;
    return widget.track.artworkPath;
  }

  Future<void> _measureCoverResolution() async {
    final imgPath = _effectiveImagePath;
    if (imgPath == _lastMeasuredPath) return;
    _lastMeasuredPath = imgPath;

    if (imgPath == null || imgPath.isEmpty || !File(imgPath).existsSync()) {
      if (mounted) setState(() => _resolutionLabel = null);
      return;
    }
    try {
      final bytes = await File(imgPath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (mounted) {
        setState(() => _resolutionLabel = '$w × $h');
      }
    } catch (_) {
      if (mounted) setState(() => _resolutionLabel = null);
    }
  }

  String _formatFileSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '—';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  Widget _buildCoverBox(AuraPalette palette, double size) {
    final hasCustom = !widget.coverRemoved &&
        widget.pickedCoverPath != null &&
        File(widget.pickedCoverPath!).existsSync();

    Widget art;
    if (widget.coverRemoved) {
      art = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: palette.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Icon(
          Icons.music_note_rounded,
          size: size * 0.34,
          color: palette.textSecondary.withValues(alpha: 0.5),
        ),
      );
    } else if (hasCustom) {
      art = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(widget.pickedCoverPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    } else {
      art = ArtworkWidget(
        track: widget.track,
        size: size,
        borderRadius: 12,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const Key('metadata_cover_preview'),
        onTap: widget.onPickCover,
        child: art,
      ),
    );
  }

  Widget _buildFileInfo(AuraPalette palette) {
    final ext = p.extension(widget.track.path).replaceFirst('.', '').toUpperCase();
    final sizeStr = _formatFileSize(widget.track.fileSize);
    final durationStr = widget.track.formattedDuration;
    final infoLine = [
      if (ext.isNotEmpty) ext,
      if (sizeStr != '—') sizeStr,
      if (durationStr != '--:--') durationStr,
    ].join(' • ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_resolutionLabel != null) ...[
          Text(
            _resolutionLabel!,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (infoLine.isNotEmpty)
          Text(
            infoLine,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
            ),
          ),
        const SizedBox(height: 2),
        Text(
          widget.track.path,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textSecondary.withValues(alpha: 0.7),
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasAnyCover = !widget.coverRemoved &&
        (widget.pickedCoverPath != null ||
            widget.track.hasEmbeddedArt ||
            (widget.track.artworkPath?.isNotEmpty ?? false));

    if (widget.isMobile) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.bg.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCoverBox(palette, 110),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('metadata_change_cover_button'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.onPickCover,
                        icon: const Icon(Icons.image_outlined, size: 15),
                        label: const Text(
                          'Change Cover',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      if (hasAnyCover)
                        TextButton(
                          key: const Key('metadata_remove_cover_button'),
                          style: TextButton.styleFrom(
                            foregroundColor: palette.danger,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: widget.onRemoveCover,
                          child: const Text(
                            'Remove',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildFileInfo(palette),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Desktop left column (~220px)
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: _buildCoverBox(palette, 200)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('metadata_change_cover_button'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  onPressed: widget.onPickCover,
                  child: const Text(
                    'Change Cover',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (hasAnyCover) ...[
                const SizedBox(width: 6),
                TextButton(
                  key: const Key('metadata_remove_cover_button'),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.danger,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  onPressed: widget.onRemoveCover,
                  child: const Text('Remove', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.border),
          const SizedBox(height: 10),
          Text(
            'FILE INFO',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 6),
          _buildFileInfo(palette),
        ],
      ),
    );
  }
}
