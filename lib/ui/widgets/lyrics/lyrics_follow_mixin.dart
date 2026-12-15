part of '../synced_lyrics_view.dart';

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
  bool _isProgrammaticScroll = false;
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

  /// Cancels any active manual-scroll grace window (e.g. when the user taps a
  /// lyric line to seek directly to it).
  void resetUserScroll() {
    _dragging = false;
    _graceTimer?.cancel();
    _graceTimer = null;
  }

  void _startGraceTimer() {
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

  void onScrollNotification(ScrollNotification notification, int currentTarget) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
      _graceTimer?.cancel();
    } else if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      _startGraceTimer();
    } else if (!_isProgrammaticScroll && !_dragging) {
      // Desktop mouse-wheel / trackpad scroll notifications have dragDetails == null.
      if (notification is UserScrollNotification &&
          notification.direction != ScrollDirection.idle) {
        _startGraceTimer();
      } else if (notification is ScrollUpdateNotification &&
          notification.dragDetails == null &&
          (notification.scrollDelta?.abs() ?? 0.0) > 0.5) {
        _startGraceTimer();
      }
    }
  }

  double get currentAnchorPx;

  int _followGen = 0;

  void scheduleFollow(int index) {
    if (itemKeys.isEmpty) return;
    final target = index.clamp(0, itemKeys.length - 1);
    if (target == _lastTargetIndex && _placed) return;
    _lastTargetIndex = target;
    if (_dragging || (_graceTimer?.isActive ?? false)) return;

    final animated = _placed;
    _placed = true;
    final gen = ++_followGen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _dragging ||
          (_graceTimer?.isActive ?? false) ||
          gen != _followGen) {
        return;
      }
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

    _isProgrammaticScroll = true;
    try {
      if (animated) {
        await scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: stashFollowMs),
          curve: Curves.fastOutSlowIn,
        );
      } else {
        scrollController.jumpTo(targetOffset);
      }
    } finally {
      _isProgrammaticScroll = false;
    }
  }
}

