part of '../synced_lyrics_view.dart';

// ─── Mode 3: Line-Synced Renderer (`LyricsView.kt`) ───────────────────────────

class _StashLineRenderer extends StatefulWidget {
  final List<LyricLine> lines;
  final ValueNotifier<int> clockMs;
  final _StashLyricsLook look;
  final ValueChanged<int> onLineTap;

  const _StashLineRenderer({
    super.key,
    required this.lines,
    required this.clockMs,
    required this.look,
    required this.onLineTap,
  });

  @override
  State<_StashLineRenderer> createState() => _StashLineRendererState();
}

class _StashLineRendererState extends State<_StashLineRenderer>
    with _FollowLiveLineMixin<_StashLineRenderer> {
  late List<LyricLine> _displayLines;
  int _currentIndex = 0;

  @override
  double get currentAnchorPx => widget.look.anchor;

  @override
  void initState() {
    super.initState();
    _displayLines = linesWithBreaks(widget.lines);
    initItemKeys(_displayLines.length);
    _currentIndex =
        stashCurrentLineIndex(_displayLines, widget.clockMs.value);
    widget.clockMs.addListener(_onClock);
    scheduleFollow(_currentIndex);
  }

  @override
  void didUpdateWidget(covariant _StashLineRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines != widget.lines) {
      _displayLines = linesWithBreaks(widget.lines);
      initItemKeys(_displayLines.length);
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
    disposeFollowLiveLine();
    super.dispose();
  }

  void _onClock() {
    final next = stashCurrentLineIndex(_displayLines, widget.clockMs.value);
    if (next != _currentIndex) {
      if (mounted) {
        setState(() => _currentIndex = next);
      }
      scheduleFollow(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.look.lineStyle();
    final noteStyle = widget.look.lineStyle(fit: stashBreakNoteFit);
    final noteSpacing = widget.look.fontSize * stashBreakNoteSpacing;

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        onScrollNotification(n, _currentIndex);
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
          children: List<Widget>.generate(_displayLines.length, (index) {
            final line = _displayLines[index];
            final lit = index <= _currentIndex;
            final targetColor = lit ? widget.look.bright : widget.look.dim;
            final targetAlpha = index == _currentIndex
                ? 1.0
                : (index < _currentIndex ? stashSungAlpha : stashUpcomingAlpha);
            final lineDir = stashIsRtlLine(line.text)
                ? TextDirection.rtl
                : TextDirection.ltr;

            return KeyedSubtree(
              key: itemKeys[index],
              child: Directionality(
                textDirection: lineDir,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    resetUserScroll();
                    widget.onLineTap(line.timestampMs);
                  },
                  child: AnimatedOpacity(
                    opacity: targetAlpha,
                    duration: const Duration(milliseconds: stashLineStateMs),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.look.sidePadding,
                        vertical: widget.look.lineGap,
                      ),
                      child: line.text.trim().isEmpty
                          ? _StashInstrumentalBreakNotes(
                              style: noteStyle,
                              color: targetColor,
                              live: index == _currentIndex,
                              gap: instrumentalBreakAt(_displayLines, index),
                              clockMs: widget.clockMs,
                              spacing: noteSpacing,
                            )
                          : AnimatedScale(
                              scale: index == _currentIndex ? 1.02 : 1.0,
                              duration: const Duration(
                                milliseconds: stashLineStateMs,
                              ),
                              alignment: lineDir == TextDirection.rtl
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: DefaultTextStyle(
                                style: style.copyWith(color: targetColor),
                                child: Text(line.text),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _StashInstrumentalBreakNotes extends StatefulWidget {
  final TextStyle style;
  final Color color;
  final bool live;
  final InstrumentalBreak? gap;
  final ValueNotifier<int> clockMs;
  final double spacing;

  const _StashInstrumentalBreakNotes({
    required this.style,
    required this.color,
    required this.live,
    required this.gap,
    required this.clockMs,
    required this.spacing,
  });

  @override
  State<_StashInstrumentalBreakNotes> createState() =>
      _StashInstrumentalBreakNotesState();
}

class _StashInstrumentalBreakNotesState
    extends State<_StashInstrumentalBreakNotes>
    with TickerProviderStateMixin {
  AnimationController? _breath;
  late Listenable _mergedAnimation;

  @override
  void initState() {
    super.initState();
    _syncBreath();
  }

  @override
  void didUpdateWidget(covariant _StashInstrumentalBreakNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.live != widget.live || oldWidget.clockMs != widget.clockMs) {
      _syncBreath();
    }
  }

  void _syncBreath() {
    if (widget.live) {
      _breath ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: breakBreathMs),
      );
      if (!_breath!.isAnimating) {
        _breath!.repeat();
      }
    } else {
      _breath?.stop();
    }
    _mergedAnimation = Listenable.merge(<Listenable>[
      widget.clockMs,
      ?_breath,
    ]);
  }

  @override
  void dispose() {
    _breath?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Instrumental break',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _mergedAnimation,
        builder: (context, _) {
          final progress = widget.gap?.progress(widget.clockMs.value);
          final phase = _breath?.value;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var note = 0; note < breakNotesCount; note++) ...[
                if (note > 0) SizedBox(width: widget.spacing),
                Opacity(
                  opacity: widget.live
                      ? breakNoteAlpha(note, progress, phase)
                      : 1.0,
                  child: Text(
                    '♪',
                    style: widget.style.copyWith(color: widget.color),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ─── Plain Unsynced Renderer ──────────────────────────────────────────────────

class _StashPlainRenderer extends StatelessWidget {
  final String text;
  final _StashLyricsLook look;
  final Color onSurface;
  final bool compact;

  const _StashPlainRenderer({
    required this.text,
    required this.look,
    required this.onSurface,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final style = TextStyle(
      fontWeight: FontWeight.w400,
      fontSize: compact ? 13.5 : 14.0,
      height: 1.65,
      color: onSurface.withValues(alpha: 0.85),
    );
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        look.sidePadding,
        stashLyricsFadeTop + 8.0,
        look.sidePadding,
        stashLyricsFadeBottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            if (line.trim().isEmpty)
              SizedBox(height: (compact ? 13.5 : 14.0) * 1.65)
            else
              Text(
                line,
                textDirection:
                    stashIsRtlLine(line) ? TextDirection.rtl : TextDirection.ltr,
                textAlign: TextAlign.start,
                style: style,
              ),
        ],
      ),
    );
  }
}
