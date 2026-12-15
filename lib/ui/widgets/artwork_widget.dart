import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/metadata/metadata_scanner.dart';
import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';

/// Memoizes on-demand artwork byte lookups for coverless tracks so `build()`
/// never spawns duplicate futures or watches the entire library tracks list.
class _CoverlessArtworkView extends ConsumerStatefulWidget {
  final Track track;
  final double size;
  final int cacheWidth;

  const _CoverlessArtworkView({
    super.key,
    required this.track,
    required this.size,
    required this.cacheWidth,
  });

  @override
  ConsumerState<_CoverlessArtworkView> createState() =>
      _CoverlessArtworkViewState();
}

class _CoverlessArtworkViewState extends ConsumerState<_CoverlessArtworkView> {
  late Future<Uint8List?> _artFuture;

  Future<Uint8List?> _createFuture() {
    final allTracks = ref.read(libraryProvider).tracks;
    return MetadataScanner.loadTrackArtworkBytes(
      widget.track,
      libraryTracks: allTracks,
    );
  }

  @override
  void initState() {
    super.initState();
    _artFuture = _createFuture();
  }

  @override
  void didUpdateWidget(covariant _CoverlessArtworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path ||
        oldWidget.track.albumKey != widget.track.albumKey) {
      _artFuture = _createFuture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return FutureBuilder<Uint8List?>(
      future: _artFuture,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            width: widget.size,
            height: widget.size,
            cacheWidth: widget.cacheWidth,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                DefaultDiscPlaceholder(size: widget.size, palette: palette),
          );
        }
        return DefaultDiscPlaceholder(size: widget.size, palette: palette);
      },
    );
  }
}

/// Shared Desktop track-row thumbnail dimensions used identically across
/// `TracksView`, `ArtistDetailView` Tracks, and list views.
const double kDesktopTrackThumbnailSize = 44.0;
const double kDesktopTrackThumbnailRadius = 6.0;

/// Displays extracted album artwork for a [Track] with High-DPI scaling,
/// sibling-album fallback, vector vinyl disc placeholder (matching `disc.svg`),
/// and optional animated 3-bar equalizer overlay during active playback.
class ArtworkWidget extends ConsumerWidget {
  final Track? track;
  final double size;
  final double borderRadius;
  final bool isPlayingOverlay;
  final bool isPlaying;
  final bool isHoverPlayOverlay;
  final int? cacheWidthOverride;

  const ArtworkWidget({
    super.key,
    required this.track,
    this.size = 44,
    this.borderRadius = 8,
    this.isPlayingOverlay = false,
    this.isPlaying = true,
    this.isHoverPlayOverlay = false,
    this.cacheWidthOverride,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx =
        cacheWidthOverride ?? (size * dpr).round().clamp(32, 1024);

    Widget artChild;
    final t = track;
    if (t == null) {
      artChild = DefaultDiscPlaceholder(size: size, palette: palette);
    } else if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
      artChild = Image.file(
        File(t.artworkPath!),
        key: ValueKey('art_file_${t.path}_${t.artworkPath}'),
        width: size,
        height: size,
        cacheWidth: cachePx,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) =>
            DefaultDiscPlaceholder(size: size, palette: palette),
      );
    } else {
      artChild = _CoverlessArtworkView(
        key: ValueKey('art_${t.path}_${t.albumKey}'),
        track: t,
        size: size,
        cacheWidth: cachePx,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            artChild,
            if (isPlayingOverlay)
              BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.48),
                  child: Center(
                    child: PlayingEqualizerBars(
                      color: palette.accent,
                      size: (size * 0.42).clamp(14.0, 26.0),
                      isPlaying: isPlaying,
                    ),
                  ),
                ),
              )
            else if (isHoverPlayOverlay)
              BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.48),
                  child: Center(
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: (size * 0.50).clamp(18.0, 26.0),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Standard vinyl disc placeholder used across track rows, MiniPlayer,
/// library cards, and the Metadata Editor when no artwork is present.
class DefaultDiscPlaceholder extends StatelessWidget {
  final double size;
  final AuraPalette? palette;
  final double borderRadius;

  const DefaultDiscPlaceholder({
    super.key,
    required this.size,
    this.palette,
    this.borderRadius = 0,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedPalette = palette ?? context.auraColors;
    final disc = SizedBox(
      width: size,
      height: size,
      child: ColoredBox(
        color: resolvedPalette.surfaceHover,
        child: CustomPaint(
          size: Size.square(size),
          painter: _VinylDiscPainter(
            discColor: resolvedPalette.textSecondary.withValues(alpha: 0.35),
            accentColor: resolvedPalette.accent.withValues(alpha: 0.65),
            bgColor: resolvedPalette.surfaceHover,
          ),
        ),
      ),
    );
    if (borderRadius <= 0) return disc;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: disc,
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  final Color discColor;
  final Color accentColor;
  final Color bgColor;

  const _VinylDiscPainter({
    required this.discColor,
    required this.accentColor,
    required this.bgColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outerRadius = size.shortestSide * 0.34;

    final discFill = Paint()
      ..color = discColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, outerRadius, discFill);

    final ringPaint = Paint()
      ..color = discColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.shortestSide * 0.035).clamp(1.0, 2.5);
    canvas.drawCircle(center, outerRadius, ringPaint);
    canvas.drawCircle(center, outerRadius * 0.68, ringPaint..strokeWidth = 1.0);

    final labelFill = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, outerRadius * 0.36, labelFill);

    final spindleFill = Paint()
      ..color = bgColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, outerRadius * 0.13, spindleFill);
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) {
    return oldDelegate.discColor != discColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.bgColor != bgColor;
  }
}

class PlayingEqualizerBars extends StatefulWidget {
  final Color color;
  final double size;
  final bool isPlaying;

  const PlayingEqualizerBars({
    super.key,
    required this.color,
    required this.size,
    this.isPlaying = true,
  });

  @override
  State<PlayingEqualizerBars> createState() => _PlayingEqualizerBarsState();
}

class _PlayingEqualizerBarsState extends State<PlayingEqualizerBars>
    with TickerProviderStateMixin {
  late final AnimationController _waveController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  late final AnimationController _amplitudeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: widget.isPlaying ? 1.0 : 0.0,
  );

  @override
  void initState() {
    super.initState();
    _amplitudeController.addStatusListener(_onAmplitudeStatus);
    if (widget.isPlaying) {
      _waveController.repeat();
    }
  }

  void _onAmplitudeStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.isPlaying) {
      _waveController.stop();
    }
  }

  @override
  void didUpdateWidget(covariant PlayingEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      if (widget.isPlaying) {
        if (!_waveController.isAnimating) {
          _waveController.repeat();
        }
        _amplitudeController.forward();
      } else {
        _amplitudeController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _amplitudeController.removeStatusListener(_onAmplitudeStatus);
    _waveController.dispose();
    _amplitudeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_waveController, _amplitudeController]),
      builder: (context, _) {
        final phase = _waveController.value * 2 * math.pi;
        final amplitude =
            Curves.easeOutCubic.transform(_amplitudeController.value);
        final barWidth = (widget.size / 5).clamp(2.5, 5.0);
        const restingFactor = 0.20;
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (index) {
              final waveFactor =
                  0.32 + 0.68 * (0.5 + 0.5 * math.sin(phase + index * 1.35));
              final factor =
                  ui.lerpDouble(restingFactor, waveFactor, amplitude)!;
              return Container(
                width: barWidth,
                height: widget.size * factor,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}
