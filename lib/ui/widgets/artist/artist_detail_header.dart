import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../theme/aura_theme.dart';
import '../../views/artists_view.dart';
import '../detail/ambient_color_extractor.dart';
import '../detail/detail_action_pills.dart';
import '../detail/entity_hero_artwork.dart';

/// Shared `Hero` tag for flying circular artist avatars between `ArtistsView`
/// and `ArtistDetailHeader`.
String artistAvatarHeroTag(String artistName) =>
    entityHeroTag(EntityHeroType.artist, artistName);

/// Hero header for `ArtistDetailView` featuring:
/// - Circular artist avatar reusing [ArtistAvatarCollage] from `ArtistsView`
/// - Conditional ambient vertical gradient tinted from the artist's first
///   available album cover (or plain theme background when the artist has 0
///   albums)
/// - Summary stats and compact pill buttons (`Play Artist`, `Shuffle`,
///   `Edit Photo` placeholder) matching `AlbumDetailHeader` proportions.
class ArtistDetailHeader extends ConsumerStatefulWidget {
  final ArtistGroup artist;
  final AlbumGroup? firstAlbum;
  final int albumCount;
  final bool isDesktop;
  final bool enableHeroTransition;
  final VoidCallback onPlayArtist;
  final VoidCallback onShuffleArtist;
  final VoidCallback? onEditCover;
  final ValueChanged<Color>? onAmbientColorResolved;

  const ArtistDetailHeader({
    super.key,
    required this.artist,
    required this.firstAlbum,
    required this.albumCount,
    required this.isDesktop,
    this.enableHeroTransition = false,
    required this.onPlayArtist,
    required this.onShuffleArtist,
    this.onEditCover,
    this.onAmbientColorResolved,
  });

  @override
  ConsumerState<ArtistDetailHeader> createState() => _ArtistDetailHeaderState();
}

class _ArtistDetailHeaderState extends ConsumerState<ArtistDetailHeader> {
  Color? _dominantColor;

  @override
  void initState() {
    super.initState();
    _resolveAmbientColor();
  }

  bool get _hasValidCustomCover {
    final p = widget.artist.customCoverPath;
    return p != null && p.isNotEmpty && File(p).existsSync();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldArt = oldWidget.firstAlbum?.representativeArtworkTrack;
    final newArt = widget.firstAlbum?.representativeArtworkTrack;
    if (oldWidget.artist.customCoverPath != widget.artist.customCoverPath ||
        oldWidget.firstAlbum?.albumKey != widget.firstAlbum?.albumKey ||
        oldWidget.artist.name != widget.artist.name ||
        oldArt?.artworkPath != newArt?.artworkPath ||
        oldArt?.hasEmbeddedArt != newArt?.hasEmbeddedArt) {
      _dominantColor = null;
      _resolveAmbientColor();
    }
  }

  Future<void> _resolveAmbientColor() async {
    // Priority 1: Custom Artist Cover
    final customPath = widget.artist.customCoverPath;
    if (customPath != null &&
        customPath.isNotEmpty &&
        File(customPath).existsSync()) {
      final cacheKey = 'artist_cover:$customPath';
      final cached = getCachedAmbientColor(cacheKey);
      if (cached != null) {
        if (mounted) {
          setState(() => _dominantColor = cached);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onAmbientColorResolved?.call(cached);
          });
        }
        return;
      }
      final extracted = await extractDominantColorFromFile(
        cacheKey: cacheKey,
        filePath: customPath,
      );
      if (!mounted) return;
      if (extracted != null && widget.artist.customCoverPath == customPath) {
        setState(() => _dominantColor = extracted);
        widget.onAmbientColorResolved?.call(extracted);
      }
      return;
    }

    // Priority 2: First own album (albumArtists-strict) with cover artwork
    final album = widget.firstAlbum;
    if (album == null) {
      // Priority 3: No gradient
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAmbientColorResolved?.call(Colors.transparent);
      });
      return;
    }

    final key = album.albumKey;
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
      artTrack: album.representativeArtworkTrack,
      libraryTracks: allTracks,
    );
    if (!mounted) return;
    if (extracted != null &&
        widget.artist.customCoverPath == null &&
        widget.firstAlbum?.albumKey == key) {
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
    final trackCount = widget.artist.trackCount;
    final parts = <String>[
      '$trackCount ${trackCount == 1 ? 'Track' : 'Tracks'}',
    ];
    if (widget.albumCount > 0) {
      parts.add(
        '${widget.albumCount} ${widget.albumCount == 1 ? 'Album' : 'Albums'}',
      );
    }
    parts.add('Total: ${_formatTotalDuration(widget.artist.totalDuration)}');
    return parts.join(' • ');
  }

  Widget _buildAvatarWithShadow(double size) {
    return EntityHeroArtwork(
      entityType: EntityHeroType.artist,
      entityId: widget.artist.name,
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
      child: ArtistAvatarCollage(artist: widget.artist, size: size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasGradientSource = _hasValidCustomCover || widget.firstAlbum != null;
    final tint = hasGradientSource ? (_dominantColor ?? palette.accent) : null;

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
    final hasTracks = widget.artist.tracks.isNotEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildAvatarWithShadow(176),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.artist.name,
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
                    key: const Key('artist_detail_play_button'),
                    icon: Icons.play_arrow_rounded,
                    label: 'Play Artist',
                    onPressed: hasTracks ? widget.onPlayArtist : null,
                  ),
                  DetailSecondaryPillButton(
                    key: const Key('artist_detail_shuffle_button'),
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    onPressed: hasTracks ? widget.onShuffleArtist : null,
                  ),
                  DetailSecondaryPillButton(
                    key: const Key('artist_detail_edit_photo_button'),
                    icon: Icons.photo_camera_outlined,
                    label: 'Edit Cover',
                    onPressed: widget.onEditCover,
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
    final hasTracks = widget.artist.tracks.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildAvatarWithShadow(168),
        const SizedBox(height: 16),
        Text(
          widget.artist.name,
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
                key: const Key('artist_detail_play_button'),
                icon: Icons.play_arrow_rounded,
                label: 'Play Artist',
                isMobile: true,
                onPressed: hasTracks ? widget.onPlayArtist : null,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DetailSecondaryPillButton(
                key: const Key('artist_detail_shuffle_button'),
                icon: Icons.shuffle_rounded,
                label: 'Shuffle',
                isMobile: true,
                onPressed: hasTracks ? widget.onShuffleArtist : null,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              key: const Key('artist_detail_edit_photo_button'),
              tooltip: 'Edit Cover',
              style: IconButton.styleFrom(
                foregroundColor: palette.textPrimary,
                backgroundColor: palette.surface.withValues(alpha: 0.55),
                side: BorderSide(color: palette.border),
                shape: const StadiumBorder(),
                minimumSize: const Size(38, 38),
                fixedSize: const Size(38, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: widget.onEditCover,
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}
