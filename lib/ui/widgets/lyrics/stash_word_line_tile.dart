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
                    clockMs: widget.clockMs,
                    look: widget.look,
                    leadStyle: leadStyle,
                    bgStyle: bgStyle,
                    onTap: () {
                      resetUserScroll();
                      widget.onLineTap(item.startMs);
                    },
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
  final ValueNotifier<int> clockMs;
  final _StashLyricsLook look;
  final TextStyle leadStyle;
  final TextStyle bgStyle;
  final VoidCallback onTap;

  const _StashWordLineTile({
    required this.item,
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

  @override
  void initState() {
    super.initState();
    _phase = StashLyricsMotion.phaseOf(
      widget.clockMs.value,
      widget.item.startMs,
      widget.item.endMs,
    );
    widget.clockMs.addListener(_onClock);
  }

  @override
  void didUpdateWidget(covariant _StashWordLineTile oldWidget) {
    super.didUpdateWidget(oldWidget);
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
