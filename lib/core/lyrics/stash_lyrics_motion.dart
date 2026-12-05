// Synced and word-by-word lyrics motion, physics, and visual choreography ported from and inspired by Stash (https://github.com/rawnaldclark/Stash) under GPL-3.0.

import 'dart:math' as math;

import '../../models/lyric_line.dart';

/// Direct 1:1 Dart port of `rawnaldclark/Stash`:
/// - `LyricsMotion.kt` (CubicSpline, MotionSpring, LyricsMotion, GlyphMotion,
///   DotMotion, EmphasisMotion, extrapolatedPositionMs)
/// - `LyricsBreaks.kt` (InstrumentalBreak, instrumentalBreakAt, linesWithBreaks,
///   ttmlBreakAt, breakNoteAlpha)
/// - `LyricsModeModel.kt` & `LyricsView.kt` layout/timing constants
///
/// Pure Dart (zero Flutter UI dependencies) so every curve, spring, and timing
/// rule is unit-testable.

// ─── Natural Cubic Spline (`LyricsMotion.kt`) ─────────────────────────────────

class CubicSpline {
  final List<double> _xs;
  final List<double> _ys;
  late final List<double> _m;

  CubicSpline(List<double> xs, List<double> ys)
      : _xs = List<double>.unmodifiable(xs),
        _ys = List<double>.unmodifiable(ys) {
    final n = _xs.length;
    _m = List<double>.filled(n, 0.0);
    if (n > 2) {
      final a = List<double>.filled(n, 0.0);
      final b = List<double>.filled(n, 0.0);
      final c = List<double>.filled(n, 0.0);
      final d = List<double>.filled(n, 0.0);
      b[0] = 1.0;
      b[n - 1] = 1.0;
      for (var i = 1; i < n - 1; i++) {
        final h0 = _xs[i] - _xs[i - 1];
        final h1 = _xs[i + 1] - _xs[i];
        a[i] = h0;
        b[i] = 2.0 * (h0 + h1);
        c[i] = h1;
        d[i] = 6.0 * ((_ys[i + 1] - _ys[i]) / h1 - (_ys[i] - _ys[i - 1]) / h0);
      }
      for (var i = 1; i < n; i++) {
        final w = a[i] / b[i - 1];
        b[i] -= w * c[i - 1];
        d[i] -= w * d[i - 1];
      }
      _m[n - 1] = d[n - 1] / b[n - 1];
      for (var i = n - 2; i >= 0; i--) {
        _m[i] = (d[i] - c[i] * _m[i + 1]) / b[i];
      }
    }
  }

  double at(double x) {
    var i = 0;
    while (i < _xs.length - 2 && x > _xs[i + 1]) {
      i++;
    }
    final h = _xs[i + 1] - _xs[i];
    final l = _xs[i + 1] - x;
    final r = x - _xs[i];
    return _m[i] * l * l * l / (6.0 * h) +
        _m[i + 1] * r * r * r / (6.0 * h) +
        (_ys[i] / h - _m[i] * h / 6.0) * l +
        (_ys[i + 1] / h - _m[i + 1] * h / 6.0) * r;
  }
}

// ─── Underdamped Spring (`MotionSpring` / Fraktality's `spr`) ─────────────────

class MotionSpring {
  final double frequency;
  final double damping;
  double _p;
  double _v = 0.0;
  double _g;

  MotionSpring(double start, this.frequency, this.damping)
      : _p = start,
        _g = start;

  double get value => _p;

  void setGoal(double goal) {
    _g = goal;
  }

  void snapTo(double goal) {
    _g = goal;
    _p = goal;
    _v = 0.0;
  }

  double step(double dt) {
    final d = damping;
    final f = frequency * 2.0 * math.pi; // Hz -> rad/s
    final t = dt;
    final q = math.exp(-d * f * t);
    final c = math.sqrt(1.0 - d * d);
    final i = math.cos(t * f * c);
    final j = math.sin(t * f * c);
    final z = j / c;
    final y = j / (f * c);
    final o = _p - _g;
    _p = (o * (i + z * d) + _v * y) * q + _g;
    _v = (_v * (i - z * d) - o * (z * f)) * q;
    return _p;
  }

  bool canSleep() {
    if (_v * _v > 1e-4) return false;
    final o = _p - _g;
    const eps = 1.0 / 3840.0;
    return o * o <= eps * eps;
  }
}

// ─── Stash `LyricsMotion` Constants & Splines ─────────────────────────────────

abstract final class StashLyricsMotion {
  static const int phaseUpcoming = 0;
  static const int phaseActive = 1;
  static const int phaseSung = 2;

  // Spring constants (Stash / Spicy: LyricsAnimator.ts)
  static const double scaleFreq = 0.88;
  static const double scaleDamp = 0.64;
  static const double yFreq = 1.45;
  static const double yDamp = 0.4;
  static const double glowFreq = 1.18;
  static const double glowDamp = 0.56;

  // Gradient sweep: position runs -20% -> 100% with a 20% soft edge
  static const double gradientStart = -0.2;
  static const double gradientSpan = 1.2;
  static const double gradientEdge = 0.2;

  static const int emphasisMinMs = 1000;
  static const int letterTailMs = 250;
  static const double sungLetterGlow = 0.2;

  static const int interludeMinGapMs = instrumentalMinGapMs;
  static const double interludePaddingMs = -550.0;
  static const int interludePreHiddenMs = 500;

  static const int maxExtrapolationMs = 400;

  static final CubicSpline wordScale = _spline([
    (0.0, 0.95),
    (0.7, 1.0505),
    (1.0, 1.0),
  ]);
  static final CubicSpline wordY = _spline([
    (0.0, 1.0 / 100.0),
    (0.9, -(1.0 / 60.0)),
    (1.0, 0.0),
  ]);
  static final CubicSpline glow = _spline([
    (0.0, 0.0),
    (0.15, 1.0),
    (0.6, 1.0),
    (1.0, 0.0),
  ]);
  static final CubicSpline letterScale = _spline([
    (0.0, 0.95),
    (0.7, 1.175),
    (1.0, 1.0),
  ]);
  static final CubicSpline letterY = _spline([
    (0.0, 1.0 / 100.0),
    (0.9, -(1.0 / 56.0)),
    (1.0, 0.0),
  ]);

  static final CubicSpline dotScale = _spline([
    (0.0, 0.75),
    (0.7, 1.05),
    (1.0, 1.0),
  ]);
  static final CubicSpline dotY = _spline([
    (0.0, 0.0),
    (0.9, -0.12),
    (1.0, 0.0),
  ]);
  static final CubicSpline dotGlow = _spline([
    (0.0, 0.0),
    (0.6, 1.0),
    (1.0, 1.0),
  ]);
  static final CubicSpline dotOpacity = _spline([
    (0.0, 0.35),
    (0.6, 1.0),
    (1.0, 1.0),
  ]);

  static CubicSpline _spline(List<(double, double)> pts) => CubicSpline(
        pts.map((p) => p.$1).toList(),
        pts.map((p) => p.$2).toList(),
      );

  static int phaseOf(int posMs, int startMs, int endMs) {
    if (posMs < startMs) return phaseUpcoming;
    if (posMs >= endMs) return phaseSung;
    return phaseActive;
  }

  static double progressOf(int posMs, int startMs, int endMs) {
    final span = math.max(1, endMs - startMs);
    return ((posMs - startMs) / span).clamp(0.0, 1.0);
  }

  static double gradientFor(int phase, double progress) {
    switch (phase) {
      case phaseActive:
        return gradientStart + gradientSpan * progress;
      case phaseSung:
        return 1.0;
      default:
        return gradientStart;
    }
  }

  static double stillProgress(int phase) =>
      phase == phaseUpcoming ? 0.0 : 1.0;

  static double stillGradient(int phase) =>
      phase == phaseUpcoming ? gradientStart : 1.0;

  static double easeSinOut(double t) => math.sin(t * (math.pi / 2.0));

  static int extrapolatedPositionMs(
    int positionMs,
    int elapsedMs,
    double speed,
  ) =>
      positionMs + (elapsedMs * speed).truncate();
}

// ─── `GlyphMotion`, `DotMotion`, `EmphasisMotion` ─────────────────────────────

class GlyphMotion {
  final MotionSpring _scaleSpring;
  final MotionSpring _ySpring;
  final MotionSpring _glowSpring;

  double scale;
  double yOffset;
  double glow;
  double gradient;

  GlyphMotion(
    CubicSpline scaleSpline,
    CubicSpline ySpline,
    double progress,
    double initialGradient,
  )   : _scaleSpring = MotionSpring(
          scaleSpline.at(progress),
          StashLyricsMotion.scaleFreq,
          StashLyricsMotion.scaleDamp,
        ),
        _ySpring = MotionSpring(
          ySpline.at(progress),
          StashLyricsMotion.yFreq,
          StashLyricsMotion.yDamp,
        ),
        _glowSpring = MotionSpring(
          StashLyricsMotion.glow.at(progress),
          StashLyricsMotion.glowFreq,
          StashLyricsMotion.glowDamp,
        ),
        scale = scaleSpline.at(progress),
        yOffset = ySpline.at(progress),
        glow = StashLyricsMotion.glow.at(progress),
        gradient = initialGradient;

  void setGoals(
    double scaleGoal,
    double yGoal,
    double glowGoal,
    double gradientValue,
  ) {
    _scaleSpring.setGoal(scaleGoal);
    _ySpring.setGoal(yGoal);
    _glowSpring.setGoal(glowGoal);
    gradient = gradientValue;
  }

  void step(double dt) {
    scale = _scaleSpring.step(dt);
    yOffset = _ySpring.step(dt);
    glow = _glowSpring.step(dt);
  }

  bool asleep() =>
      _scaleSpring.canSleep() && _ySpring.canSleep() && _glowSpring.canSleep();

  void settle(
    double scaleGoal,
    double yGoal,
    double glowGoal,
    double gradientValue,
  ) {
    _scaleSpring.snapTo(scaleGoal);
    _ySpring.snapTo(yGoal);
    _glowSpring.snapTo(glowGoal);
    scale = scaleGoal;
    yOffset = yGoal;
    glow = glowGoal;
    gradient = gradientValue;
  }
}

class DotMotion {
  final MotionSpring _scaleSpring;
  final MotionSpring _ySpring;
  final MotionSpring _glowSpring;
  final MotionSpring _opacitySpring;

  double scale;
  double yOffset;
  double glow;
  double opacity;

  DotMotion(double progress)
      : _scaleSpring =
            MotionSpring(StashLyricsMotion.dotScale.at(progress), 0.7, 0.6),
        _ySpring =
            MotionSpring(StashLyricsMotion.dotY.at(progress), 1.25, 0.4),
        _glowSpring =
            MotionSpring(StashLyricsMotion.dotGlow.at(progress), 1.0, 0.5),
        _opacitySpring =
            MotionSpring(StashLyricsMotion.dotOpacity.at(progress), 1.0, 0.5),
        scale = StashLyricsMotion.dotScale.at(progress),
        yOffset = StashLyricsMotion.dotY.at(progress),
        glow = StashLyricsMotion.dotGlow.at(progress),
        opacity = StashLyricsMotion.dotOpacity.at(progress);

  void setGoals(double progress) {
    _scaleSpring.setGoal(StashLyricsMotion.dotScale.at(progress));
    _ySpring.setGoal(StashLyricsMotion.dotY.at(progress));
    _glowSpring.setGoal(StashLyricsMotion.dotGlow.at(progress));
    _opacitySpring.setGoal(StashLyricsMotion.dotOpacity.at(progress));
  }

  void step(double dt) {
    scale = _scaleSpring.step(dt);
    yOffset = _ySpring.step(dt);
    glow = _glowSpring.step(dt);
    opacity = _opacitySpring.step(dt);
  }

  bool asleep() =>
      _scaleSpring.canSleep() &&
      _ySpring.canSleep() &&
      _glowSpring.canSleep() &&
      _opacitySpring.canSleep();

  void settle(double progress) {
    setGoals(progress);
    _scaleSpring.snapTo(StashLyricsMotion.dotScale.at(progress));
    _ySpring.snapTo(StashLyricsMotion.dotY.at(progress));
    _glowSpring.snapTo(StashLyricsMotion.dotGlow.at(progress));
    _opacitySpring.snapTo(StashLyricsMotion.dotOpacity.at(progress));
    scale = _scaleSpring.value;
    yOffset = _ySpring.value;
    glow = _glowSpring.value;
    opacity = _opacitySpring.value;
  }
}

class EmphasisMotion {
  final GlyphMotion word;
  final List<GlyphMotion> letters;

  EmphasisMotion(int letterCount, double initialProgress)
      : word = GlyphMotion(
          StashLyricsMotion.wordScale,
          StashLyricsMotion.wordY,
          initialProgress,
          0.0,
        ),
        letters = List<GlyphMotion>.generate(
          letterCount,
          (_) => GlyphMotion(
            StashLyricsMotion.letterScale,
            StashLyricsMotion.letterY,
            initialProgress,
            initialProgress >= 1.0 ? 1.0 : StashLyricsMotion.gradientStart,
          ),
        );

  void settleStill(int phase) {
    final p = StashLyricsMotion.stillProgress(phase);
    word.settle(
      StashLyricsMotion.wordScale.at(p),
      StashLyricsMotion.wordY.at(p),
      StashLyricsMotion.glow.at(p),
      0.0,
    );
    final grad = StashLyricsMotion.stillGradient(phase);
    for (final l in letters) {
      l.settle(
        StashLyricsMotion.letterScale.at(p),
        StashLyricsMotion.letterY.at(p),
        StashLyricsMotion.glow.at(p),
        grad,
      );
    }
  }

  /// Returns true when nothing is moving and the syllable is not ACTIVE.
  bool update(int posMs, int startMs, int endMs, double dt) {
    final phase = StashLyricsMotion.phaseOf(posMs, startMs, endMs);
    final wp = switch (phase) {
      StashLyricsMotion.phaseActive =>
        StashLyricsMotion.progressOf(posMs, startMs, endMs),
      StashLyricsMotion.phaseSung => 1.0,
      _ => 0.0,
    };
    word.setGoals(
      StashLyricsMotion.wordScale.at(wp),
      StashLyricsMotion.wordY.at(wp),
      StashLyricsMotion.glow.at(wp),
      0.0,
    );
    word.step(dt);
    var settled = phase != StashLyricsMotion.phaseActive && word.asleep();

    final n = letters.length;
    if (n == 0) return settled;

    final slice =
        math.max(1, endMs - startMs - StashLyricsMotion.letterTailMs) / n;
    final rel = (posMs - startMs).toDouble();
    var activeIdx = -1;
    var activePct = 0.0;
    if (phase == StashLyricsMotion.phaseActive && rel >= 0.0) {
      final idx = (rel / slice).floor();
      if (idx >= 0 && idx < n) {
        activeIdx = idx;
        activePct = (rel - idx * slice) / slice;
      }
    }

    final restScale = StashLyricsMotion.letterScale.at(0.0);
    final restY = StashLyricsMotion.letterY.at(0.0);
    final restGlow = StashLyricsMotion.glow.at(0.0);

    for (var k = 0; k < n; k++) {
      final letterStart = k * slice;
      final int letterPhase;
      if (rel < letterStart) {
        letterPhase = StashLyricsMotion.phaseUpcoming;
      } else if (rel >= letterStart + slice) {
        letterPhase = StashLyricsMotion.phaseSung;
      } else {
        letterPhase = StashLyricsMotion.phaseActive;
      }

      var tScale = restScale;
      var tY = restY;
      var tGlow = restGlow;
      var tGrad = StashLyricsMotion.gradientStart;

      if (phase == StashLyricsMotion.phaseSung) {
        tScale = StashLyricsMotion.letterScale.at(1.0);
        tY = StashLyricsMotion.letterY.at(1.0);
        tGlow = StashLyricsMotion.glow.at(1.0);
        tGrad = 1.0;
      } else if (phase == StashLyricsMotion.phaseActive) {
        if (activeIdx != -1) {
          final dist = (k - activeIdx).abs().toDouble();
          final falloff = 1.0 / (1.0 + math.pow(dist, 2.8));
          final glowFalloff = 1.0 / (1.0 + dist * 0.9);
          tScale +=
              (StashLyricsMotion.letterScale.at(activePct) - restScale) *
                  falloff;
          tY += (StashLyricsMotion.letterY.at(activePct) - restY) * falloff;
          tGlow +=
              (StashLyricsMotion.glow.at(activePct) - restGlow) * glowFalloff;
        }
        if (letterPhase == StashLyricsMotion.phaseUpcoming) {
          tScale = restScale;
          tY = restY;
          tGlow = restGlow;
        } else if (letterPhase == StashLyricsMotion.phaseSung &&
            activeIdx == -1) {
          tGlow = StashLyricsMotion.glow.at(StashLyricsMotion.sungLetterGlow);
        }
        tGrad = switch (letterPhase) {
          StashLyricsMotion.phaseUpcoming => StashLyricsMotion.gradientStart,
          StashLyricsMotion.phaseSung => 1.0,
          _ => k == activeIdx
              ? StashLyricsMotion.gradientStart +
                  StashLyricsMotion.gradientSpan *
                      StashLyricsMotion.easeSinOut(activePct)
              : StashLyricsMotion.gradientStart,
        };
      }

      letters[k].setGoals(tScale, tY, tGlow, tGrad);
      letters[k].step(dt);
      if (!letters[k].asleep()) settled = false;
    }
    return settled;
  }
}

// ─── `LyricsBreaks.kt` ────────────────────────────────────────────────────────

const int instrumentalMinGapMs = 3000;
const int breakNotesCount = 3;
const double breakNoteDim = 0.35;
const double breakNoteBreathLow = 0.6;
const int breakBreathMs = 2400;

class InstrumentalBreak {
  final int startMs;
  final int? endMs;

  const InstrumentalBreak(this.startMs, this.endMs);

  int? get durationMs => endMs != null ? endMs! - startMs : null;

  bool get isLong {
    final dur = durationMs;
    return dur == null || dur >= instrumentalMinGapMs;
  }

  double? progress(int positionMs) {
    final length = durationMs;
    if (length == null) return null;
    if (length <= 0) return 1.0;
    return ((positionMs - startMs) / length).clamp(0.0, 1.0);
  }
}

InstrumentalBreak? instrumentalBreakAt(List<LyricLine> lines, int index) {
  if (index < 0 || index >= lines.length) return null;
  final line = lines[index];
  if (line.text.trim().isNotEmpty) return null;
  int? next;
  for (var i = index + 1; i < lines.length; i++) {
    if (lines[i].text.trim().isNotEmpty) {
      next = lines[i].timestampMs;
      break;
    }
  }
  return InstrumentalBreak(line.timestampMs, next);
}

List<LyricLine> linesWithBreaks(List<LyricLine> lines) {
  LyricLine? firstSung;
  for (final l in lines) {
    if (l.text.trim().isNotEmpty) {
      firstSung = l;
      break;
    }
  }
  if (firstSung == null) return lines;

  final out = <LyricLine>[];
  if (firstSung.timestampMs >= instrumentalMinGapMs) {
    out.add(
      LyricLine(timestamp: 0.0, endTime: firstSung.timestamp, text: ''),
    );
  }
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.text.trim().isNotEmpty) {
      out.add(line);
    } else if (out.isNotEmpty && out.last.text.trim().isEmpty) {
      // Fold consecutive blank lines into one break row.
      continue;
    } else if (instrumentalBreakAt(lines, i)?.isLong == true) {
      out.add(line);
    }
  }
  return out;
}

double breakNoteAlpha(int index, double? progress, double? breathPhase) {
  final reached = progress == null || progress >= index / breakNotesCount;
  if (!reached) return breakNoteDim;
  if (breathPhase == null) return 1.0;
  final wave = 0.5 +
      0.5 *
          math.sin(
            2.0 * math.pi * (breathPhase - index / (2.0 * breakNotesCount)),
          );
  return breakNoteBreathLow + (1.0 - breakNoteBreathLow) * wave;
}

// ─── `LyricsModeModel.kt` & `LyricsView.kt` Layout & State Math ──────────────

const double stashLyricsSidePadDp = 24.0;
const double stashLyricsMaxFontSp = 34.0;
const double stashUpcomingAlpha = 0.51;
const double stashSungAlpha = 0.497;
const int stashLineStateMs = 300;
const int stashBlurFadeMs = 150;
const int stashFollowMs = 400;
const int stashUserScrollGraceMs = 5000;
const double stashLyricsFadeTop = 24.0;
const double stashLyricsFadeBottom = 120.0;
const double stashBreakNoteFit = 0.8;
const double stashBreakNoteSpacing = 0.45;

/// Stash's exact type scale: `min(34, (width - 2 * 24) / 14)`.
double stashLyricFontSizeSp(double widthDp, {bool compact = false}) {
  final sidePad = compact ? 14.0 : stashLyricsSidePadDp;
  final maxSp = compact ? 22.0 : stashLyricsMaxFontSp;
  final computed = math.max(0.0, widthDp - 2.0 * sidePad) / 14.0;
  return math.min(maxSp, math.max(16.0, computed));
}

/// Stash's exact anchor: `max(1.2 * fontPx, 0.16 * viewportPx)`.
double stashLyricAnchorPx(double fontPx, double viewportPx) =>
    math.max(1.2 * fontPx, 0.16 * viewportPx);

/// Stash's exact distance blur radius in dp:
/// `distance <= 1 -> 0`, `distance == 2 -> 0.04em`, `distance >= 3 -> 0.09em`,
/// converted from CSS sigma via `(sigma - 0.5) / 0.57735`.
double stashLyricBlurDp(int distance, double fontSp) {
  if (distance <= 1) return 0.0;
  final sigma = distance == 2 ? 0.04 * fontSp : 0.09 * fontSp;
  return math.max(0.0, (sigma - 0.5) / 0.57735);
}

/// Stash's `currentLineIndex` for line-synced LRC.
int stashCurrentLineIndex(List<LyricLine> lines, int positionMs) {
  if (lines.isEmpty) return 0;
  var idx = -1;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].timestampMs <= positionMs) {
      idx = i;
    } else {
      break;
    }
  }
  return idx < 0 ? 0 : idx;
}

/// Three dots share the gap in thirds; total padding of -550ms so they finish
/// before the next line (exact port of `dotWindows` in `LyricsSyllableRenderer.kt`).
List<(int, int)> stashDotWindows(int startMs, int endMs) {
  final total = (endMs - startMs).toDouble();
  final base = total / 3.0;
  final pad = StashLyricsMotion.interludePaddingMs / 3.0;
  final d1 = math.max(startMs.toDouble(), startMs + base + pad);
  final d2 = math.max(d1, startMs + base * 2.0 + pad * 2.0);
  final d3 = math.max(d2, startMs + total + StashLyricsMotion.interludePaddingMs);
  return [
    (startMs, d1.truncate()),
    (d1.truncate(), d2.truncate()),
    (d2.truncate(), d3.truncate()),
  ];
}

/// Matches Stash's `isRtlChar` + RTL script detection (Hebrew, Arabic, Persian, Urdu).
final RegExp _stashRtlCharPattern = RegExp(
  r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]',
);

bool stashIsRtlChar(String ch) => _stashRtlCharPattern.hasMatch(ch);

bool stashIsRtlLine(String text) {
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (RegExp(r'\p{L}', unicode: true).hasMatch(ch)) {
      return stashIsRtlChar(ch);
    }
  }
  return false;
}

/// Exact port of Stash's `isEmphasis(s: TtmlSyllable)`:
/// duration >= 1000ms AND no UTF-16 surrogates AND no RTL characters.
bool stashIsEmphasis(LyricSyllable syl) {
  if (syl.endMs - syl.startMs < StashLyricsMotion.emphasisMinMs) return false;
  for (final unit in syl.text.codeUnits) {
    if (unit >= 0xD800 && unit <= 0xDFFF) return false; // surrogate pair
  }
  if (_stashRtlCharPattern.hasMatch(syl.text)) return false;
  return true;
}
