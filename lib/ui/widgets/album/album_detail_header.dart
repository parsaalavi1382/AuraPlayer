import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/metadata/metadata_scanner.dart';
import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';
import '../detail/detail_action_pills.dart';

/// Shared pill-shaped `Play Album` primary accent button used in both
/// [AlbumDetailHeader] and the Desktop sticky top bar when scrolled.
class AlbumPlayPillButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool compact;
  final bool isMobile;

  const AlbumPlayPillButton({
    super.key,
    required this.onPressed,
    this.compact = false,
    this.isMobile = false,
  });

  @override
  Widget build(BuildContext context) {
    return DetailPrimaryPillButton(
      icon: Icons.play_arrow_rounded,
      label: 'Play Album',
      onPressed: onPressed,
      isMobile: isMobile,
    );
  }
}

/// Shared pill-shaped `Shuffle` secondary button used in both
/// [AlbumDetailHeader] and the Desktop sticky top bar when scrolled.
class AlbumShufflePillButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool compact;
  final bool isMobile;

  const AlbumShufflePillButton({
    super.key,
    required this.onPressed,
    this.compact = false,
    this.isMobile = false,
  });

  @override
  Widget build(BuildContext context) {
    return DetailSecondaryPillButton(
      icon: Icons.shuffle_rounded,
      label: 'Shuffle',
      onPressed: onPressed,
      isMobile: isMobile,
    );
  }
}

/// Shared `Hero` tag for flying album cover artwork between `AlbumsView`
/// (Grid cards / List rows) and `AlbumDetailHeader`.
String albumCoverHeroTag(String albumKey) => 'album_cover_$albumKey';

/// Hero header for `AlbumDetailView` featuring:
/// - Ambient vertical gradient tinted by the dominant color of the album art
/// - Optional inline navigation bar with Back button + `Albums / <Album Title>`
///   breadcrumb (shown on Mobile; on Desktop rendered inline on the top bar row)
/// - Responsive Desktop (artwork left, metadata + pill buttons right) and
///   Mobile (centered artwork, metadata, full-width pill buttons) layouts
class AlbumDetailHeader extends ConsumerStatefulWidget {
  final AlbumGroup album;
  final bool isDesktop;
  final double topInset;
  final bool showInlineBreadcrumb;
  final bool enableHeroTransition;
  final VoidCallback onBack;
  final VoidCallback onBreadcrumbAlbumsTap;
  final VoidCallback onPlayAlbum;
  final VoidCallback onShuffleAlbum;
  final VoidCallback onEditAlbum;
  final ValueChanged<String>? onArtistTap;
  final ValueChanged<Color>? onDominantColorResolved;

  const AlbumDetailHeader({
    super.key,
    required this.album,
    required this.isDesktop,
    this.topInset = 0.0,
    this.showInlineBreadcrumb = true,
    this.enableHeroTransition = false,
    required this.onBack,
    required this.onBreadcrumbAlbumsTap,
    required this.onPlayAlbum,
    required this.onShuffleAlbum,
    required this.onEditAlbum,
    this.onArtistTap,
    this.onDominantColorResolved,
  });

  @override
  ConsumerState<AlbumDetailHeader> createState() => _AlbumDetailHeaderState();
}

class _AlbumDetailHeaderState extends ConsumerState<AlbumDetailHeader> {
  static final Map<String, Color> _dominantColorCache = <String, Color>{};

  Color? _dominantColor;

  @override
  void initState() {
    super.initState();
    _loadDominantColor();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album.albumKey != widget.album.albumKey) {
      _loadDominantColor();
    }
  }

  Future<void> _loadDominantColor() async {
    final key = widget.album.albumKey;
    final cached = _dominantColorCache[key];
    if (cached != null) {
      if (_dominantColor != cached && mounted) {
        setState(() => _dominantColor = cached);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onDominantColorResolved?.call(cached);
      });
      return;
    }

    final artTrack = widget.album.representativeArtworkTrack;
    if (artTrack == null) return;

    Uint8List? bytes;
    try {
      final path = artTrack.artworkPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          bytes = await file.readAsBytes();
        }
      }
      if ((bytes == null || bytes.isEmpty) && artTrack.hasEmbeddedArt) {
        final allTracks = ref.read(libraryProvider).tracks;
        bytes = await MetadataScanner.loadTrackArtworkBytes(
          artTrack,
          libraryTracks: allTracks,
        );
      }
    } catch (_) {
      return;
    }

    if (bytes == null || bytes.isEmpty || !mounted) return;

    final extracted = await _extractDominantColor(bytes);
    if (extracted == null || !mounted) return;

    _dominantColorCache[key] = extracted;
    if (widget.album.albumKey == key) {
      setState(() => _dominantColor = extracted);
      widget.onDominantColorResolved?.call(extracted);
    }
  }

  static Future<Color?> _extractDominantColor(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return null;

      final data = byteData.buffer.asUint8List();
      double sumR = 0;
      double sumG = 0;
      double sumB = 0;
      double totalWeight = 0;

      for (var i = 0; i + 3 < data.length; i += 4) {
        final a = data[i + 3];
        if (a < 128) continue;
        final r = data[i];
        final g = data[i + 1];
        final b = data[i + 2];

        final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
        final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
        final luma = 0.299 * r + 0.587 * g + 0.114 * b;
        // Favor saturated, mid-tone pixels for a richer ambient tint.
        if (luma < 18 || luma > 240) continue;
        final saturation = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
        final weight = 0.35 + saturation * 2.0;

        sumR += r * weight;
        sumG += g * weight;
        sumB += b * weight;
        totalWeight += weight;
      }

      if (totalWeight <= 0) return null;
      return Color.fromARGB(
        255,
        (sumR / totalWeight).round().clamp(0, 255),
        (sumG / totalWeight).round().clamp(0, 255),
        (sumB / totalWeight).round().clamp(0, 255),
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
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

  String _metadataSubtitle(AlbumGroup album) {
    final parts = <String>[];
    if (album.year.trim().isNotEmpty) {
      parts.add(album.year.trim());
    }
    final count = album.tracks.length;
    parts.add('$count ${count == 1 ? 'Track' : 'Tracks'}');
    parts.add('Total: ${_formatTotalDuration(album.totalDuration)}');
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final album = widget.album;
    final tint = _dominantColor ?? palette.accent;
    final artistLabel = album.albumArtists.isNotEmpty
        ? album.albumArtists.join(', ')
        : 'Unknown Artist';
    final artTrack = album.representativeArtworkTrack;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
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
          widget.topInset + (widget.isDesktop ? 16 : 10),
          widget.isDesktop ? 24 : 16,
          widget.isDesktop ? 22 : 18,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Inline Back Button + Breadcrumb Row (Mobile; on Desktop this
            // lives inline on the same top row as the Search bar).
            if (widget.showInlineBreadcrumb) ...[
              Row(
                children: [
                  IconButton(
                    key: const Key('album_detail_back_button'),
                    tooltip: 'Back',
                    visualDensity: VisualDensity.compact,
                    style: IconButton.styleFrom(
                      backgroundColor: palette.surface.withValues(alpha: 0.65),
                      foregroundColor: palette.textPrimary,
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 19),
                    onPressed: widget.onBack,
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: widget.onBreadcrumbAlbumsTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        'Albums',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '/',
                      style: TextStyle(
                        color: palette.textSecondary.withValues(alpha: 0.7),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      album.albumName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: widget.isDesktop ? 18 : 16),
            ],
            if (widget.isDesktop)
              _buildDesktopHero(palette, album, artTrack, artistLabel)
            else
              _buildMobileHero(palette, album, artTrack, artistLabel),
          ],
        ),
      ),
    );
  }

  Widget _buildArtworkWithShadow(Track? artTrack, double size) {
    final card = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ArtworkWidget(
        track: artTrack,
        size: size,
        borderRadius: 12,
      ),
    );
    if (!widget.enableHeroTransition) return card;
    return Hero(
      tag: albumCoverHeroTag(widget.album.albumKey),
      child: Material(
        type: MaterialType.transparency,
        child: card,
      ),
    );
  }

  Widget _buildDesktopHero(
    AuraPalette palette,
    AlbumGroup album,
    Track? artTrack,
    String artistLabel,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildArtworkWithShadow(artTrack, 192),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                album.albumName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              _ClickableArtistLink(
                label: artistLabel,
                onTap: () => widget.onArtistTap?.call(
                  album.albumArtists.isNotEmpty
                      ? album.albumArtists.first
                      : artistLabel,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _metadataSubtitle(album),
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
                runSpacing: 8,
                children: [
                  AlbumPlayPillButton(
                    key: const Key('album_detail_play_button'),
                    onPressed: album.tracks.isEmpty ? null : widget.onPlayAlbum,
                  ),
                  AlbumShufflePillButton(
                    key: const Key('album_detail_shuffle_button'),
                    onPressed:
                        album.tracks.isEmpty ? null : widget.onShuffleAlbum,
                  ),
                  DetailSecondaryPillButton(
                    key: const Key('album_detail_edit_button'),
                    icon: Icons.edit_outlined,
                    label: 'Edit Album',
                    onPressed: widget.onEditAlbum,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileHero(
    AuraPalette palette,
    AlbumGroup album,
    Track? artTrack,
    String artistLabel,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildArtworkWithShadow(artTrack, 196),
        const SizedBox(height: 16),
        Text(
          album.albumName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            height: 1.18,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 4),
        _ClickableArtistLink(
          label: artistLabel,
          textAlign: TextAlign.center,
          onTap: () => widget.onArtistTap?.call(
            album.albumArtists.isNotEmpty
                ? album.albumArtists.first
                : artistLabel,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _metadataSubtitle(album),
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
              child: AlbumPlayPillButton(
                key: const Key('album_detail_play_button'),
                isMobile: true,
                onPressed: album.tracks.isEmpty ? null : widget.onPlayAlbum,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AlbumShufflePillButton(
                key: const Key('album_detail_shuffle_button'),
                isMobile: true,
                onPressed: album.tracks.isEmpty ? null : widget.onShuffleAlbum,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              key: const Key('album_detail_edit_button'),
              tooltip: 'Edit Album',
              style: IconButton.styleFrom(
                foregroundColor: palette.textPrimary,
                backgroundColor: palette.surface.withValues(alpha: 0.55),
                side: BorderSide(color: palette.border),
                shape: const StadiumBorder(),
                minimumSize: const Size(38, 38),
                fixedSize: const Size(38, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: widget.onEditAlbum,
              icon: const Icon(Icons.edit_outlined, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}

class _ClickableArtistLink extends StatefulWidget {
  final String label;
  final VoidCallback onTap;
  final TextAlign textAlign;

  const _ClickableArtistLink({
    required this.label,
    required this.onTap,
    this.textAlign = TextAlign.start,
  });

  @override
  State<_ClickableArtistLink> createState() => _ClickableArtistLinkState();
}

class _ClickableArtistLinkState extends State<_ClickableArtistLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: widget.textAlign,
          style: TextStyle(
            color: _hovered ? palette.accent : palette.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            decoration:
                _hovered ? TextDecoration.underline : TextDecoration.none,
            decorationColor: palette.accent,
          ),
        ),
      ),
    );
  }
}
