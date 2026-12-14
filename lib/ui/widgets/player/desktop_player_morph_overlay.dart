import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../player_bars.dart';
import '../side_panel.dart';

/// Unified Desktop (`>= 700px`) morphing shell overlay expanding directly from
/// `DesktopBottomTransportBar`'s docked bottom bounds (`height: 94px`) into
/// `FullScreenPlayerSheet` via a single synchronized progress (`0.0 -> 1.0`):
/// - Keeps all inner `DesktopBottomTransportBar` controls (title, artist,
///   transport buttons, seek bar, volume, side panel buttons) **completely
///   stationary** at the bottom while fading them out (`1.0 -> 0.0`) and back
///   in (`0.0 -> 1.0`) on collapse.
/// - Smoothly interpolates the album cover rect, size (`60 -> targetSize`),
///   and border-radius (`8 -> 16`) from the bottom bar thumbnail to the
///   centered Desktop Full Player cover artwork.
/// - Fades in the blurred album backdrop and Full Player foreground in sync,
///   leaving all internal Full Player animations completely untouched.
class DesktopPlayerMorphOverlay extends ConsumerStatefulWidget {
  final Widget workspace;
  final bool isSidePanelOpen;
  final SidePanelTab activeSideTab;
  final ValueChanged<SidePanelTab> onToggleSideTab;
  final bool isMultiSelect;

  const DesktopPlayerMorphOverlay({
    super.key,
    required this.workspace,
    required this.isSidePanelOpen,
    required this.activeSideTab,
    required this.onToggleSideTab,
    required this.isMultiSelect,
  });

  @override
  ConsumerState<DesktopPlayerMorphOverlay> createState() =>
      _DesktopPlayerMorphOverlayState();
}

class _DesktopPlayerMorphOverlayState
    extends ConsumerState<DesktopPlayerMorphOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandCtrl;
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
  }

  void _beginCoverTransition() {
    if (!_isCoverTransitionInFlight || !_showFlyingCoverOverlay) {
      setState(() {
        _isCoverTransitionInFlight = true;
        _showFlyingCoverOverlay = true;
      });
    }
  }

  void _onExpandStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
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
  }

  @override
  void dispose() {
    _expandCtrl.removeStatusListener(_onExpandStatusChanged);
    _expandCtrl.dispose();
    super.dispose();
  }

  void _expand() {
    if (widget.isMultiSelect) return;
    if (ref.read(currentTrackProvider) == null) return;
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

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final currentTrack = ref.watch(currentTrackProvider);

    if (currentTrack == null && _expandCtrl.value > 0.0) {
      _expandCtrl.value = 0.0;
    }

    return AnimatedBuilder(
      animation: _expandCtrl,
      builder: (context, _) {
        final t = currentTrack != null ? _expandCtrl.value : 0.0;
        final showFlyingOverlay =
            currentTrack != null && (_showFlyingCoverOverlay || (t > 0.0 && t < 1.0));

        return Scaffold(
          backgroundColor: palette.bg,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final screenW = constraints.maxWidth;
              final screenH = constraints.maxHeight;
              final collapsedTop =
                  (screenH - kDesktopMiniPlayerHeight).clamp(0.0, screenH);
              final currentTop = lerpDouble(collapsedTop, 0.0, t)!;

              // Target cover rect matching `_DesktopFullPlayerLayout` centered state.
              final contentH = (screenH - 56.0).clamp(200.0, screenH);
              final maxContentW = math.min(screenW - 48.0, 1120.0);
              final gap = (maxContentW * 0.045).clamp(24.0, 56.0);
              final playerColW =
                  ((maxContentW - gap) * 0.44).clamp(280.0, 380.0);
              final targetArtSize = math
                  .min(playerColW, contentH - 270.0)
                  .clamp(150.0, 340.0);
              final targetArtLeft = (screenW - targetArtSize) / 2.0;
              final estColH = targetArtSize + 216.0;
              final targetArtTop = 56.0 +
                  ((contentH - 16.0 - estColH) / 2.0).clamp(0.0, contentH);
              final targetCachePx =
                  (targetArtSize * MediaQuery.devicePixelRatioOf(context))
                      .round()
                      .clamp(128, 1024);

              final flyLeft = lerpDouble(16.0, targetArtLeft, t)!;
              final flyTop = lerpDouble(collapsedTop + 17.0, targetArtTop, t)!;
              final flySize = lerpDouble(60.0, targetArtSize, t)!;
              final flyRadius = lerpDouble(8.0, 16.0, t)!;

              final backdropOpacity = Curves.easeOut.transform(t);
              final fullContentOpacity = ((t - 0.25) / 0.75).clamp(0.0, 1.0);
              final miniContentOpacity = (1.0 - t * 2.5).clamp(0.0, 1.0);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Desktop workspace (sidebar + content + side panel) above
                  //    the reserved 94px bottom bar slot.
                  Column(
                    children: [
                      Expanded(child: widget.workspace),
                      const SizedBox(height: kDesktopMiniPlayerHeight),
                    ],
                  ),

                  // 2. Unified Morphing Container expanding from bottom bar bounds.
                  Positioned(
                    key: const Key('desktop_morph_player_container'),
                    left: 0,
                    right: 0,
                    top: currentTop,
                    bottom: 0,
                    child: Material(
                      color: palette.surface,
                      clipBehavior: Clip.hardEdge,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (t > 0.0 && currentTrack != null)
                            Opacity(
                              opacity: backdropOpacity,
                              child: AuraBlurredCoverBackdrop(
                                artworkPath: currentTrack.artworkPath,
                                bgColor: palette.bg,
                              ),
                            ),
                          if (t > 0.01 && currentTrack != null)
                            OverflowBox(
                              minWidth: screenW,
                              maxWidth: screenW,
                              minHeight: screenH,
                              maxHeight: screenH,
                              alignment: Alignment.topCenter,
                              child: IgnorePointer(
                                ignoring: t < 0.85,
                                child: Opacity(
                                  opacity: fullContentOpacity,
                                  child: FullScreenPlayerSheet(
                                    onDismiss: _collapse,
                                    hideBackground: true,
                                    hideCoverArtwork: _isCoverTransitionInFlight,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // 3. Stationary Desktop MiniPlayer controls anchored at bottom
                  //    (fades out/in without moving or scaling).
                  if (t < 0.65)
                    Positioned(
                      key: const Key('desktop_stationary_mini_player'),
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: kDesktopMiniPlayerHeight,
                      child: IgnorePointer(
                        ignoring: t > 0.05 || widget.isMultiSelect,
                        child: Opacity(
                          opacity: (widget.isMultiSelect ? 0.45 : 1.0) *
                              miniContentOpacity,
                          child: DesktopBottomTransportBar(
                            isSidePanelOpen: widget.isSidePanelOpen,
                            activeSideTab: widget.activeSideTab,
                            onToggleSideTab: widget.onToggleSideTab,
                            onExpand: _expand,
                            hideCoverArtwork: _isCoverTransitionInFlight,
                            transparentBackground: t > 0.0,
                          ),
                        ),
                      ),
                    ),

                  // 4. Screen-space interpolated flying cover artwork.
                  if (showFlyingOverlay)
                    Positioned(
                      key: const Key('desktop_morph_flying_cover'),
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
              );
            },
          ),
        );
      },
    );
  }
}
