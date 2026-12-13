import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';

/// Animated Lottie icon button mirroring `python/ui/widgets/lottie_icon_button.py`.
///
/// Supports arbitrary normalized [targetFraction] (e.g., 3-state Repeat frames
/// `29/30`, `10/30`, `20/30` and Mute frames `10/67` <-> `23/67`), optional
/// [forwardOnly] wrap-around playback, theme tinting, and icon fallback.
class AuraLottieIconButton extends StatefulWidget {
  final String assetPath;
  final double size;
  final bool isActive;
  final double? targetFraction;
  final bool forwardOnly;
  final Color? color;
  final IconData fallbackIcon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double speed;
  final double startFraction;
  final double endFraction;
  final double? buttonSize;

  /// Optional identity for recycled list items or changing active tracks.
  /// When [identityKey] changes, the controller snaps immediately to
  /// [resolvedTarget] instead of playing an animation.
  final Object? identityKey;

  const AuraLottieIconButton({
    super.key,
    required this.assetPath,
    required this.fallbackIcon,
    required this.tooltip,
    this.size = 20,
    this.isActive = false,
    this.targetFraction,
    this.forwardOnly = false,
    this.color,
    this.onPressed,
    this.speed = 2.0,
    this.startFraction = 0.0,
    this.endFraction = 1.0,
    this.buttonSize,
    this.identityKey,
  });

  double get resolvedTarget =>
      targetFraction ?? (isActive ? endFraction : startFraction);

  @override
  State<AuraLottieIconButton> createState() => _AuraLottieIconButtonState();
}

class _AuraLottieIconButtonState extends State<AuraLottieIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.resolvedTarget.clamp(0.0, 1.0),
    );
  }

  Future<void> _animateToTarget(double target) async {
    final clamped = target.clamp(0.0, 1.0);
    if (!widget.forwardOnly) {
      await _controller.animateTo(clamped);
      return;
    }

    // Exact port of `python/ui/widgets/lottie_icon_button.py` `forward_only=True`:
    // if target is behind current progress, play forward to 1.0, wrap to 0.0,
    // and continue forward to target.
    if (clamped >= _controller.value - 0.001) {
      await _controller.animateTo(clamped);
    } else {
      await _controller.animateTo(1.0);
      if (!mounted) return;
      _controller.value = 0.0;
      await _controller.animateTo(clamped);
    }
  }

  @override
  void didUpdateWidget(covariant AuraLottieIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identityKey != widget.identityKey) {
      // Recycled row or switched active track: snap immediately without ticker.
      _controller.stop();
      _controller.value = widget.resolvedTarget.clamp(0.0, 1.0);
      return;
    }
    if ((oldWidget.resolvedTarget - widget.resolvedTarget).abs() > 0.001 &&
        _loaded) {
      _animateToTarget(widget.resolvedTarget);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Lottie.asset(
        widget.assetPath,
        controller: _controller,
        animate: false,
        repeat: false,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        onLoaded: (composition) {
          _loaded = true;
          final baseMs = composition.duration.inMilliseconds;
          final scaledMs = (baseMs / widget.speed).round().clamp(120, 2000);
          _controller.duration = Duration(milliseconds: scaledMs);
          _controller.value = widget.resolvedTarget.clamp(0.0, 1.0);
        },
        errorBuilder: (_, _, _) =>
            Icon(widget.fallbackIcon, size: widget.size, color: widget.color),
      ),
    );

    if (widget.color != null) {
      child = ColorFiltered(
        colorFilter: ColorFilter.mode(widget.color!, BlendMode.srcIn),
        child: child,
      );
    }

    final minDim = widget.buttonSize ?? (widget.size + 14);
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(
        minWidth: minDim,
        minHeight: minDim,
        maxWidth: minDim,
        maxHeight: minDim,
      ),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        enabledMouseCursor: SystemMouseCursors.click,
      ),
      tooltip: widget.tooltip,
      onPressed: widget.onPressed,
      icon: child,
    );
  }
}

/// Exact 3-state Repeat Lottie button ported from `python/ui/widgets/bottom_bar.py`:
/// - `off` -> frame `29 / 30` (secondary color)
/// - `all` -> frame `10 / 30` (accent color)
/// - `one` -> frame `20 / 30` (accent color)
/// Always animates forward (`forwardOnly: true`) through the 3 states.
class AuraRepeatLottieButton extends StatelessWidget {
  final AuraRepeatMode mode;
  final Color activeColor;
  final Color inactiveColor;
  final double size;
  final double? buttonSize;
  final VoidCallback onPressed;

  const AuraRepeatLottieButton({
    super.key,
    required this.mode,
    required this.activeColor,
    required this.inactiveColor,
    required this.onPressed,
    this.size = 20,
    this.buttonSize,
  });

  double get _targetFraction => switch (mode) {
    AuraRepeatMode.off => 29.0 / 30.0,
    AuraRepeatMode.all => 10.0 / 30.0,
    AuraRepeatMode.one => 20.0 / 30.0,
  };

  @override
  Widget build(BuildContext context) {
    final isOn = mode != AuraRepeatMode.off;
    return AuraLottieIconButton(
      assetPath: 'assets/lottie/repeat.json',
      fallbackIcon: mode == AuraRepeatMode.one
          ? Icons.repeat_one_rounded
          : Icons.repeat_rounded,
      tooltip: 'Repeat: ${mode.storageKey}',
      size: size,
      speed: 2.5,
      targetFraction: _targetFraction,
      forwardOnly: true,
      color: isOn ? activeColor : inactiveColor,
      buttonSize: buttonSize,
      onPressed: onPressed,
    );
  }
}

/// Exact Mute/Speaker Lottie button ported from `python/ui/widgets/bottom_bar.py`:
/// - Unmuted (state 0) -> frame `10 / 67`
/// - Muted (state 1) -> frame `23 / 67`
class AuraMuteLottieButton extends StatelessWidget {
  final bool isMuted;
  final Color color;
  final double size;
  final double? buttonSize;
  final VoidCallback onPressed;

  const AuraMuteLottieButton({
    super.key,
    required this.isMuted,
    required this.color,
    required this.onPressed,
    this.size = 20,
    this.buttonSize,
  });

  @override
  Widget build(BuildContext context) {
    return AuraLottieIconButton(
      assetPath: 'assets/lottie/sound_mute.json',
      fallbackIcon: isMuted
          ? Icons.volume_off_rounded
          : Icons.volume_up_rounded,
      tooltip: isMuted ? 'Unmute' : 'Mute',
      size: size,
      buttonSize: buttonSize,
      speed: 1.5,
      startFraction: 10.0 / 67.0,
      endFraction: 23.0 / 67.0,
      isActive: isMuted,
      color: color,
      onPressed: onPressed,
    );
  }
}

/// Shared animated Lottie favorite heart button (`assets/lottie/heart.json`)
/// used across the Player Screen, MiniPlayer, and all track lists.
///
/// Snaps immediately to its resting frame (`1.0` favorited, `0.0` unfavorited)
/// on initial mount and whenever [identityKey] changes (scroll recycling or
/// track switch), keeping zero active animation tickers on idle rows and
/// playing forward/reverse only when the same track's favorite state toggles.
class AuraFavoriteHeartButton extends StatelessWidget {
  final bool isFavorited;
  final Object? identityKey;
  final VoidCallback? onPressed;
  final double size;
  final double buttonSize;
  final Color? inactiveColor;
  final String? tooltip;

  const AuraFavoriteHeartButton({
    super.key,
    required this.isFavorited,
    this.identityKey,
    required this.onPressed,
    this.size = 26,
    this.buttonSize = 34,
    this.inactiveColor,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return AuraLottieIconButton(
      assetPath: 'assets/lottie/heart.json',
      fallbackIcon: isFavorited
          ? Icons.favorite_rounded
          : Icons.favorite_border_rounded,
      tooltip: tooltip ??
          (isFavorited ? 'Remove from Favorites' : 'Add to Favorites'),
      size: size,
      buttonSize: buttonSize,
      speed: 1.5,
      isActive: isFavorited,
      identityKey: identityKey,
      color: isFavorited
          ? palette.danger
          : (inactiveColor ?? palette.textSecondary),
      onPressed: onPressed,
    );
  }
}
