// Synced and word-by-word lyrics motion, physics, and visual choreography ported from and inspired by Stash (https://github.com/rawnaldclark/Stash) under GPL-3.0.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/lyrics/stash_lyrics_motion.dart';
import '../../core/providers/app_providers.dart';
import '../../models/lyric_line.dart';
import '../theme/aura_theme.dart';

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
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No offline lyrics found.\nPlace a matching .lrc, .ttml, .json, or .txt file next to the audio file, or embed lyrics tags.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  height: 1.5,
                ),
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

// ─── `_StashLyricsLook` (`LyricsView.kt`) ─────────────────────────────────────

class _StashLyricsLook {
  final double fontSize;
  final Color bright;
  final Color dim;
  final Color ink;
  final Color bgBright;
  final Color bgDim;
  final double sidePadding;
  final double lineGap;
  final double anchor;
  final double bottomRoom;

  const _StashLyricsLook({
    required this.fontSize,
    required this.bright,
    required this.dim,
    required this.ink,
    required this.bgBright,
    required this.bgDim,
    required this.sidePadding,
    required this.lineGap,
    required this.anchor,
    required this.bottomRoom,
  });

  TextStyle lineStyle({double fit = 1.0}) => TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: fontSize * fit,
        height: 1.3,
      );
}

// ─── FollowLiveLine Controller Mixin (`LyricsView.kt`) ────────────────────────

mixin _FollowLiveLineMixin<T extends StatefulWidget> on State<T> {
  final ScrollController scrollController = ScrollController();
  final GlobalKey viewportKey = GlobalKey();
  List<GlobalKey> itemKeys = const [];

  bool _placed = false;
  bool _dragging = false;
  int _lastTargetIndex = -1;
  Timer? _graceTimer;

  void initItemKeys(int count) {
    if (itemKeys.length != count) {
      itemKeys = List<GlobalKey>.generate(count, (_) => GlobalKey());
      _placed = false;
      _lastTargetIndex = -1;
    }
  }

  void disposeFollowLiveLine() {
    _graceTimer?.cancel();
    scrollController.dispose();
  }

  void onScrollNotification(ScrollNotification notification, int currentTarget) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
      _graceTimer?.cancel();
    } else if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      _graceTimer?.cancel();
      _graceTimer = Timer(
        const Duration(milliseconds: stashUserScrollGraceMs),
        () {
          if (mounted && !_dragging && _lastTargetIndex >= 0) {
            _glideTo(_lastTargetIndex, anchorPx: currentAnchorPx, animated: true);
          }
        },
      );
    }
  }

  double get currentAnchorPx;

  int _followGen = 0;

  void scheduleFollow(int index) {
    if (itemKeys.isEmpty) return;
    final target = index.clamp(0, itemKeys.length - 1);
    if (target == _lastTargetIndex && _placed) return;
    _lastTargetIndex = target;
    if (_dragging) return;

    final animated = _placed;
    _placed = true;
    final gen = ++_followGen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dragging || gen != _followGen) return;
      _glideTo(target, anchorPx: currentAnchorPx, animated: animated);
    });
  }

  Future<void> _glideTo(
    int index, {
    required double anchorPx,
    required bool animated,
  }) async {
    if (!scrollController.hasClients ||
        index < 0 ||
        index >= itemKeys.length) {
      return;
    }
    final itemCtx = itemKeys[index].currentContext;
    final viewCtx = viewportKey.currentContext;
    if (itemCtx == null || viewCtx == null) return;

    final itemBox = itemCtx.findRenderObject() as RenderBox?;
    final viewBox = viewCtx.findRenderObject() as RenderBox?;
    if (itemBox == null || viewBox == null || !itemBox.attached) return;

    final offsetInView = itemBox.localToGlobal(Offset.zero, ancestor: viewBox);
    final delta = offsetInView.dy - anchorPx;
    final pos = scrollController.position;
    final targetOffset = (scrollController.offset + delta)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);

    if ((targetOffset - scrollController.offset).abs() < 1.0) return;

    if (animated) {
      await scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: stashFollowMs),
        curve: Curves.fastOutSlowIn,
      );
    } else {
      scrollController.jumpTo(targetOffset);
    }
  }
}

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
                  onTap: () => widget.onLineTap(line.timestampMs),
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
    with SingleTickerProviderStateMixin {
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
      )..repeat();
    } else {
      _breath?.dispose();
      _breath = null;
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
