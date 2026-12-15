import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../navigation/animated_bottom_nav_slot.dart';
import '../player_bars.dart';

/// Matches `MobileSlidingPillNavBar._barHeight`.
const double kMobileBottomNavHeight = 68.0;

/// Unified Mobile shell overlay that morphs `MobileMiniPlayerBar` smoothly into
/// the Edge-to-Edge `FullScreenPlayerSheet` via a single synchronized progress
/// (`0.0` = collapsed MiniPlayer, `1.0` = expanded Edge-to-Edge Player Screen):
/// - Expands the container from its exact docked bounds to full physical screen
///   bounds (behind both top Status Bar and bottom Navigation Bar).
/// - Interpolates the album cover rect, size, and border-radius from the
///   MiniPlayer thumbnail directly to the Full Player cover artwork.
/// - Cross-fades the blurred album backdrop & ambient gradient with MiniPlayer
///   and Full Player foreground controls.
/// - Synchronously pushes the Mobile bottom navigation bar downward off-screen
///   on main library tabs (and leaves detail views clean with zero layout jump).
/// - Supports real-time interactive vertical drag-to-dismiss (and drag-to-expand).
class MobilePlayerMorphOverlay extends ConsumerStatefulWidget {
  final Widget body;
  final Widget bottomNavBar;
  final bool showBottomNav;
  final bool isMultiSelect;
  final bool canPopUnderlying;
  final VoidCallback onPopUnderlying;

  const MobilePlayerMorphOverlay({
    super.key,
    required this.body,
    required this.bottomNavBar,
    required this.showBottomNav,
    required this.isMultiSelect,
    required this.canPopUnderlying,
    required this.onPopUnderlying,
  });

  @override
  ConsumerState<MobilePlayerMorphOverlay> createState() =>
      _MobilePlayerMorphOverlayState();
}

class _MobilePlayerMorphOverlayState
    extends ConsumerState<MobilePlayerMorphOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _expandCtrl;
  late final AnimationController _navVisCtrl;
  late final CurvedAnimation _navVisCurved;
  bool _isDragging = false;
  bool _isCoverTransitionInFlight = false;
  bool _showFlyingCoverOverlay = false;

  /// Exposed transition state (`true` while the flying cover is animating).
  bool get isCoverTransitionInFlight => _isCoverTransitionInFlight;

  @override
  void initState() {
    super.initState();
    _expandCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      reverseDuration: const Duration(milliseconds: 300),
      value: 0.0,
    )..addStatusListener(_onExpandStatusChanged);
    _navVisCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.showBottomNav ? 1.0 : 0.0,
    );
    _navVisCurved = CurvedAnimation(
      parent: _navVisCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
  }

  void _beginCoverTransition() {
    if (!_isCoverTransitionInFlight || !_showFlyingCoverOverlay) {
      setState(() {
        _isCoverTransitionInFlight = true;
        _showFlyingCoverOverlay = true;
      });
    }
  }

  void _endCoverTransitionZeroGap() {
    if (!_isCoverTransitionInFlight && !_showFlyingCoverOverlay) return;
    setState(() {
      _isCoverTransitionInFlight = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isCoverTransitionInFlight) return;
      if (_showFlyingCoverOverlay) {
        setState(() {
          _showFlyingCoverOverlay = false;
        });
      }
    });
  }

  void _onExpandStatusChanged(AnimationStatus status) {
    if (_isDragging) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _endCoverTransitionZeroGap();
    }
  }

  @override
  void didUpdateWidget(covariant MobilePlayerMorphOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showBottomNav != oldWidget.showBottomNav) {
      if (widget.showBottomNav) {
        _navVisCtrl.forward();
      } else {
        _navVisCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _expandCtrl.removeStatusListener(_onExpandStatusChanged);
    _navVisCurved.dispose();
    _expandCtrl.dispose();
    _navVisCtrl.dispose();
    super.dispose();
  }

  void _expand() {
    if (widget.isMultiSelect) return;
    _beginCoverTransition();
    _expandCtrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  void _collapse() {
    _beginCoverTransition();
    _expandCtrl.animateTo(
      0.0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleDragUpdate(DragUpdateDetails details, double dragSpan) {
    if (widget.isMultiSelect || dragSpan <= 0) return;
    final delta = details.primaryDelta ?? 0.0;
    if (!_isDragging && delta.abs() < 0.5) return;
    _isDragging = true;
    _beginCoverTransition();
    final next = (_expandCtrl.value - delta / dragSpan).clamp(0.0, 1.0);
    _expandCtrl.value = next;
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_isDragging) return;
    _isDragging = false;
    final velocity = details.primaryVelocity ?? 0.0;
    if (velocity > 350) {
      _collapse();
    } else if (velocity < -350) {
      _expand();
    } else if (_expandCtrl.value < 0.5) {
      _collapse();
    } else {
      _expand();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    ref.listen<bool>(
      currentTrackProvider.select((t) => t != null),
      (prev, hasNextTrack) {
        if (!hasNextTrack && _expandCtrl.value > 0.0) {
          _expandCtrl.value = 0.0;
        }
      },
    );
    final currentTrack = ref.watch(currentTrackProvider);
    final hasTrack = currentTrack != null;

    final padding = MediaQuery.paddingOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final topInset = padding.top;
    final bottomInset = padding.bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: Listenable.merge([_expandCtrl, _navVisCtrl]),
      builder: (context, _) {
        final t = hasTrack ? _expandCtrl.value : 0.0;
        final navVis = _navVisCurved.value;
        final isPlayerOpen = t > 0.01;
        final canPop = !isPlayerOpen && widget.canPopUnderlying;

        return PopScope(
          canPop: canPop,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (isPlayerOpen) {
              _collapse();
            } else {
              widget.onPopUnderlying();
            }
          },
          child: Scaffold(
            backgroundColor: palette.bg,
            resizeToAvoidBottomInset: false,
            body: LayoutBuilder(
              builder: (context, constraints) {
                final screenW = constraints.maxWidth;
                final screenH = constraints.maxHeight;
                final collapsedBottom =
                    bottomInset + (kMobileBottomNavHeight * navVis);
                final collapsedTop =
                    (screenH - collapsedBottom - kMobileMiniPlayerHeight)
                        .clamp(0.0, screenH);
                final dragSpan = math.max(120.0, collapsedTop);

                final currentTop = lerpDouble(collapsedTop, 0.0, t)!;
                final currentBottom = lerpDouble(collapsedBottom, 0.0, t)!;
                final showFlyingOverlay = _showFlyingCoverOverlay ||
                    (t > 0.0 && t < 1.0);

                // Target cover rect inside Mobile Full Player layout.
                final availArtH = (screenH -
                        (topInset + 56.0) -
                        (224.0 + bottomInset) -
                        24.0)
                    .clamp(160.0, screenH);
                final targetArtSize = math
                    .min(math.max(0.0, screenW - 48.0), availArtH)
                    .clamp(160.0, 320.0);
                final targetArtLeft = (screenW - targetArtSize) / 2.0;
                final targetArtTop = topInset +
                    56.0 +
                    ((availArtH + 24.0 - targetArtSize) / 2.0);
                final targetCachePx = (targetArtSize * dpr)
                    .round()
                    .clamp(128, 1024);

                final flyLeft = lerpDouble(10.0, targetArtLeft, t)!;
                final flyTop = lerpDouble(7.0, targetArtTop, t)!;
                final flySize = lerpDouble(44.0, targetArtSize, t)!;
                final flyRadius = lerpDouble(8.0, 16.0, t)!;

                final backdropOpacity = Curves.easeOut.transform(t);
                final fullContentOpacity =
                    ((t - 0.25) / 0.75).clamp(0.0, 1.0);
                final miniContentOpacity = (1.0 - t * 2.5).clamp(0.0, 1.0);
                final navSlideDown = widget.showBottomNav
                    ? (kMobileBottomNavHeight + bottomInset) * t
                    : 0.0;

                final overlayStyle = SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                  statusBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                  statusBarBrightness:
                      isDark ? Brightness.dark : Brightness.light,
                  systemNavigationBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                );

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Base library/detail navigator + bottom dock reserve.
                    Column(
                      children: [
                        Expanded(child: widget.body),
                        if (hasTrack)
                          const SizedBox(height: kMobileMiniPlayerHeight),
                        AnimatedBottomNavSlot(
                          visible: widget.showBottomNav,
                          child: SizedBox(
                            height: kMobileBottomNavHeight + bottomInset,
                          ),
                        ),
                        if (!widget.showBottomNav && hasTrack && bottomInset > 0)
                          ColoredBox(
                            color: palette.surface,
                            child: SizedBox(
                              width: double.infinity,
                              height: bottomInset,
                            ),
                          ),
                      ],
                    ),

                    // 2. Synchronized Bottom Navigation Bar (slides downward as
                    //    Player Screen expands 0.0 -> 1.0 on main tabs).
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Transform.translate(
                        key: const Key('mobile_bottom_nav_morph_transform'),
                        offset: Offset(0, navSlideDown),
                        child: AnimatedBottomNavSlot(
                          visible: widget.showBottomNav,
                          child: IgnorePointer(
                            ignoring: widget.isMultiSelect || t > 0.05,
                            child: Opacity(
                              opacity: widget.isMultiSelect ? 0.45 : 1.0,
                              child: widget.bottomNavBar,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 3. Unified Morphing MiniPlayer <-> Edge-to-Edge Player Screen.
                    if (hasTrack)
                      Positioned(
                        key: const Key('mobile_morph_player_container'),
                        left: 0,
                        right: 0,
                        top: currentTop,
                        bottom: currentBottom,
                        child: AnnotatedRegion<SystemUiOverlayStyle>(
                          value: overlayStyle,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onVerticalDragUpdate: (d) =>
                                _handleDragUpdate(d, dragSpan),
                            onVerticalDragEnd: _handleDragEnd,
                            child: Material(
                              color: palette.surface,
                              clipBehavior: Clip.hardEdge,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // Blurred album cover backdrop fading in 0 -> 1
                                  // across 100% Edge-to-Edge screen bounds.
                                  if (t > 0.0)
                                    Opacity(
                                      opacity: backdropOpacity,
                                      child: AuraBlurredCoverBackdrop(
                                        artworkPath: currentTrack.artworkPath,
                                        bgColor: palette.bg,
                                      ),
                                    ),

                                  // Full-Screen Player foreground controls (SafeArea)
                                  if (t > 0.01)
                                    IgnorePointer(
                                      ignoring: t < 0.85,
                                      child: Opacity(
                                        opacity: fullContentOpacity,
                                        child: FullScreenPlayerSheet(
                                          onDismiss: _collapse,
                                          hideBackground: true,
                                          hideCoverArtwork:
                                              _isCoverTransitionInFlight,
                                        ),
                                      ),
                                    ),

                                  // Collapsed MiniPlayer foreground controls
                                  if (t < 0.65)
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      right: 0,
                                      height: kMobileMiniPlayerHeight,
                                      child: IgnorePointer(
                                        ignoring:
                                            t > 0.05 || widget.isMultiSelect,
                                        child: Opacity(
                                          opacity: (widget.isMultiSelect
                                                  ? 0.45
                                                  : 1.0) *
                                              miniContentOpacity,
                                          child: MobileMiniPlayerBar(
                                            onExpand: _expand,
                                            hideCoverArtwork:
                                                _isCoverTransitionInFlight,
                                          ),
                                        ),
                                      ),
                                    ),

                                  // Interpolated flying cover artwork between
                                  // MiniPlayer thumbnail and Full Player cover.
                                  if (showFlyingOverlay)
                                    Positioned(
                                      key: const Key(
                                        'mobile_morph_flying_cover',
                                      ),
                                      left: flyLeft,
                                      top: flyTop,
                                      width: flySize,
                                      height: flySize,
                                      child: IgnorePointer(
                                        child: ArtworkWidget(
                                          track: currentTrack,
                                          size: flySize,
                                          borderRadius: flyRadius,
                                          cacheWidthOverride: targetCachePx,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
