import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/lyrics/lyrics_storage_service.dart';
import '../../../core/metadata/embedded_metadata_writer.dart';
import '../../../core/metadata/pending_tag_write_service.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/storage/app_storage_guard.dart';
import '../../../core/utils/path_utils.dart';
import '../../../models/track.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import 'lyrics_editor_header.dart';

/// Opens the responsive multi-format **Edit Lyrics** editor across Desktop &
/// Mobile:
/// - **Desktop (`>= 700px`):** centered large `Dialog` (`maxWidth: 740`,
///   `maxHeight: 680`).
/// - **Mobile (`< 700px`):** opaque full-screen `MaterialPageRoute` with solid
///   theme surface background so `FullPlayer` and live blurs never repaint
///   behind the soft keyboard.
Future<void> showLyricsEditorModal(
  BuildContext context, {
  required Track track,
}) async {
  if (!context.mounted) return;
  final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;

  if (isDesktop) {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.auraColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.auraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740, maxHeight: 680),
          child: _LyricsEditorBody(track: track, isMobilePage: false),
        ),
      ),
    );
    return;
  }

  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (routeCtx) => Scaffold(
        key: const Key('lyrics_editor_mobile_scaffold'),
        backgroundColor: Theme.of(routeCtx).colorScheme.surface,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: _LyricsEditorBody(track: track, isMobilePage: true),
        ),
      ),
    ),
  );
}

class _LyricsEditorBody extends ConsumerStatefulWidget {
  final Track track;
  final bool isMobilePage;

  const _LyricsEditorBody({
    required this.track,
    required this.isMobilePage,
  });

  @override
  ConsumerState<_LyricsEditorBody> createState() => _LyricsEditorBodyState();
}

class _LyricsEditorBodyState extends ConsumerState<_LyricsEditorBody> {
  final TextEditingController _textCtrl = TextEditingController();
  final Map<LyricsFormat, String> _drafts = <LyricsFormat, String>{};

  TrackLyricsSnapshot? _snapshot;
  LyricsFormat _selectedFormat = LyricsFormat.lrc;
  String _preferredSource = 'auto';
  bool _loading = true;
  bool _busy = false;
  String? _embeddedFallbackNotice;
  Timer? _detectDebounce;
  LyricsFormatDetection _detection = const LyricsFormatDetection(
    suggestedFormat: null,
    badgeLabel: 'Empty',
  );

  @override
  void initState() {
    super.initState();
    _loadSnapshot(selectActiveTab: true);
  }

  @override
  void dispose() {
    _detectDebounce?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _scheduleDetection(String raw) {
    _detectDebounce?.cancel();
    _detectDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final next = LyricsStorageService.detectFormat(raw);
      if (next.suggestedFormat != _detection.suggestedFormat ||
          next.badgeLabel != _detection.badgeLabel ||
          next.hasOutOfOrderTimestamps != _detection.hasOutOfOrderTimestamps) {
        setState(() => _detection = next);
      }
    });
  }

  Future<void> _loadSnapshot({bool selectActiveTab = false}) async {
    final db = ref.read(appDatabaseProvider);
    final pref = await db.getTrackLyricsSourcePreference(widget.track.path);
    final snap = await LyricsStorageService.loadAllFormats(
      widget.track.path,
      preferredSource: pref,
    );
    if (!mounted) return;
    _detectDebounce?.cancel();
    setState(() {
      _preferredSource = pref;
      _snapshot = snap;
      _loading = false;
      if (selectActiveTab) {
        _selectedFormat = snap.activeFormat ?? LyricsFormat.lrc;
      }
      final nextText = _drafts[_selectedFormat] ??
          snap.rawByFormat[_selectedFormat] ??
          '';
      _textCtrl.text = nextText;
      _detection = LyricsStorageService.detectFormat(nextText);
    });
  }

  void _invalidateLyricsIfNeeded() {
    ref.invalidate(trackLyricsSourcePrefProvider(widget.track.path));
    final activePath = ref.read(playbackStateProvider).currentTrackPath;
    if (activePath != null && pathsEqual(activePath, widget.track.path)) {
      ref.invalidate(currentLyricsProvider);
    }
  }

  Future<void> _setDisplaySource(String source) async {
    if (_busy || source == _preferredSource) return;
    final db = ref.read(appDatabaseProvider);
    await db.setTrackLyricsSourcePreference(widget.track.path, source);
    _invalidateLyricsIfNeeded();
    await _loadSnapshot();
    if (!mounted) return;
    final label = source == 'auto'
        ? 'Auto (Default)'
        : (LyricsFormat.fromSource(source)?.label ?? source);
    _showSnack('Display source set to $label');
  }

  void _selectFormat(LyricsFormat next) {
    if (next == _selectedFormat) return;
    _detectDebounce?.cancel();
    _drafts[_selectedFormat] = _textCtrl.text;
    final nextText = _drafts[next] ?? _snapshot?.rawByFormat[next] ?? '';
    setState(() {
      _selectedFormat = next;
      _embeddedFallbackNotice = null;
      _textCtrl.text = nextText;
      _detection = LyricsStorageService.detectFormat(nextText);
    });
  }

  LyricsFormat? _mismatchTarget(LyricsFormatDetection detection) {
    // Embedded tags natively store any lyrics format — never show Move banner.
    if (_selectedFormat == LyricsFormat.embedded) return null;
    final suggested = detection.suggestedFormat;
    if (suggested == null || suggested == _selectedFormat) return null;
    // Plain/unsynced text is valid in .lrc, .txt, and embedded; only suggest
    // moving to .lrc when editing in structured formats (.ttml or .json).
    if (suggested == LyricsFormat.txt) {
      if (_selectedFormat == LyricsFormat.ttml ||
          _selectedFormat == LyricsFormat.json) {
        return LyricsFormat.lrc;
      }
      return null;
    }
    return suggested;
  }

  void _moveTextToTab(LyricsFormat target) {
    _detectDebounce?.cancel();
    final textToMove = _textCtrl.text;
    // Clear the source tab's in-memory buffer (without touching disk) and
    // overwrite the target tab's buffer completely.
    _drafts[_selectedFormat] = '';
    _drafts[target] = textToMove;
    setState(() {
      _selectedFormat = target;
      _embeddedFallbackNotice = null;
      _textCtrl.text = textToMove;
      _detection = LyricsStorageService.detectFormat(textToMove);
    });
  }

  void _showSnack(
    String message, {
    bool isError = false,
    SnackBarAction? action,
  }) {
    if (!mounted) return;
    final palette = context.auraColors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? palette.danger : null,
        behavior: SnackBarBehavior.floating,
        action: action,
      ),
    );
  }

  Future<void> _saveCurrentFormat({LyricsFormat? overrideFormat}) async {
    if (_busy) return;
    final target = overrideFormat ?? _selectedFormat;
    final content = _textCtrl.text;

    final validationError =
        LyricsStorageService.validateBeforeSave(target, content);
    if (validationError != null) {
      _showSnack(validationError, isError: true);
      return;
    }

    setState(() {
      _busy = true;
      _embeddedFallbackNotice = null;
    });

    final LyricsOperationResult res;
    if (target.isSidecar) {
      if (content.trim().isEmpty) {
        res = await LyricsStorageService.deleteSidecarLyrics(
          widget.track.path,
          target,
        );
      } else {
        res = await LyricsStorageService.writeSidecarLyrics(
          widget.track.path,
          target,
          content,
        );
      }
    } else {
      final activePath = ref.read(playbackStateProvider).currentTrackPath;
      final isActivePlaying =
          activePath != null && pathsEqual(activePath, widget.track.path);
      if (isActivePlaying) {
        if (!EmbeddedMetadataWriter.isSupportedPath(widget.track.path)) {
          res = const LyricsOperationResult(
            success: false,
            embeddedUnavailable: true,
            error:
                'Direct embedded tag writing is not supported for this file format. Save as a sidecar .lrc or .txt file instead.',
          );
        } else if (!await AppStorageGuard.ensureFullAccess(context: context)) {
          res = const LyricsOperationResult(
            success: false,
            error:
                'All Files Access permission is required to save embedded lyrics.',
          );
        } else {
          await PendingTagWriteService.enqueue(
            ref.read(appDatabaseProvider),
            widget.track.path,
            MetadataPatch(
              updateEmbeddedLyrics: true,
              embeddedLyrics: content,
            ),
          );
          res = LyricsOperationResult(
            success: true,
            savedPath: widget.track.path,
            message: content.trim().isEmpty
                ? 'Cleared embedded lyrics (will write to file when track changes)'
                : 'Saved embedded lyrics (will write to file when track changes)',
          );
        }
      } else {
        final ctrl = ref.read(playbackControllerProvider);
        final libNotifier = ref.read(libraryProvider.notifier);
        libNotifier.markPathUpdating(widget.track.path);
        try {
          res = await LyricsStorageService.writeEmbeddedLyrics(
            widget.track.path,
            content,
            runUnlocked: <T>(action) =>
                ctrl.runWithFileUnlocked<T>(widget.track.path, action),
          );
        } finally {
          libNotifier.unmarkPathUpdating(widget.track.path);
        }
      }
    }

    if (!mounted) return;
    if (res.success) {
      _drafts.remove(target);
      if (overrideFormat != null) {
        _selectedFormat = overrideFormat;
      }
      _invalidateLyricsIfNeeded();
      await _loadSnapshot();
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack(res.message ?? 'Saved ${target.label} lyrics');
    } else {
      // Never wipe or overwrite the user's typed text on failure.
      _drafts[target] = content;
      setState(() {
        _busy = false;
        if (res.embeddedUnavailable) {
          _embeddedFallbackNotice = res.error;
        }
      });
      _showSnack(
        res.error ?? 'Failed to save ${target.label} lyrics',
        isError: true,
        action: res.embeddedUnavailable
            ? SnackBarAction(
                label: 'Save as .lrc',
                textColor: Colors.white,
                onPressed: () =>
                    _saveCurrentFormat(overrideFormat: LyricsFormat.lrc),
              )
            : null,
      );
    }
  }

  Future<void> _deleteCurrentFormat() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _embeddedFallbackNotice = null;
    });

    final LyricsOperationResult res;
    if (_selectedFormat.isSidecar) {
      res = await LyricsStorageService.deleteSidecarLyrics(
        widget.track.path,
        _selectedFormat,
      );
    } else {
      final activePath = ref.read(playbackStateProvider).currentTrackPath;
      final isActivePlaying =
          activePath != null && pathsEqual(activePath, widget.track.path);
      if (isActivePlaying) {
        if (!await AppStorageGuard.ensureFullAccess(context: context)) {
          res = const LyricsOperationResult(
            success: false,
            error:
                'All Files Access permission is required to clear embedded lyrics.',
          );
        } else {
          await PendingTagWriteService.enqueue(
            ref.read(appDatabaseProvider),
            widget.track.path,
            const MetadataPatch(
              updateEmbeddedLyrics: true,
              embeddedLyrics: null,
            ),
          );
          res = LyricsOperationResult(
            success: true,
            savedPath: widget.track.path,
            message:
                'Cleared embedded lyrics (will write to file when track changes)',
          );
        }
      } else {
        final ctrl = ref.read(playbackControllerProvider);
        final libNotifier = ref.read(libraryProvider.notifier);
        libNotifier.markPathUpdating(widget.track.path);
        try {
          res = await LyricsStorageService.writeEmbeddedLyrics(
            widget.track.path,
            '',
            runUnlocked: <T>(action) =>
                ctrl.runWithFileUnlocked<T>(widget.track.path, action),
          );
        } finally {
          libNotifier.unmarkPathUpdating(widget.track.path);
        }
      }
    }

    if (!mounted) return;
    if (res.success) {
      _drafts[_selectedFormat] = '';
      _textCtrl.clear();
      _invalidateLyricsIfNeeded();
      await _loadSnapshot();
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack(res.message ?? 'Deleted ${_selectedFormat.label} lyrics');
    } else {
      setState(() => _busy = false);
      _showSnack(
        res.error ?? 'Failed to delete ${_selectedFormat.label} lyrics',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final detection = _detection;
    final mismatchTarget = _mismatchTarget(detection);
    final hasSavedInTab = _snapshot?.hasContent(_selectedFormat) ?? false;
    final copyableFormats = LyricsFormat.values
        .where(
          (f) => f != _selectedFormat && (_snapshot?.hasContent(f) ?? false),
        )
        .toList(growable: false);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        widget.isMobilePage ? 12 : 18,
        18,
        14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LyricsEditorHeader(
            track: widget.track,
            selectedFormat: _selectedFormat,
            snapshot: _snapshot,
            isMobileSheet: false,
            onSelectFormat: _selectFormat,
            onClose: () => Navigator.of(context).pop(),
          ),
          const SizedBox(height: 10),
          // Per-track Display Source selector (Auto + explicit format override)
          Wrap(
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
                selected: _preferredSource == 'auto',
                onTap: () => _setDisplaySource('auto'),
              ),
              if (hasSavedInTab)
                _DisplaySourceChip(
                  key: Key('lyrics_display_source_use_${_selectedFormat.ext}'),
                  label: _preferredSource == _selectedFormat.ext
                      ? 'Active: ${_selectedFormat.label}'
                      : 'Use ${_selectedFormat.label} for Playback',
                  selected: _preferredSource == _selectedFormat.ext,
                  onTap: () => _setDisplaySource(_selectedFormat.ext),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Live detected badge + Out-of-order warning + Copy from... utility row
          Row(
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
                  onSelected: (sourceFormat) {
                    final src = _snapshot?.rawByFormat[sourceFormat] ?? '';
                    if (src.isEmpty) return;
                    _detectDebounce?.cancel();
                    setState(() {
                      _textCtrl.text = src;
                      _drafts[_selectedFormat] = src;
                      _detection = LyricsStorageService.detectFormat(src);
                    });
                  },
                  itemBuilder: (_) => [
                    for (final f in copyableFormats)
                      PopupMenuItem<LyricsFormat>(
                        value: f,
                        child: Text('Copy from ${f.label}'),
                      ),
                  ],
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
          ),
          // Smart format mismatch banner
          if (mismatchTarget != null) ...[
            const SizedBox(height: 8),
            Container(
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
                      'Looks like ${detection.badgeLabel} inside ${_selectedFormat.label}.',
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
                    onPressed: () => _moveTextToTab(mismatchTarget),
                    child: Text('Move to ${mismatchTarget.label}'),
                  ),
                ],
              ),
            ),
          ],
          // Embedded tag write unavailable recovery banner
          if (_embeddedFallbackNotice != null) ...[
            const SizedBox(height: 8),
            Container(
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
                    _embeddedFallbackNotice!,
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
                        onPressed: _busy
                            ? null
                            : () => _saveCurrentFormat(
                                  overrideFormat: LyricsFormat.lrc,
                                ),
                        child: const Text('Save as .lrc'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const Key('lyrics_editor_fallback_save_txt'),
                        onPressed: _busy
                            ? null
                            : () => _saveCurrentFormat(
                                  overrideFormat: LyricsFormat.txt,
                                ),
                        child: const Text('Save as .txt'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Raw text editor body
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TextField(
                    key: const Key('lyrics_editor_text_field'),
                    controller: _textCtrl,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    onChanged: (v) {
                      _drafts[_selectedFormat] = v;
                      _scheduleDetection(v);
                    },
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13.5,
                      height: 1.45,
                      fontFamily: 'monospace',
                    ),
                    decoration: InputDecoration(
                      hintText: _hintForFormat(_selectedFormat),
                      hintStyle: TextStyle(
                        color: palette.textSecondary.withValues(alpha: 0.65),
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: palette.bg,
                      contentPadding: const EdgeInsets.all(14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: palette.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: palette.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: palette.accent, width: 1.4),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          // Footer actions: Delete | Close + Save
          Row(
            children: [
              TextButton.icon(
                key: const Key('lyrics_editor_delete_button'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: (!_busy && hasSavedInTab)
                    ? _deleteCurrentFormat
                    : null,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: (!_busy && hasSavedInTab)
                      ? palette.danger
                      : palette.textSecondary.withValues(alpha: 0.4),
                ),
                label: Text(
                  _selectedFormat == LyricsFormat.embedded
                      ? 'Clear Tag'
                      : 'Delete',
                  style: TextStyle(
                    color: (!_busy && hasSavedInTab)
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
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              const SizedBox(width: 6),
              FilledButton(
                key: const Key('lyrics_editor_save_button'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 40),
                ),
                onPressed: _busy ? null : () => _saveCurrentFormat(),
                child: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text('Save ${_selectedFormat.label}'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _hintForFormat(LyricsFormat format) {
    return switch (format) {
      LyricsFormat.ttml => 'Paste TTML lyrics XML here...',
      LyricsFormat.json => 'Paste JSON lyrics here...',
      LyricsFormat.lrc => 'Paste or type LRC lyrics here...',
      LyricsFormat.txt => 'Type or paste plain lyrics here...',
      LyricsFormat.embedded =>
        'Type or paste lyrics to embed in the audio file...',
    };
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
