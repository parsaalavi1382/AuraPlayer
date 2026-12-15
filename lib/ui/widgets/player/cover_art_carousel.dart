part of '../player_bars.dart';

/// Shared Hero tag connecting the active track artwork in the bottom
/// MiniPlayer bar to the centered active cover in [FullScreenPlayerSheet].
const Object _kActiveCoverHeroTag = 'aura_active_cover_hero';

/// Wraps the active track's [ArtworkWidget] in a [Hero] with a smooth
/// border-radius and scale flight shuttle. Only attached to the single active
/// cover so adjacent/outgoing covers never collide on the Hero tag.
Widget _buildActiveCoverHero({
  required Track? track,
  required double size,
  required double borderRadius,
  bool enabled = true,
  Key? artworkKey,
}) {
  final art = ArtworkWidget(
    key: artworkKey,
    track: track,
    size: size,
    borderRadius: borderRadius,
  );
  if (!enabled || track == null) return art;
  return Hero(
    tag: _kActiveCoverHeroTag,
    flightShuttleBuilder: (
      flightContext,
      animation,
      flightDirection,
      fromHeroContext,
      toHeroContext,
    ) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return AnimatedBuilder(
        animation: curved,
        builder: (context, _) {
          final t = flightDirection == HeroFlightDirection.push
              ? curved.value
              : 1.0 - curved.value;
          final radius = lerpDouble(8.0, 16.0, t) ?? borderRadius;
          return LayoutBuilder(
            builder: (context, constraints) {
              final dim = constraints.biggest.shortestSide.isFinite &&
                      constraints.biggest.shortestSide > 0
                  ? constraints.biggest.shortestSide
                  : size;
              return ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: ArtworkWidget(
                  track: track,
                  size: dim,
                  borderRadius: radius,
                ),
              );
            },
          );
        },
      );
    },
    child: art,
  );
}

/// Horizontally animated album cover for [FullScreenPlayerSheet]:
/// - **Mobile (`Android` / `iOS`)**: Full-width `PageView.builder` where each
///   page binds directly to `queue[index]` (never global `currentTrack`),
///   eliminating 1-frame cover flashes and state-echo double jumps.
/// - **Desktop (`Windows` / `macOS` / `Linux`)**: Short 56px horizontal slide
///   combined with cross-fade inside a `size + 120px` container wrapped in a
///   horizontal `ShaderMask` (`BlendMode.dstIn`) so edges feather cleanly into
///   the blurred backdrop without bleeding into Queue or Lyrics panels.
class _AnimatedCoverCarousel extends ConsumerStatefulWidget {
  final Track? track;
  final double size;
  final double borderRadius;
  final bool fullWidthMobile;
  final Key? artworkKey;

  const _AnimatedCoverCarousel({
    required this.track,
    required this.size,
    this.borderRadius = 16.0,
    this.fullWidthMobile = false,
    this.artworkKey,
  });

  @override
  ConsumerState<_AnimatedCoverCarousel> createState() =>
      _AnimatedCoverCarouselState();
}

class _AnimatedCoverCarouselState extends ConsumerState<_AnimatedCoverCarousel>
    with SingleTickerProviderStateMixin {
  static const double _desktopSlideOffset = 56.0;
  static const double _desktopFeatherPad = 60.0;

  late final AnimationController _slideCtrl;
  late final CurvedAnimation _slideCurve;

  // Desktop transition state
  Track? _displayedTrack;
  Track? _outgoingTrack;
  int _lastTransitionId = -1;
  TrackTransitionDirection _activeSlideDir = TrackTransitionDirection.none;

  // Mobile PageView state
  PageController? _pageCtrl;
  int? _userSwipedToIndex;
  bool _programmaticAnimating = false;
  int _lastSyncedQueueIndex = -1;
  int _lastQueueLength = 0;
  String? _lastSyncedTrackPath;

  bool get _enableTouchSwipe => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _displayedTrack = widget.track;
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _outgoingTrack = null;
          _activeSlideDir = TrackTransitionDirection.none;
          if (mounted) setState(() {});
        }
      });
    _slideCurve = CurvedAnimation(
      parent: _slideCtrl,
      curve: Curves.easeOutCubic,
    );

    if (widget.fullWidthMobile) {
      final snap = ref.read(playbackStateProvider);
      final initial = snap.queue.isNotEmpty
          ? snap.queueIndex.clamp(0, snap.queue.length - 1)
          : 0;
      _lastSyncedQueueIndex = initial;
      _lastQueueLength = snap.queue.length;
      _lastSyncedTrackPath =
          snap.queue.isNotEmpty ? snap.queue[initial] : null;
      _pageCtrl = PageController(initialPage: initial);
    }
  }

  @override
  void dispose() {
    _pageCtrl?.dispose();
    _slideCurve.dispose();
    _slideCtrl.dispose();
    super.dispose();
  }

  void _syncDesktopTransition(
    Track? currentTrack,
    int transitionId,
    TrackTransitionDirection dir,
  ) {
    if (_lastTransitionId == -1) {
      _lastTransitionId = transitionId;
      _displayedTrack = currentTrack;
      return;
    }
    if (transitionId == _lastTransitionId) {
      if (_displayedTrack?.path != currentTrack?.path) {
        _displayedTrack = currentTrack;
      }
      return;
    }
    _lastTransitionId = transitionId;

    if (dir == TrackTransitionDirection.none ||
        _displayedTrack?.path == currentTrack?.path) {
      _outgoingTrack = null;
      _activeSlideDir = TrackTransitionDirection.none;
      _displayedTrack = currentTrack;
      _slideCtrl.stop();
      return;
    }

    _outgoingTrack = _displayedTrack;
    _displayedTrack = currentTrack;
    _activeSlideDir = dir;
    _slideCtrl.forward(from: 0.0);
  }

  void _syncMobilePage(List<String> queue, int queueIndex) {
    if (queue.isEmpty) return;
    final queueLength = queue.length;
    final target = queueIndex.clamp(0, queueLength - 1);
    final targetTrackPath = queue[target];

    // If this state update is the echo of the user's own swipe, consume it
    // without triggering any animateToPage/jumpToPage echo.
    if (_userSwipedToIndex == target) {
      _userSwipedToIndex = null;
      _lastSyncedQueueIndex = target;
      _lastQueueLength = queueLength;
      _lastSyncedTrackPath = targetTrackPath;
      return;
    }

    final sameTrackReordered =
        targetTrackPath == _lastSyncedTrackPath && _lastSyncedTrackPath != null;
    final queueLengthChanged = queueLength != _lastQueueLength;
    if (target == _lastSyncedQueueIndex &&
        !queueLengthChanged &&
        sameTrackReordered) {
      return;
    }

    _lastSyncedQueueIndex = target;
    _lastQueueLength = queueLength;
    _lastSyncedTrackPath = targetTrackPath;

    final pc = _pageCtrl;
    if (pc == null) return;

    // When Shuffle / queue reorder moves the active track to a new index while
    // the playing track itself has NOT changed, silently jumpToPage immediately
    // (guarded by _programmaticAnimating) so there is zero slide or cover flash.
    if (sameTrackReordered) {
      if (pc.hasClients && pc.page?.round() != target) {
        _programmaticAnimating = true;
        try {
          pc.jumpToPage(target);
        } finally {
          _programmaticAnimating = false;
        }
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !pc.hasClients) return;
          if (pc.page?.round() != target) {
            _programmaticAnimating = true;
            try {
              pc.jumpToPage(target);
            } finally {
              _programmaticAnimating = false;
            }
          }
        });
      }
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !pc.hasClients) return;
      final currentPage = pc.page?.round();
      if (currentPage == target) return;
      if (queueLengthChanged) {
        _programmaticAnimating = true;
        try {
          pc.jumpToPage(target);
        } finally {
          _programmaticAnimating = false;
        }
      } else {
        _programmaticAnimating = true;
        pc
            .animateToPage(
              target,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              _programmaticAnimating = false;
            });
      }
    });
  }

  void _onMobilePageChanged(int newPage) {
    if (_programmaticAnimating) return;
    final snap = ref.read(playbackStateProvider);
    if (newPage < 0 || newPage >= snap.queue.length) return;
    if (newPage == snap.queueIndex) return;

    _userSwipedToIndex = newPage;
    _lastSyncedQueueIndex = newPage;
    _lastSyncedTrackPath = snap.queue[newPage];
    final dir = newPage > snap.queueIndex
        ? TrackTransitionDirection.forward
        : TrackTransitionDirection.backward;
    unawaited(
      ref.read(playbackControllerProvider).playQueueIndex(
            newPage,
            transition: dir,
          ),
    );
  }

  Widget _buildMobileEdgeToEdgeViewport(double size, double radius) {
    ref.listen<(List<String>, int)>(
      playbackStateProvider.select((s) => (s.queue, s.queueIndex)),
      (_, next) => _syncMobilePage(next.$1, next.$2),
    );

    final (queue, queueIndex) = ref.watch(
      playbackStateProvider.select((s) => (s.queue, s.queueIndex)),
    );
    final library = ref.watch(libraryProvider);

    if (queue.isEmpty) {
      return SizedBox(
        width: double.infinity,
        height: size,
        child: Center(
          child: _buildActiveCoverHero(
            track: widget.track,
            size: size,
            borderRadius: radius,
            artworkKey: widget.artworkKey,
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: size,
      child: PageView.custom(
        controller: _pageCtrl,
        physics: _enableTouchSwipe
            ? const PageScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        onPageChanged: _onMobilePageChanged,
        childrenDelegate: SliverChildBuilderDelegate(
          (context, index) {
            final pagePath = queue[index];
            final pageTrack = library.trackByPath(pagePath);
            final isActive = index == queueIndex;
            return Center(
              key: ValueKey<String>('mobile_cover_page_$pagePath'),
              child: _buildActiveCoverHero(
                track: pageTrack,
                size: size,
                borderRadius: radius,
                enabled: isActive,
                artworkKey: ValueKey<String>(pagePath),
              ),
            );
          },
          childCount: queue.length,
          findChildIndexCallback: (key) {
            if (key is ValueKey<String>) {
              const prefix = 'mobile_cover_page_';
              final val = key.value;
              if (val.startsWith(prefix)) {
                final path = val.substring(prefix.length);
                final idx = queue.indexOf(path);
                return idx >= 0 ? idx : null;
              }
            }
            return null;
          },
        ),
      ),
    );
  }

  Widget _buildDesktopFeatheredSlide(double size, double radius) {
    final (transitionId, transitionDir) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.transitionId, s.transitionDirection),
      ),
    );
    _syncDesktopTransition(widget.track, transitionId, transitionDir);

    final outerW = size + _desktopFeatherPad * 2;
    final edgeFrac = (_desktopFeatherPad / outerW).clamp(0.05, 0.35);

    return SizedBox(
      width: size,
      height: size,
      child: OverflowBox(
        maxWidth: outerW,
        minWidth: outerW,
        maxHeight: size,
        minHeight: size,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [0.0, edgeFrac, 1.0 - edgeFrac, 1.0],
          ).createShader(bounds),
          child: AnimatedBuilder(
            animation: _slideCurve,
            builder: (context, _) {
              if (_activeSlideDir != TrackTransitionDirection.none &&
                  _outgoingTrack != null &&
                  _slideCtrl.isAnimating) {
                final t = _slideCurve.value;
                final forward =
                    _activeSlideDir == TrackTransitionDirection.forward;
                final outDx = forward
                    ? -_desktopSlideOffset * t
                    : _desktopSlideOffset * t;
                final inDx = forward
                    ? _desktopSlideOffset * (1.0 - t)
                    : -_desktopSlideOffset * (1.0 - t);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: Transform.translate(
                        offset: Offset(outDx, 0),
                        child: Opacity(
                          opacity: (1.0 - t).clamp(0.0, 1.0),
                          child: ArtworkWidget(
                            track: _outgoingTrack,
                            size: size,
                            borderRadius: radius,
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Transform.translate(
                        offset: Offset(inDx, 0),
                        child: Opacity(
                          opacity: t.clamp(0.0, 1.0),
                          child: _buildActiveCoverHero(
                            track: _displayedTrack,
                            size: size,
                            borderRadius: radius,
                            artworkKey: widget.artworkKey,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }

              return Center(
                child: _buildActiveCoverHero(
                  track: _displayedTrack,
                  size: size,
                  borderRadius: radius,
                  artworkKey: widget.artworkKey,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final radius = widget.borderRadius;

    return widget.fullWidthMobile
        ? _buildMobileEdgeToEdgeViewport(size, radius)
        : _buildDesktopFeatheredSlide(size, radius);
  }
}
