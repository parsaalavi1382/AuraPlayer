import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';

/// Shared 3-section Track Properties content displayed inside
/// `DesktopPropertiesWindow` on Desktop and inside a scrollable bottom sheet
/// on Mobile.
class TrackPropertiesContent extends StatefulWidget {
  final Track track;
  final bool isDesktop;
  final VoidCallback onClose;

  const TrackPropertiesContent({
    super.key,
    required this.track,
    required this.isDesktop,
    required this.onClose,
  });

  @override
  State<TrackPropertiesContent> createState() => _TrackPropertiesContentState();
}

class _TrackPropertiesContentState extends State<TrackPropertiesContent> {
  int? _bitrateBps;
  int? _sampleRateHz;
  int? _channels;
  int? _fileSizeBytes;

  @override
  void initState() {
    super.initState();
    _fileSizeBytes = widget.track.fileSize;
    _loadTechnicalMetadata();
  }

  Future<void> _loadTechnicalMetadata() async {
    try {
      final file = File(widget.track.path);
      if (!await file.exists()) return;
      final size = await file.length();
      int? bitrate;
      int? sampleRate;
      int? channels;
      try {
        final meta = readMetadata(file, getImage: false);
        bitrate = meta.bitrate;
        sampleRate = meta.sampleRate;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _fileSizeBytes = size;
        _bitrateBps = bitrate;
        _sampleRateHz = sampleRate;
        _channels = channels;
      });
    } catch (_) {}
  }

  String _formatFileSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '—';
    const kb = 1024.0;
    const mb = kb * 1024.0;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    return '${(bytes / kb).toStringAsFixed(0)} KB';
  }

  String _formatBitrate(int? bps) {
    if (bps == null || bps <= 0) return '—';
    final kbps = bps > 10000 ? (bps / 1000).round() : bps;
    return '$kbps kbps';
  }

  String _formatTrackDisc(Track t) {
    final parts = <String>[];
    if (t.trackNumber != null && t.trackNumber! > 0) {
      parts.add('Track ${t.trackNumber}');
    }
    if (t.discNumber > 0) {
      parts.add('Disc ${t.discNumber}');
    }
    return parts.isEmpty ? '—' : parts.join(' / ');
  }

  String _formatAudioExt(String filePath) {
    final ext = p.extension(filePath).replaceFirst('.', '').trim().toUpperCase();
    return ext.isEmpty ? '—' : ext;
  }

  Widget _buildMetaRow(
    AuraPalette palette,
    String label,
    String value, {
    bool selectable = false,
    double labelWidth = 112,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: selectable
                ? SelectableText(
                    value,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  )
                : Text(
                    value,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final t = widget.track;
    final coverSize = widget.isDesktop ? 150.0 : 104.0;
    final topLabelW = widget.isDesktop ? 86.0 : 76.0;
    final sectionLabelW = widget.isDesktop ? 118.0 : 106.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              widget.isDesktop ? 22 : 18,
              widget.isDesktop ? 18 : 14,
              widget.isDesktop ? 22 : 18,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Section: Cover Artwork + Primary Metadata
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtworkWidget(
                      track: t,
                      size: coverSize,
                      borderRadius: 10,
                    ),
                    SizedBox(width: widget.isDesktop ? 20 : 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildMetaRow(
                            palette,
                            'Name:',
                            t.title,
                            labelWidth: topLabelW,
                          ),
                          _buildMetaRow(
                            palette,
                            'Artist(s):',
                            t.artistsDisplay,
                            labelWidth: topLabelW,
                          ),
                          _buildMetaRow(
                            palette,
                            'Album:',
                            t.album,
                            labelWidth: topLabelW,
                          ),
                          _buildMetaRow(
                            palette,
                            'Duration:',
                            t.formattedDuration,
                            labelWidth: topLabelW,
                          ),
                          _buildMetaRow(
                            palette,
                            'Genre(s):',
                            t.genre.isNotEmpty ? t.genre : '—',
                            labelWidth: topLabelW,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: palette.border),
                ),

                // Middle Section: Album Artist, Track / Disc, Year
                _buildMetaRow(
                  palette,
                  'Album Artist(s):',
                  t.albumArtistsDisplay,
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'Track / Disc:',
                  _formatTrackDisc(t),
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'Year:',
                  t.year.isNotEmpty ? t.year : '—',
                  labelWidth: sectionLabelW,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: palette.border),
                ),

                // Technical Audio & File Section
                _buildMetaRow(
                  palette,
                  'Format:',
                  _formatAudioExt(t.path),
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'Bitrate:',
                  _formatBitrate(_bitrateBps),
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'Sample rate:',
                  _sampleRateHz != null && _sampleRateHz! > 0
                      ? '$_sampleRateHz Hz'
                      : '—',
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'Channels:',
                  _channels != null && _channels! > 0 ? '$_channels' : '—',
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'File size:',
                  _formatFileSize(_fileSizeBytes),
                  labelWidth: sectionLabelW,
                ),
                _buildMetaRow(
                  palette,
                  'File path:',
                  t.path,
                  selectable: true,
                  labelWidth: sectionLabelW,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.isDesktop ? 22 : 18,
            8,
            widget.isDesktop ? 22 : 18,
            widget.isDesktop ? 16 : 14,
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              key: const Key('track_properties_close_button'),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.textPrimary,
                side: BorderSide(color: palette.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              onPressed: widget.onClose,
              child: const Text('Close'),
            ),
          ),
        ),
      ],
    );
  }
}
