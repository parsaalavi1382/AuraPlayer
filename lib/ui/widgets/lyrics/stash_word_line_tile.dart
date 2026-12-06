part of '../synced_lyrics_view.dart';

// ─── Mode 1 & 2: Word-by-Word Renderer (`LyricsSyllableRenderer.kt`) ──────────

sealed class _StashLyricsItem {
  int get startMs;
  int get endMs;
}

class _StashLineItem extends _StashLyricsItem {
  final LyricLine line;
  _StashLineItem(this.line);

  @override
  int get startMs => line.timestampMs;
  @override
  int get endMs => line.effectiveEndMs;
}

class _StashInterludeItemData extends _StashLyricsItem {
  @override
  final int startMs;
  @override
  final int endMs;
  final bool oppositeAligned;

  _StashInterludeItemData({
    required this.startMs,
    required this.endMs,
    required this.oppositeAligned,
  });
}

List<_StashLyricsItem> _buildStashItems(List<LyricLine> lines) {
  final sungLines = lines.where((l) => l.text.trim().isNotEmpty).toList();
  final out = <_StashLyricsItem>[];
  if (sungLines.isNotEmpty &&
      sungLines.first.timestampMs >= StashLyricsMotion.interludeMinGapMs) {
    out.add(
      _StashInterludeItemData(
        startMs: 0,
        endMs: sungLines.first.timestampMs,
        oppositeAligned: sungLines.first.oppositeAligned,
      ),
    );
  }
  for (var i = 0; i < sungLines.length; i++) {
    final line = sungLines[i];
    out.add(_StashLineItem(line));
    if (i + 1 < sungLines.length) {
      final next = sungLines[i + 1];
      if (next.timestampMs - line.effectiveEndMs >=
          StashLyricsMotion.interludeMinGapMs) {
        out.add(
          _StashInterludeItemData(
            startMs: line.effectiveEndMs,
            endMs: next.timestampMs,
            oppositeAligned: next.oppositeAligned,
          ),
        );
      }
    }
  }
  return out;
}

int _activeStashItemIndex(List<_StashLyricsItem> items, int posMs) {
  if (items.isEmpty) return 0;
  for (var i = 0; i < items.length; i++) {
    if (posMs >= items[i].startMs && posMs < items[i].endMs) {
      return i;
    }
  }
  var last = -1;
  for (var i = 0; i < items.length; i++) {
    if (items[i].startMs <= posMs) {
      last = i;
    }
  }
  return last < 0 ? 0 : last;
}

class _StashSyllableRenderer extends StatefulWidget {
  final List<LyricLine> lines;
  final ValueNotifier<int> clockMs;
  final _StashLyricsLook look;
  final ValueChanged<int> onLineTap;

  const _StashSyllableRenderer({
    super.key,
    required this.lines,
    required this.clockMs,
    required this.look,
    required this.onLineTap,
  });

  @override
  State<_StashSyllableRenderer> createState() => _StashSyllableRendererState();
}

class _StashSyllableRendererState extends State<_StashSyllableRenderer>
    with _FollowLiveLineMixin<_StashSyllableRenderer> {
  late List<_StashLyricsItem> _items;
  late final ValueNotifier<int> _activeIndex = ValueNotifier<int>(0);

  @override
  double get currentAnchorPx => widget.look.anchor;

  @override
  void initState() {
    super.initState();
    _items = _buildStashItems(widget.lines);
    initItemKeys(_items.length);
    _activeIndex.value = _activeStashItemIndex(_items, widget.clockMs.value);
    widget.clockMs.addListener(_onClockChange);
    scheduleFollow(_activeIndex.value);
  }

  @override
  void didUpdateWidget(covariant _StashSyllableRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines != widget.lines) {
      _items = _buildStashItems(widget.lines);
      initItemKeys(_items.length);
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
    _activeIndex.dispose();
    disposeFollowLiveLine();
    super.dispose();
  }

  void _onClockChange() {
    final next = _activeStashItemIndex(_items, widget.clockMs.value);
    if (next != _activeIndex.value) {
      _activeIndex.value = next;
      scheduleFollow(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final leadStyle = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: widget.look.fontSize,
    );
    final bgStyle = TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: widget.look.fontSize * 0.72,
    );

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        onScrollNotification(n, _activeIndex.value);
        return false;
      },
      child: SingleChildScrollView(
        key: viewportKey,
        controller: scrollController,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.only(
          top: widget.look.anchor,
          bottom: widget.look.bottomRoom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: List<Widget>.generate(_items.length, (index) {
            final item = _items[index];
            return KeyedSubtree(
              key: itemKeys[index],
              child: switch (item) {
                _StashLineItem() => _StashWordLineTile(
                    item: item,
                    index: index,
                    activeIndex: _activeIndex,
                    clockMs: widget.clockMs,
                    look: widget.look,
                    leadStyle: leadStyle,
                    bgStyle: bgStyle,
                    onTap: () => widget.onLineTap(item.startMs),
                  ),
                _StashInterludeItemData() => _StashInterludeTile(
                    item: item,
                    clockMs: widget.clockMs,
                    look: widget.look,
                  ),
              },
            );
          }),
        ),
      ),
    );
  }
}

class _StashWordLineTile extends StatefulWidget {
  final _StashLineItem item;
  final int index;
  final ValueNotifier<int> activeIndex;
  final ValueNotifier<int> clockMs;
  final _StashLyricsLook look;
  final TextStyle leadStyle;
  final TextStyle bgStyle;
  final VoidCallback onTap;

  const _StashWordLineTile({
    required this.item,
    required this.index,
    required this.activeIndex,
    required this.clockMs,
    required this.look,
    required this.leadStyle,
    required this.bgStyle,
    required this.onTap,
  });

  @override
  State<_StashWordLineTile> createState() => _StashWordLineTileState();
}

class _StashWordLineTileState extends State<_StashWordLineTile> {
  late int _phase;
  late int _activeIdx;

  @override
  void initState() {
    super.initState();
    _phase = StashLyricsMotion.phaseOf(
      widget.clockMs.value,
      widget.item.startMs,
      widget.item.endMs,
    );
    _activeIdx = widget.activeIndex.value;
    widget.clockMs.addListener(_onClock);
    widget.activeIndex.addListener(_onActiveChange);
  }

  @override
  void didUpdateWidget(covariant _StashWordLineTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clockMs != widget.clockMs) {
      oldWidget.clockMs.removeListener(_onClock);
      widget.clockMs.addListener(_onClock);
    }
    if (oldWidget.activeIndex != widget.activeIndex) {
      oldWidget.activeIndex.removeListener(_onActiveChange);
      widget.activeIndex.addListener(_onActiveChange);
    }
    _onClock();
    _onActiveChange();
  }

  @override
  void dispose() {
    widget.clockMs.removeListener(_onClock);
    widget.activeIndex.removeListener(_onActiveChange);
    super.dispose();
  }

  void _onClock() {
    final nextPhase = StashLyricsMotion.phaseOf(
      widget.clockMs.value,
      widget.item.startMs,
      widget.item.endMs,
    );
    if (nextPhase != _phase && mounted) {
      setState(() => _phase = nextPhase);
    }
  }

  void _onActiveChange() {
    final nextActive = widget.activeIndex.value;
    if (nextActive != _activeIdx && mounted) {
      setState(() => _activeIdx = nextActive);
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetAlpha = switch (_phase) {
      StashLyricsMotion.phaseActive => 1.0,
      StashLyricsMotion.phaseSung => stashSungAlpha,
      _ => stashUpcomingAlpha,
    };

    final line = widget.item.line;
    final lineDir =
        stashIsRtlLine(line.text) ? TextDirection.rtl : TextDirection.ltr;

    // Fallback syllables if a line inside a word-synced track only has line timing.
    final leadSyllables = line.hasWordTiming
        ? line.syllables!
        : _splitPlainLineToSyllables(line);

    return Directionality(
      textDirection: lineDir,
      child: Semantics(
        label: line.text,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: AnimatedOpacity(
            opacity: targetAlpha,
            duration: const Duration(milliseconds: stashLineStateMs),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.look.sidePadding,
                vertical: widget.look.lineGap,
              ),
              child: Column(
                crossAxisAlignment: line.oppositeAligned
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  _StashGroupRow(
                    syllables: leadSyllables,
                    clockMs: widget.clockMs,
                    style: widget.leadStyle,
                    bright: widget.look.bright,
                    dim: widget.look.dim,
                    opposite: line.oppositeAligned,
                    isRtl: lineDir == TextDirection.rtl,
                  ),
                  for (final adlib in line.backgroundVocals)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _StashGroupRow(
                        syllables: adlib.hasWordTiming
                            ? adlib.syllables!
                            : _splitPlainLineToSyllables(adlib),
                        clockMs: widget.clockMs,
                        style: widget.bgStyle,
                        bright: widget.look.bgBright,
                        dim: widget.look.bgDim,
                        opposite: line.oppositeAligned,
                        isRtl: lineDir == TextDirection.rtl,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<LyricSyllable> _splitPlainLineToSyllables(LyricLine line) {
    final words = line.text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return const [];
    final totalChars = math.max(1, words.fold<int>(0, (s, w) => s + w.length));
    final span = math.max(0.05, line.endTime - line.timestamp);
    var cursor = line.timestamp;
    var charCursor = 0;
    final out = <LyricSyllable>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final start = cursor;
      final end = i == words.length - 1
          ? line.endTime
          : cursor + (w.length / totalChars) * span;
      cursor = end;
      out.add(
        LyricSyllable(
          text: w,
          startTime: start,
          endTime: end,
          charStart: charCursor,
          charEnd: charCursor + w.length,
          isBackground: line.isBackground,
          partOfWord: false,
        ),
      );
      charCursor += w.length + 1;
    }
    return out;
  }
}

class _StashGroupRow extends StatelessWidget {
  final List<LyricSyllable> syllables;
  final ValueNotifier<int> clockMs;
  final TextStyle style;
  final Color bright;
  final Color dim;
  final bool opposite;
  final bool isRtl;

  const _StashGroupRow({
    required this.syllables,
    required this.clockMs,
    required this.style,
    required this.bright,
    required this.dim,
    required this.opposite,
    required this.isRtl,
  });

  /// Exact port of `TtmlGroup.words()`: consecutive `partOfWord` syllables stay
  /// in one `Row` so `Wrap` only breaks between whole words.
  List<List<LyricSyllable>> _groupIntoWords() {
    final out = <List<LyricSyllable>>[];
    var cur = <LyricSyllable>[];
    for (final s in syllables) {
      cur.add(s);
      if (!s.partOfWord) {
        out.add(cur);
        cur = <LyricSyllable>[];
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final words = _groupIntoWords();
    final gap = (style.fontSize ?? 24.0) * 0.28;

    return RepaintBoundary(
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: opposite ? WrapAlignment.end : WrapAlignment.start,
          spacing: gap,
          runSpacing: (style.fontSize ?? 24.0) * 0.12,
          children: [
            for (final word in words)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final syl in word)
                    if (stashIsEmphasis(syl))
                      _StashEmphasisSyllable(
                        syl: syl,
                        clockMs: clockMs,
                        style: style,
                        bright: bright,
                        dim: dim,
                        isRtl: isRtl,
                      )
                    else
                      _StashSimpleSyllable(
                        syl: syl,
                        clockMs: clockMs,
                        style: style,
                        bright: bright,
                        dim: dim,
                        isRtl: isRtl,
                      ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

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

