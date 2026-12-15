part of '../synced_lyrics_view.dart';

class _StashSimpleSyllable extends StatefulWidget {
  final LyricSyllable syl;
  final ValueNotifier<int> clockMs;
  final TextStyle style;
  final Color bright;
  final Color dim;
  final bool isRtl;

  const _StashSimpleSyllable({
    required this.syl,
    required this.clockMs,
    required this.style,
    required this.bright,
    required this.dim,
    required this.isRtl,
  });

  @override
  State<_StashSimpleSyllable> createState() => _StashSimpleSyllableState();
}

class _StashSimpleSyllableState extends State<_StashSimpleSyllable>
    with SingleTickerProviderStateMixin {
  late GlyphMotion _motion;
  late int _phase;
  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initMotion();
    _ticker = createTicker(_onFrame);
    widget.clockMs.addListener(_onClockChange);
    if (_phase == StashLyricsMotion.phaseActive) {
      _startLoop();
    }
  }

  void _initMotion() {
    final pos = widget.clockMs.value;
    _phase = StashLyricsMotion.phaseOf(pos, widget.syl.startMs, widget.syl.endMs);
    final p = switch (_phase) {
      StashLyricsMotion.phaseActive =>
        StashLyricsMotion.progressOf(pos, widget.syl.startMs, widget.syl.endMs),
      StashLyricsMotion.phaseSung => 1.0,
      _ => 0.0,
    };
    _motion = GlyphMotion(
      StashLyricsMotion.wordScale,
      StashLyricsMotion.wordY,
      p,
      StashLyricsMotion.gradientFor(_phase, p),
    );
  }

  @override
  void didUpdateWidget(covariant _StashSimpleSyllable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syl != widget.syl) {
      _initMotion();
      _paintTick.value++;
    }
    if (oldWidget.clockMs != widget.clockMs) {
      oldWidget.clockMs.removeListener(_onClockChange);
      widget.clockMs.addListener(_onClockChange);
    }
    _onClockChange();
  }

  @override
  void dispose() {
    widget.clockMs.removeListener(_onClockChange);
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _startLoop() {
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _onClockChange() {
    final pos = widget.clockMs.value;
    final nextPhase =
        StashLyricsMotion.phaseOf(pos, widget.syl.startMs, widget.syl.endMs);
    if (nextPhase != _phase) {
      _phase = nextPhase;
      _startLoop();
    } else if (_phase == StashLyricsMotion.phaseActive && !_ticker.isActive) {
      _startLoop();
    }
  }

  void _onFrame(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastElapsed = elapsed;

    final pos = widget.clockMs.value;
    final ph = StashLyricsMotion.phaseOf(pos, widget.syl.startMs, widget.syl.endMs);
    _phase = ph;
    final p = switch (ph) {
      StashLyricsMotion.phaseActive =>
        StashLyricsMotion.progressOf(pos, widget.syl.startMs, widget.syl.endMs),
      StashLyricsMotion.phaseSung => 1.0,
      _ => 0.0,
    };
    _motion.setGoals(
      StashLyricsMotion.wordScale.at(p),
      StashLyricsMotion.wordY.at(p),
      StashLyricsMotion.glow.at(p),
      StashLyricsMotion.gradientFor(ph, p),
    );
    _motion.step(dt);
    _paintTick.value++;

    if (ph != StashLyricsMotion.phaseActive && _motion.asleep()) {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _GlyphBox(
      text: widget.syl.text,
      style: widget.style,
      motion: _motion,
      repaint: _paintTick,
      bright: widget.bright,
      dim: widget.dim,
      isRtl: widget.isRtl,
      yScale: 1.0,
      blurBase: 4.0,
      blurGain: 2.0,
      alphaGain: 0.35,
    );
  }
}

class _StashEmphasisSyllable extends StatefulWidget {
  final LyricSyllable syl;
  final ValueNotifier<int> clockMs;
  final TextStyle style;
  final Color bright;
  final Color dim;
  final bool isRtl;

  const _StashEmphasisSyllable({
    required this.syl,
    required this.clockMs,
    required this.style,
    required this.bright,
    required this.dim,
    required this.isRtl,
  });

  @override
  State<_StashEmphasisSyllable> createState() => _StashEmphasisSyllableState();
}

class _StashEmphasisSyllableState extends State<_StashEmphasisSyllable>
    with SingleTickerProviderStateMixin {
  late List<String> _letters;
  late EmphasisMotion _motion;
  late int _phase;
  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initMotion();
    _ticker = createTicker(_onFrame);
    widget.clockMs.addListener(_onClockChange);
    if (_phase == StashLyricsMotion.phaseActive) {
      _startLoop();
    }
  }

  void _initMotion() {
    _letters = widget.syl.text.split('');
    final pos = widget.clockMs.value;
    _phase = StashLyricsMotion.phaseOf(pos, widget.syl.startMs, widget.syl.endMs);
    _motion = EmphasisMotion(
      _letters.length,
      _phase == StashLyricsMotion.phaseSung ? 1.0 : 0.0,
    );
    if (_phase == StashLyricsMotion.phaseActive) {
      _motion.update(pos, widget.syl.startMs, widget.syl.endMs, 1.0 / 60.0);
    }
  }

  @override
  void didUpdateWidget(covariant _StashEmphasisSyllable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syl != widget.syl) {
      _initMotion();
      _paintTick.value++;
    }
    if (oldWidget.clockMs != widget.clockMs) {
      oldWidget.clockMs.removeListener(_onClockChange);
      widget.clockMs.addListener(_onClockChange);
    }
    _onClockChange();
  }

  @override
  void dispose() {
    widget.clockMs.removeListener(_onClockChange);
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _startLoop() {
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _onClockChange() {
    final nextPhase = StashLyricsMotion.phaseOf(
      widget.clockMs.value,
      widget.syl.startMs,
      widget.syl.endMs,
    );
    if (nextPhase != _phase) {
      _phase = nextPhase;
      _startLoop();
    } else if (_phase == StashLyricsMotion.phaseActive && !_ticker.isActive) {
      _startLoop();
    }
  }

  void _onFrame(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastElapsed = elapsed;

    final settled = _motion.update(
      widget.clockMs.value,
      widget.syl.startMs,
      widget.syl.endMs,
      dt,
    );
    _paintTick.value++;
    if (settled) {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fontPx = widget.style.fontSize ?? 24.0;
    return ValueListenableBuilder<int>(
      valueListenable: _paintTick,
      builder: (context, _, child) {
        return Transform.translate(
          offset: Offset(0, _motion.word.yOffset * fontPx),
          child: Transform.scale(
            scale: _motion.word.scale,
            child: child,
          ),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(_letters.length, (i) {
          return _GlyphBox(
            text: _letters[i],
            style: widget.style,
            motion: _motion.letters[i],
            repaint: _paintTick,
            bright: widget.bright,
            dim: widget.dim,
            isRtl: widget.isRtl,
            yScale: 2.0,
            blurBase: 4.0,
            blurGain: 12.0,
            alphaGain: 1.85,
          );
        }),
      ),
    );
  }
}

/// Exact 1:1 port of Stash's `GlyphBox`: caches the laid-out `TextPainter`
/// once per `(text, style, isRtl)` (mirroring Stash's `remember { measurer.measure }`)
/// so per-frame `paint()` does zero text shaping/layout on mobile.
class _GlyphBox extends StatefulWidget {
  final String text;
  final TextStyle style;
  final GlyphMotion motion;
  final Listenable repaint;
  final Color bright;
  final Color dim;
  final bool isRtl;
  final double yScale;
  final double blurBase;
  final double blurGain;
  final double alphaGain;

  const _GlyphBox({
    required this.text,
    required this.style,
    required this.motion,
    required this.repaint,
    required this.bright,
    required this.dim,
    required this.isRtl,
    required this.yScale,
    required this.blurBase,
    required this.blurGain,
    required this.alphaGain,
  });

  @override
  State<_GlyphBox> createState() => _GlyphBoxState();
}

class _GlyphBoxState extends State<_GlyphBox> {
  TextPainter? _cachedTp;

  @override
  void initState() {
    super.initState();
    _rebuildPainter();
  }

  @override
  void didUpdateWidget(covariant _GlyphBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.isRtl != widget.isRtl) {
      _rebuildPainter();
    }
  }

  @override
  void dispose() {
    _cachedTp?.dispose();
    _cachedTp = null;
    super.dispose();
  }

  void _rebuildPainter() {
    _cachedTp?.dispose();
    _cachedTp = TextPainter(
      text: TextSpan(
        text: widget.text,
        style: widget.style.copyWith(color: Colors.white),
      ),
      textDirection: widget.isRtl ? TextDirection.rtl : TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  Widget build(BuildContext context) {
    final tp = _cachedTp!;
    return SizedBox(
      width: tp.width,
      height: tp.height,
      child: CustomPaint(
        painter: _GlyphBoxPainter(
          cachedTp: tp,
          style: widget.style,
          motion: widget.motion,
          repaint: widget.repaint,
          bright: widget.bright,
          dim: widget.dim,
          isRtl: widget.isRtl,
          yScale: widget.yScale,
          blurBase: widget.blurBase,
          blurGain: widget.blurGain,
          alphaGain: widget.alphaGain,
        ),
      ),
    );
  }
}

class _GlyphBoxPainter extends CustomPainter {
  final TextPainter cachedTp;
  final TextStyle style;
  final GlyphMotion motion;
  final Color bright;
  final Color dim;
  final bool isRtl;
  final double yScale;
  final double blurBase;
  final double blurGain;
  final double alphaGain;

  _GlyphBoxPainter({
    required this.cachedTp,
    required this.style,
    required this.motion,
    required Listenable repaint,
    required this.bright,
    required this.dim,
    required this.isRtl,
    required this.yScale,
    required this.blurBase,
    required this.blurGain,
    required this.alphaGain,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fontPx = style.fontSize ?? 24.0;

    canvas.save();
    // Apply Stash's graphicsLayer scale + translationY
    canvas.translate(w * 0.5, h * 0.5 + motion.yOffset * fontPx * yScale);
    canvas.scale(motion.scale, motion.scale);
    canvas.translate(-w * 0.5, -h * 0.5);

    final startX = motion.gradient * w;
    final endX = startX + w * StashLyricsMotion.gradientEdge;
    final shader = ui.Gradient.linear(
      isRtl ? Offset(w - startX, 0) : Offset(startX, 0),
      isRtl ? Offset(w - endX, 0) : Offset(endX, 0),
      [bright, dim],
      const [0.0, 1.0],
      TileMode.clamp,
    );

    final bounds = Offset.zero & size;

    // Soft luminous bloom behind active/glowing glyphs (Stash `blurBase` + `blurGain`)
    final glowAlpha = (motion.glow * alphaGain).clamp(0.0, 0.95);
    if (glowAlpha > 0.01) {
      final blurSigma = (blurBase + motion.glow * blurGain) * 0.6;
      final pad = blurSigma * 3.0;
      final glowBounds = Rect.fromLTWH(-pad, -pad, w + pad * 2, h + pad * 2);
      canvas.saveLayer(
        glowBounds,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: blurSigma,
            sigmaY: blurSigma,
          )
          ..colorFilter = ui.ColorFilter.mode(
            bright.withValues(alpha: glowAlpha),
            BlendMode.srcIn,
          ),
      );
      cachedTp.paint(canvas, Offset.zero);
      canvas.restore();
    }

    canvas.saveLayer(bounds, Paint());
    cachedTp.paint(canvas, Offset.zero);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.srcIn,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlyphBoxPainter oldDelegate) =>
      oldDelegate.cachedTp != cachedTp ||
      oldDelegate.style != style ||
      oldDelegate.bright != bright ||
      oldDelegate.dim != dim ||
      oldDelegate.isRtl != isRtl ||
      oldDelegate.blurBase != blurBase ||
      oldDelegate.blurGain != blurGain ||
      oldDelegate.alphaGain != alphaGain;
}
