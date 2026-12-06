part of '../synced_lyrics_view.dart';

// ─── Interlude Dots (`LyricsSyllableRenderer.kt`) ─────────────────────────────

class _StashInterludeTile extends StatefulWidget {
  final _StashInterludeItemData item;
  final ValueNotifier<int> clockMs;
  final _StashLyricsLook look;

  const _StashInterludeTile({
    required this.item,
    required this.clockMs,
    required this.look,
  });

  @override
  State<_StashInterludeTile> createState() => _StashInterludeTileState();
}

class _StashInterludeTileState extends State<_StashInterludeTile> {
  late bool _visible;
  late List<(int, int)> _windows;

  @override
  void initState() {
    super.initState();
    _windows = stashDotWindows(widget.item.startMs, widget.item.endMs);
    _visible = _computeVisible();
    widget.clockMs.addListener(_onClock);
  }

  @override
  void didUpdateWidget(covariant _StashInterludeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _windows = stashDotWindows(widget.item.startMs, widget.item.endMs);
    }
    if (oldWidget.clockMs != widget.clockMs) {
      oldWidget.clockMs.removeListener(_onClock);
      widget.clockMs.addListener(_onClock);
    }
    _onClock();
  }

  @override
  void dispose() {
    widget.clockMs.removeListener(_onClock);
    super.dispose();
  }

  bool _computeVisible() {
    final pos = widget.clockMs.value;
    return pos >= widget.item.startMs &&
        pos < widget.item.endMs - StashLyricsMotion.interludePreHiddenMs;
  }

  void _onClock() {
    final next = _computeVisible();
    if (next != _visible && mounted) {
      setState(() => _visible = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fontPx = widget.look.fontSize;
    final dotBox = fontPx * 0.62;
    final dotSpacing = fontPx * 0.12;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: _visible ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 360),
      curve: _visible ? Curves.easeOutBack : Curves.easeOutCubic,
      builder: (context, expand, child) {
        final clamped = expand.clamp(0.0, 1.0);
        return Align(
          alignment: widget.item.oppositeAligned
              ? Alignment.centerRight
              : Alignment.centerLeft,
          heightFactor: clamped,
          child: Opacity(
            opacity: clamped,
            child: Transform.scale(
              scale: math.max(0.0, expand),
              alignment: widget.item.oppositeAligned
                  ? Alignment.topRight
                  : Alignment.topLeft,
              child: child,
            ),
          ),
        );
      },
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.look.sidePadding,
          vertical: 8,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _windows.length; i++) ...[
              if (i > 0) SizedBox(width: dotSpacing),
              _StashInterludeDot(
                startMs: _windows[i].$1,
                endMs: _windows[i].$2,
                clockMs: widget.clockMs,
                ink: widget.look.ink,
                boxSize: dotBox,
                fontPx: fontPx,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StashInterludeDot extends StatefulWidget {
  final int startMs;
  final int endMs;
  final ValueNotifier<int> clockMs;
  final Color ink;
  final double boxSize;
  final double fontPx;

  const _StashInterludeDot({
    required this.startMs,
    required this.endMs,
    required this.clockMs,
    required this.ink,
    required this.boxSize,
    required this.fontPx,
  });

  @override
  State<_StashInterludeDot> createState() => _StashInterludeDotState();
}

class _StashInterludeDotState extends State<_StashInterludeDot>
    with SingleTickerProviderStateMixin {
  late DotMotion _motion;
  late int _phase;
  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initMotion();
    _ticker = createTicker(_onFrame);
    widget.clockMs.addListener(_onClock);
    if (_phase == StashLyricsMotion.phaseActive) _startLoop();
  }

  void _initMotion() {
    final pos = widget.clockMs.value;
    _phase = StashLyricsMotion.phaseOf(pos, widget.startMs, widget.endMs);
    final p = switch (_phase) {
      StashLyricsMotion.phaseActive =>
        StashLyricsMotion.progressOf(pos, widget.startMs, widget.endMs),
      StashLyricsMotion.phaseSung => 1.0,
      _ => 0.0,
    };
    _motion = DotMotion(p);
  }

  @override
  void dispose() {
    widget.clockMs.removeListener(_onClock);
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

  void _onClock() {
    final next = StashLyricsMotion.phaseOf(
      widget.clockMs.value,
      widget.startMs,
      widget.endMs,
    );
    if (next != _phase) {
      _phase = next;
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
    final ph = StashLyricsMotion.phaseOf(pos, widget.startMs, widget.endMs);
    _phase = ph;
    final p = switch (ph) {
      StashLyricsMotion.phaseActive =>
        StashLyricsMotion.progressOf(pos, widget.startMs, widget.endMs),
      StashLyricsMotion.phaseSung => 1.0,
      _ => 0.0,
    };
    _motion.setGoals(p);
    _motion.step(dt);
    _paintTick.value++;
    if (ph != StashLyricsMotion.phaseActive && _motion.asleep()) {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.boxSize,
      height: widget.boxSize,
      child: CustomPaint(
        painter: _InterludeDotPainter(
          motion: _motion,
          repaint: _paintTick,
          ink: widget.ink,
          fontPx: widget.fontPx,
        ),
      ),
    );
  }
}

class _InterludeDotPainter extends CustomPainter {
  final DotMotion motion;
  final Color ink;
  final double fontPx;

  _InterludeDotPainter({
    required this.motion,
    required Listenable repaint,
    required this.ink,
    required this.fontPx,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.30 * motion.scale;
    final c = Offset(
      size.width * 0.5,
      size.height * 0.5 + motion.yOffset * fontPx * 1.3,
    );
    final g = motion.glow;
    if (g > 0.02) {
      final glowR = r * 2.6;
      final glowPaint = Paint()
        ..shader = ui.Gradient.radial(
          c,
          glowR,
          [
            ink.withValues(alpha: (0.35 * g * motion.opacity).clamp(0.0, 1.0)),
            Colors.transparent,
          ],
        );
      canvas.drawCircle(c, glowR, glowPaint);
    }
    canvas.drawCircle(
      c,
      r,
      Paint()..color = ink.withValues(alpha: motion.opacity.clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(covariant _InterludeDotPainter oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.fontPx != fontPx;
}

