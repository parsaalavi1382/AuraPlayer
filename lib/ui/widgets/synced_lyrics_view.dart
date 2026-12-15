// Synced and word-by-word lyrics motion, physics, and visual choreography ported from and inspired by Stash (https://github.com/rawnaldclark/Stash) under GPL-3.0.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/lyrics/stash_lyrics_motion.dart';
import '../../core/providers/app_providers.dart';
import '../../models/lyric_line.dart';
import '../theme/aura_theme.dart';
import 'lyrics/lyrics_editor_modal.dart';


part 'lyrics/lyrics_follow_mixin.dart';
part 'lyrics/stash_word_line_tile.dart';
part 'lyrics/stash_syllable_glyphs.dart';
part 'lyrics/interlude_break_tile.dart';
part 'lyrics/standard_line_tile.dart';

/// Direct 1:1 Flutter port of `rawnaldclark/Stash`'s lyrics engine:
/// - `LyricsMode.kt` (`LyricsPane`, `LyricsLook`, edge fade `24dp` top / `120dp` bottom)
/// - `LyricsSyllableRenderer.kt` (Word-by-Word Apple TTML / Spicy JSON & Enhanced LRC
///   syllable sweep, `MotionSpring` physics, `EmphasisSyllable` letter wave for >=1s
///   non-RTL syllables, `InterludeItem` 3 bouncing dots for >=3s gaps, duets & adlibs)
/// - `LyricsView.kt` (`LyricsLineRenderer` with `SUNG_ALPHA = 0.497`,
///   `UPCOMING_ALPHA = 0.51`, distance blur, `InstrumentalBreakNotes` ♪ row,
///   `FollowLiveLine` 400ms `FastOutSlowIn` glide + 5000ms user-drag grace)
/// - Plain unsynced lyrics rendered in a noticeably smaller `14sp` reading font
///
/// The ONLY customization from Stash is replacing its active/highlight text color
/// (and past-line resting tint) with our app's `Theme.of(context).colorScheme.primary`.
class SyncedLyricsView extends ConsumerStatefulWidget {
  final bool compact;
  final ParsedLyrics? lyricsOverride;
  final double? positionOverride;

  const SyncedLyricsView({
    super.key,
    this.compact = false,
    this.lyricsOverride,
    this.positionOverride,
  });

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<int> _clockMs = ValueNotifier<int>(0);
  late final Ticker _ticker;
  final Stopwatch _tickWatch = Stopwatch();

  int _basePositionMs = 0;
  bool _isPlaying = false;
  bool _isSynced = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tickWatch.stop();
    _clockMs.dispose();
    super.dispose();
  }

  /// Smooth 60/120fps playhead clock: extrapolates continuously between
  /// `positionStream` ticks while playing so mobile word-by-word and
  /// line-synced lyrics never stall between platform position updates.
  void _onTick(Duration _) {
    if (!_isPlaying || !_isSynced) return;
    final nextMs = StashLyricsMotion.extrapolatedPositionMs(
      _basePositionMs,
      _tickWatch.elapsedMilliseconds,
      1.0,
    );
    if (nextMs != _clockMs.value) {
      _clockMs.value = nextMs;
    }
  }

  void _setClockMs(int ms) {
    if (_clockMs.value == ms) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _clockMs.value != ms) {
          _clockMs.value = ms;
        }
      });
    } else {
      _clockMs.value = ms;
    }
  }

  void _syncClock({
    required int reportedPositionMs,
    required bool isPlaying,
    required bool isSynced,
  }) {
    _isPlaying = isPlaying;
    _isSynced = isSynced;

    if (widget.positionOverride != null) {
      _basePositionMs = reportedPositionMs;
      _setClockMs(reportedPositionMs);
      if (_ticker.isActive) _ticker.stop();
      _tickWatch.stop();
      return;
    }

    if (reportedPositionMs != _basePositionMs || !_tickWatch.isRunning) {
      _basePositionMs = reportedPositionMs;
      _setClockMs(reportedPositionMs);
      _tickWatch
        ..reset()
        ..start();
    }

    if (isPlaying && isSynced) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      _tickWatch.stop();
      _setClockMs(reportedPositionMs);
    }
  }

  void _onSeekToMs(int targetMs) {
    final sec = targetMs / 1000.0;
    final ctrl = ref.read(playbackControllerProvider);
    ctrl.seek(sec);
    ctrl.play();
    _basePositionMs = targetMs;
    _tickWatch
      ..reset()
      ..start();
    _clockMs.value = targetMs;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final (isPlaying, _) = ref.watch(
      playbackStateProvider.select((s) => (s.isPlaying, s.currentTrackPath)),
    );
    final controller = ref.read(playbackControllerProvider);

    // Sync clock smoothly on position updates without rebuilding the lyrics tree.
    ref.listen<double>(
      playbackStateProvider.select((s) => s.positionSeconds),
      (_, nextSec) {
        if (widget.positionOverride != null) return;
        final reportedMs = controller.isNativePlaying
            ? controller.livePlayerPosition.inMilliseconds
            : (nextSec * 1000.0).round();
        final delta = reportedMs - _clockMs.value;
        if (delta.abs() > 180) {
          _syncClock(
            reportedPositionMs: reportedMs,
            isPlaying: _isPlaying,
            isSynced: _isSynced,
          );
        } else if (delta.abs() > 25 && _isPlaying && _isSynced) {
          // Gently nudge base position to stay phase-locked with audio without jitter.
          _basePositionMs += (delta * 0.35).round();
        }
      },
    );

    final lyricsAsync = widget.lyricsOverride != null
        ? AsyncData(widget.lyricsOverride!)
        : ref.watch(currentLyricsProvider);

    return lyricsAsync.when(
      loading: () {
        if (_ticker.isActive) _ticker.stop();
        return const Center(child: CircularProgressIndicator());
      },
      error: (_, _) {
        if (_ticker.isActive) _ticker.stop();
        return Center(
          child: Text(
            'Unable to load lyrics.',
            style: TextStyle(color: palette.textSecondary),
          ),
        );
      },
      data: (lyrics) {
        if (lyrics.isEmpty) {
          if (_ticker.isActive) _ticker.stop();
          final activeTrack = ref.watch(currentTrackProvider);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'No offline lyrics found.\nPlace a matching .lrc, .ttml, .json, or .txt file next to the audio file, or embed lyrics tags.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                  if (activeTrack != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const Key('lyrics_empty_add_edit_button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.textPrimary,
                        backgroundColor:
                            palette.surface.withValues(alpha: 0.45),
                        side: BorderSide(color: palette.border),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => showLyricsEditorModal(
                        context,
                        track: activeTrack,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text(
                        'Add / Edit Lyrics',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        final livePosMs = widget.positionOverride != null
            ? (widget.positionOverride! * 1000.0).round()
            : (controller.isNativePlaying
                ? controller.livePlayerPosition.inMilliseconds
                : (ref.read(playbackStateProvider).positionSeconds * 1000.0)
                    .round());

        _syncClock(
          reportedPositionMs: livePosMs,
          isPlaying: isPlaying && widget.positionOverride == null,
          isSynced: lyrics.isSynced,
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final viewportW =
                constraints.maxWidth.isFinite ? constraints.maxWidth : 393.0;
            final viewportH =
                constraints.maxHeight.isFinite ? constraints.maxHeight : 480.0;

            final fontSp =
                stashLyricFontSizeSp(viewportW, compact: widget.compact);
            final anchor = stashLyricAnchorPx(fontSp, viewportH);

            // ONLY customization from Stash: active/highlight & past-line tint
            // use our active theme accent (`colorScheme.primary`).
            final bright = colorScheme.primary;
            final dim =
                colorScheme.onSurface.withValues(alpha: isLight ? 0.38 : 0.35);

            final look = _StashLyricsLook(
              fontSize: fontSp,
              bright: bright,
              dim: dim,
              ink: bright,
              bgBright: bright.withValues(alpha: bright.a * 0.82),
              bgDim: dim.withValues(alpha: dim.a * 0.80),
              sidePadding: widget.compact ? 14.0 : stashLyricsSidePadDp,
              lineGap: fontSp * 0.2,
              anchor: anchor,
              bottomRoom: math.max(0.0, viewportH - anchor),
            );

            Widget body;
            if (!lyrics.isSynced) {
              body = _StashPlainRenderer(
                text: lyrics.lines.map((l) => l.text).join('\n'),
                look: look,
                onSurface: colorScheme.onSurface,
                compact: widget.compact,
              );
            } else if (lyrics.hasWordTiming) {
              body = _StashSyllableRenderer(
                key: ValueKey('words_${lyrics.source}_${lyrics.rawText.hashCode}'),
                lines: lyrics.lines,
                clockMs: _clockMs,
                look: look,
                onLineTap: _onSeekToMs,
              );
            } else {
              body = _StashLineRenderer(
                key: ValueKey('lines_${lyrics.source}_${lyrics.rawText.hashCode}'),
                lines: lyrics.lines,
                clockMs: _clockMs,
                look: look,
                onLineTap: _onSeekToMs,
              );
            }

            // Stash's `lyricsEdgeFade`: 24dp top fade, 120dp bottom fade.
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) {
                final h = rect.height;
                if (h <= stashLyricsFadeTop + stashLyricsFadeBottom) {
                  return const LinearGradient(
                    colors: [Colors.black, Colors.black],
                  ).createShader(rect);
                }
                return LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [
                    Colors.transparent,
                    Colors.black,
                    Colors.black,
                    Colors.transparent,
                  ],
                  stops: [
                    0.0,
                    stashLyricsFadeTop / h,
                    (h - stashLyricsFadeBottom) / h,
                    1.0,
                  ],
                ).createShader(rect);
              },
              child: body,
            );
          },
        );
      },
    );
  }
}

