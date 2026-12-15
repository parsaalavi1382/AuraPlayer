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

part 'lyrics_editor_banners.dart';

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
          _DisplaySourceBar(
            selectedFormat: _selectedFormat,
            preferredSource: _preferredSource,
            hasSavedInTab: hasSavedInTab,
            onSelectSource: _setDisplaySource,
          ),
          const SizedBox(height: 8),
          // Live detected badge + Out-of-order warning + Copy from... utility row
          _DetectedFormatBar(
            detection: detection,
            copyableFormats: copyableFormats,
            onCopyFrom: (sourceFormat) {
              final src = _snapshot?.rawByFormat[sourceFormat] ?? '';
              if (src.isEmpty) return;
              _detectDebounce?.cancel();
              setState(() {
                _textCtrl.text = src;
                _drafts[_selectedFormat] = src;
                _detection = LyricsStorageService.detectFormat(src);
              });
            },
          ),
          // Smart format mismatch banner
          if (mismatchTarget != null) ...[
            const SizedBox(height: 8),
            _FormatMismatchBanner(
              selectedFormat: _selectedFormat,
              targetFormat: mismatchTarget,
              detectedBadgeLabel: detection.badgeLabel,
              onMove: () => _moveTextToTab(mismatchTarget),
            ),
          ],
          // Embedded tag write unavailable recovery banner
          if (_embeddedFallbackNotice != null) ...[
            const SizedBox(height: 8),
            _EmbeddedFallbackBanner(
              notice: _embeddedFallbackNotice!,
              busy: _busy,
              onSaveAsSidecar: (fmt) => _saveCurrentFormat(overrideFormat: fmt),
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
          _LyricsEditorFooter(
            selectedFormat: _selectedFormat,
            busy: _busy,
            hasSavedInTab: hasSavedInTab,
            onDelete: _deleteCurrentFormat,
            onClose: () => Navigator.of(context).pop(),
            onSave: () => _saveCurrentFormat(),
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
