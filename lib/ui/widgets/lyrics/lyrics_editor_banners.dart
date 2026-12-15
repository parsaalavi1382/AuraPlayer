part of 'lyrics_editor_modal.dart';

/// Stateless Display Source selector bar (`Auto (Default)` + active format override).
class _DisplaySourceBar extends StatelessWidget {
  final LyricsFormat selectedFormat;
  final String preferredSource;
  final bool hasSavedInTab;
  final ValueChanged<String> onSelectSource;

  const _DisplaySourceBar({
    required this.selectedFormat,
    required this.preferredSource,
    required this.hasSavedInTab,
    required this.onSelectSource,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Display Source:',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        _DisplaySourceChip(
          key: const Key('lyrics_display_source_auto'),
          label: 'Auto (Default)',
          selected: preferredSource == 'auto',
          onTap: () => onSelectSource('auto'),
        ),
        if (hasSavedInTab)
          _DisplaySourceChip(
            key: Key('lyrics_display_source_use_${selectedFormat.ext}'),
            label: preferredSource == selectedFormat.ext
                ? 'Active: ${selectedFormat.label}'
                : 'Use ${selectedFormat.label} for Playback',
            selected: preferredSource == selectedFormat.ext,
            onTap: () => onSelectSource(selectedFormat.ext),
          ),
      ],
    );
  }
}

class _DisplaySourceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DisplaySourceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? palette.accent.withValues(alpha: 0.18)
              : palette.bg.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? palette.accent : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 13, color: palette.accent),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? palette.accent : palette.textPrimary,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live detected format badge, out-of-order timestamp warning, and `Copy from...` menu.
class _DetectedFormatBar extends StatelessWidget {
  final LyricsFormatDetection detection;
  final List<LyricsFormat> copyableFormats;
  final ValueChanged<LyricsFormat> onCopyFrom;

  const _DetectedFormatBar({
    required this.detection,
    required this.copyableFormats,
    required this.onCopyFrom,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                key: const Key('lyrics_editor_detected_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: palette.bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  'Detected: ${detection.badgeLabel}',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (detection.hasOutOfOrderTimestamps)
                Container(
                  key: const Key('lyrics_editor_out_of_order_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 13,
                        color: Colors.amber.shade700,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Out-of-order timestamps',
                        style: TextStyle(
                          color: Colors.amber.shade700,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (copyableFormats.isNotEmpty)
          PopupMenuButton<LyricsFormat>(
            key: const Key('lyrics_editor_copy_from_button'),
            tooltip: 'Copy lyrics from another format',
            onSelected: onCopyFrom,
            itemBuilder: (_) => [
              for (final f in copyableFormats)
                PopupMenuItem<LyricsFormat>(
                  value: f,
                  child: Text('Copy from ${f.label}'),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.content_copy_rounded,
                    size: 14,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Copy from...',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Smart format mismatch suggestion banner (`Move to <Format>`).
class _FormatMismatchBanner extends StatelessWidget {
  final LyricsFormat selectedFormat;
  final LyricsFormat targetFormat;
  final String detectedBadgeLabel;
  final VoidCallback onMove;

  const _FormatMismatchBanner({
    required this.selectedFormat,
    required this.targetFormat,
    required this.detectedBadgeLabel,
    required this.onMove,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Container(
      key: const Key('lyrics_editor_mismatch_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: palette.accent.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_fix_high_rounded,
            size: 16,
            color: palette.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Looks like $detectedBadgeLabel inside ${selectedFormat.label}.',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            key: const Key('lyrics_editor_move_tab_button'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onMove,
            child: Text('Move to ${targetFormat.label}'),
          ),
        ],
      ),
    );
  }
}

/// Recovery banner shown when direct embedded tag writing is unavailable.
class _EmbeddedFallbackBanner extends StatelessWidget {
  final String notice;
  final bool busy;
  final ValueChanged<LyricsFormat> onSaveAsSidecar;

  const _EmbeddedFallbackBanner({
    required this.notice,
    required this.busy,
    required this.onSaveAsSidecar,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Container(
      key: const Key('lyrics_editor_embedded_fallback_banner'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: palette.danger.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            notice,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              OutlinedButton(
                key: const Key('lyrics_editor_fallback_save_lrc'),
                onPressed: busy ? null : () => onSaveAsSidecar(LyricsFormat.lrc),
                child: const Text('Save as .lrc'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const Key('lyrics_editor_fallback_save_txt'),
                onPressed: busy ? null : () => onSaveAsSidecar(LyricsFormat.txt),
                child: const Text('Save as .txt'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Footer actions row (`Delete` / `Clear Tag` | `Close` + `Save <Format>`).
class _LyricsEditorFooter extends StatelessWidget {
  final LyricsFormat selectedFormat;
  final bool busy;
  final bool hasSavedInTab;
  final VoidCallback onDelete;
  final VoidCallback onClose;
  final VoidCallback onSave;

  const _LyricsEditorFooter({
    required this.selectedFormat,
    required this.busy,
    required this.hasSavedInTab,
    required this.onDelete,
    required this.onClose,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Row(
      children: [
        TextButton.icon(
          key: const Key('lyrics_editor_delete_button'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: (!busy && hasSavedInTab) ? onDelete : null,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 18,
            color: (!busy && hasSavedInTab)
                ? palette.danger
                : palette.textSecondary.withValues(alpha: 0.4),
          ),
          label: Text(
            selectedFormat == LyricsFormat.embedded ? 'Clear Tag' : 'Delete',
            style: TextStyle(
              color: (!busy && hasSavedInTab)
                  ? palette.danger
                  : palette.textSecondary.withValues(alpha: 0.4),
            ),
          ),
        ),
        const Spacer(),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: busy ? null : onClose,
          child: const Text('Close'),
        ),
        const SizedBox(width: 6),
        FilledButton(
          key: const Key('lyrics_editor_save_button'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            minimumSize: const Size(0, 40),
          ),
          onPressed: busy ? null : onSave,
          child: busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('Save ${selectedFormat.label}'),
        ),
      ],
    );
  }
}
