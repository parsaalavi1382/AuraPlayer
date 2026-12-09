import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../../views/genres_view.dart';
import '../detail/ambient_color_extractor.dart';
import '../detail/detail_action_pills.dart';
import '../detail/entity_hero_artwork.dart';

/// Hero header for `GenreDetailView` featuring:
/// - Circular genre collage/generated artwork via [EntityHeroArtwork]
/// - Conditional ambient gradient from the first track with cover artwork
///   (plain neutral theme background when none have artwork)
/// - Track-only summary metadata (`<N> Tracks • Total: <MM:SS>`, no album count)
/// - Compact `Play Genre` & `Shuffle` pills matching `ArtistDetailHeader`.
class GenreDetailHeader extends ConsumerStatefulWidget {
  final GenreGroup genre;
  final Track? firstArtworkTrack;
  final bool isDesktop;
  final bool enableHeroTransition;
  final VoidCallback onPlayGenre;
  final VoidCallback onShuffleGenre;
  final ValueChanged<Color>? onAmbientColorResolved;

  const GenreDetailHeader({
    super.key,
    required this.genre,
    required this.firstArtworkTrack,
    required this.isDesktop,
    this.enableHeroTransition = false,
    required this.onPlayGenre,
    required this.onShuffleGenre,
    this.onAmbientColorResolved,
  });

  @override
  ConsumerState<GenreDetailHeader> createState() => _GenreDetailHeaderState();
}

class _GenreDetailHeaderState extends ConsumerState<GenreDetailHeader> {
  Color? _dominantColor;

  @override
  void initState() {
    super.initState();
    _resolveAmbientColor();
  }

  @override
  void didUpdateWidget(covariant GenreDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.genre.name != widget.genre.name ||
        oldWidget.firstArtworkTrack?.path != widget.firstArtworkTrack?.path) {
      _dominantColor = null;
      _resolveAmbientColor();
    }
  }

  Future<void> _resolveAmbientColor() async {
    final artTrack = widget.firstArtworkTrack;
    if (artTrack == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAmbientColorResolved?.call(Colors.transparent);
      });
      return;
    }

    final key = 'genre:${widget.genre.name.trim().toLowerCase()}:${artTrack.path}';
    final cached = getCachedAmbientColor(key);
    if (cached != null) {
      if (mounted) {
        setState(() => _dominantColor = cached);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onAmbientColorResolved?.call(cached);
        });
      }
      return;
    }

    final allTracks = ref.read(libraryProvider).tracks;
    final extracted = await extractDominantColorFromTrack(
      cacheKey: key,
      artTrack: artTrack,
      libraryTracks: allTracks,
    );
    if (!mounted) return;
    if (extracted != null && widget.firstArtworkTrack?.path == artTrack.path) {
      setState(() => _dominantColor = extracted);
      widget.onAmbientColorResolved?.call(extracted);
    }
  }

  static String _formatTotalDuration(double totalSeconds) {
    final secs = totalSeconds.round().clamp(0, 86400 * 10);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _metadataSubtitle() {
    final count = widget.genre.trackCount;
    return '$count ${count == 1 ? 'Track' : 'Tracks'} • Total: ${_formatTotalDuration(widget.genre.totalDuration)}';
  }

  Widget _buildArtworkWithShadow(double size) {
    return EntityHeroArtwork(
      entityType: EntityHeroType.genre,
      entityId: widget.genre.name,
      size: size,
      shape: BoxShape.circle,
      enableHero: widget.enableHeroTransition,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.36),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
      child: GenreAvatarCollage(genre: widget.genre, size: size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasArtwork = widget.firstArtworkTrack != null;
    final tint = hasArtwork ? (_dominantColor ?? palette.accent) : null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: tint == null ? palette.bg : null,
        gradient: tint == null
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  tint.withValues(alpha: 0.24),
                  tint.withValues(alpha: 0.08),
                  palette.bg,
                ],
                stops: const [0.0, 0.58, 1.0],
              ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.isDesktop ? 24 : 16,
          widget.isDesktop ? 16 : 12,
          widget.isDesktop ? 24 : 16,
          widget.isDesktop ? 24 : 20,
        ),
        child: widget.isDesktop
            ? _buildDesktopHero(palette)
            : _buildMobileHero(palette),
      ),
    );
  }

  Widget _buildDesktopHero(AuraPalette palette) {
    final hasTracks = widget.genre.tracks.isNotEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildArtworkWithShadow(176),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.genre.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _metadataSubtitle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  DetailPrimaryPillButton(
                    key: const Key('genre_detail_play_button'),
                    icon: Icons.play_arrow_rounded,
                    label: 'Play Genre',
                    onPressed: hasTracks ? widget.onPlayGenre : null,
                  ),
                  DetailSecondaryPillButton(
                    key: const Key('genre_detail_shuffle_button'),
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    onPressed: hasTracks ? widget.onShuffleGenre : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileHero(AuraPalette palette) {
    final hasTracks = widget.genre.tracks.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildArtworkWithShadow(168),
        const SizedBox(height: 16),
        Text(
          widget.genre.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 23,
            fontWeight: FontWeight.w800,
            height: 1.18,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _metadataSubtitle(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: DetailPrimaryPillButton(
                key: const Key('genre_detail_play_button'),
                icon: Icons.play_arrow_rounded,
                label: 'Play Genre',
                isMobile: true,
                onPressed: hasTracks ? widget.onPlayGenre : null,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DetailSecondaryPillButton(
                key: const Key('genre_detail_shuffle_button'),
                icon: Icons.shuffle_rounded,
                label: 'Shuffle',
                isMobile: true,
                onPressed: hasTracks ? widget.onShuffleGenre : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
