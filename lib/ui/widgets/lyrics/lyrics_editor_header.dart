import 'package:material_ui/material_ui.dart';

import '../../../core/lyrics/lyrics_storage_service.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';

/// Extensible header for [showLyricsEditorModal]:
/// - Top title row with track subtitle and close button.
/// - Mode-switcher strip (currently `Edit`, structured so future `Sync` and
///   `Search` modes plug in cleanly above the format tabs).
/// - 5 independent format tabs (`TTML`, `JSON`, `LRC`, `TXT`, `Embedded`) with
///   saved-content dot indicators and an `"Active"` priority badge.
class LyricsEditorHeader extends StatelessWidget {
  final Track track;
  final LyricsFormat selectedFormat;
  final TrackLyricsSnapshot? snapshot;
  final bool isMobileSheet;
  final ValueChanged<LyricsFormat> onSelectFormat;
  final VoidCallback onClose;

  const LyricsEditorHeader({
    super.key,
    required this.track,
    required this.selectedFormat,
    required this.snapshot,
    required this.isMobileSheet,
    required this.onSelectFormat,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isMobileSheet)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: palette.textSecondary.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        // Top title row
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Edit Lyrics',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.title} • ${track.artistsDisplay}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('lyrics_editor_close_button'),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              style: IconButton.styleFrom(
                enabledMouseCursor: SystemMouseCursors.click,
              ),
              icon: Icon(Icons.close_rounded, color: palette.textSecondary),
              tooltip: 'Close',
              onPressed: onClose,
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Mode header slot (extensible for future Sync / Search tabs)
        Row(
          children: [
            Container(
              key: const Key('lyrics_editor_mode_edit'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: palette.accent.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.edit_note_rounded, size: 15, color: palette.accent),
                  const SizedBox(width: 5),
                  Text(
                    'Raw Text',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // 5 Independent Format Tabs: TTML, JSON, LRC, TXT, Embedded
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < LyricsFormat.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _FormatTabChip(
                  format: LyricsFormat.values[i],
                  isSelected: selectedFormat == LyricsFormat.values[i],
                  hasSavedContent:
                      snapshot?.hasContent(LyricsFormat.values[i]) ?? false,
                  isActiveSource:
                      snapshot?.activeFormat == LyricsFormat.values[i],
                  onTap: () => onSelectFormat(LyricsFormat.values[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _FormatTabChip extends StatelessWidget {
  final LyricsFormat format;
  final bool isSelected;
  final bool hasSavedContent;
  final bool isActiveSource;
  final VoidCallback onTap;

  const _FormatTabChip({
    required this.format,
    required this.isSelected,
    required this.hasSavedContent,
    required this.isActiveSource,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final bg = isSelected
        ? palette.accent.withValues(alpha: 0.18)
        : palette.bg.withValues(alpha: 0.65);
    final borderColor = isSelected ? palette.accent : palette.border;
    final textColor = isSelected ? palette.accent : palette.textPrimary;

    return InkWell(
      key: Key('lyrics_format_tab_${format.ext}'),
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasSavedContent) ...[
              Container(
                key: Key('lyrics_format_dot_${format.ext}'),
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isSelected ? palette.accent : palette.textSecondary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              format.label,
              style: TextStyle(
                color: textColor,
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            if (isActiveSource) ...[
              const SizedBox(width: 6),
              Container(
                key: Key('lyrics_format_active_${format.ext}'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Active',
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
