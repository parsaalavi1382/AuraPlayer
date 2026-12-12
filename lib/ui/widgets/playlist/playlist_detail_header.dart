import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../detail/ambient_color_extractor.dart';
import '../detail/detail_action_pills.dart';
import '../detail/entity_hero_artwork.dart';
import 'playlist_cover_artwork.dart';

/// Three distinct playlist categories for `PlaylistDetailView`:
/// 1. [smart]: Built-in smart playlists excluding Favorites (`Recently Added`,
///    `Recently Played`, `Most Played`).
/// 2. [favorites]: Built-in Favorites playlist.
/// 3. [custom]: User-created custom playlists.
enum PlaylistCategory {
  smart,
  favorites,
  custom,
}

/// Computes the solid flat header background color for Category 1 ([smart])
/// and Category 2 ([favorites]) playlists by applying a slight tonal shift
/// from the badge's background color so the badge contrasts cleanly with NO
/// ambient gradient.
Color computeFlatPlaylistHeaderColor(Color accent, AuraPalette palette) {
  final badgeBg = Color.alphaBlend(
    accent.withValues(alpha: 0.18),
    palette.surface,
  );
  // Shift slightly toward palette.bg for clean contrast against the badge box.
  return Color.lerp(badgeBg, palette.bg, 0.35) ?? badgeBg;
}

/// Hero header for `PlaylistDetailView` supporting all 3 playlist categories:
/// - Category 1 (`smart`) & Category 2 (`favorites`): square fixed badge/icon,
///   NO Hero animation, solid flat tonally-shifted header background (NO gradient).
/// - Category 3 (`custom`): square `EntityHeroArtwork` (custom cover image or
///   2x2 collage / initial fallback), Hero enabled, live ambient gradient from
///   the **first track** currently in the list (or flat `palette.bg` when empty
///   or coverless).
class PlaylistDetailHeader extends ConsumerStatefulWidget {
  final String playlistId;
  final String title;
  final PlaylistCategory category;
  final Playlist? customPlaylist;
  final List<Track> tracks;
  final List<Track> coverTracks;
  final Widget? badgeIcon;
  final Color? badgeAccentColor;
  final Color? flatHeaderColor;
  final bool isDesktop;
  final bool enableHeroTransition;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback? onEditPlaylist;
  final bool isEditDisabled;
  final ValueChanged<Color>? onAmbientColorResolved;

  const PlaylistDetailHeader({
    super.key,
    required this.playlistId,
    required this.title,
    required this.category,
    this.customPlaylist,
    required this.tracks,
    required this.coverTracks,
    this.badgeIcon,
    this.badgeAccentColor,
    this.flatHeaderColor,
    required this.isDesktop,
    this.enableHeroTransition = false,
    required this.onPlay,
    required this.onShuffle,
    this.onEditPlaylist,
    this.isEditDisabled = false,
    this.onAmbientColorResolved,
  });

  @override
  ConsumerState<PlaylistDetailHeader> createState() =>
      _PlaylistDetailHeaderState();
}

class _PlaylistDetailHeaderState extends ConsumerState<PlaylistDetailHeader> {
  Color? _dominantColor;

  @override
  void initState() {
    super.initState();
    _resolveHeaderColor();
  }

  @override
  void didUpdateWidget(covariant PlaylistDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldFirst =
        oldWidget.tracks.isNotEmpty ? oldWidget.tracks.first.path : null;
    final newFirst = widget.tracks.isNotEmpty ? widget.tracks.first.path : null;
    final oldCover = oldWidget.customPlaylist?.coverPath;
    final newCover = widget.customPlaylist?.coverPath;
    if (oldWidget.playlistId != widget.playlistId ||
        oldWidget.category != widget.category ||
        oldFirst != newFirst ||
        oldCover != newCover) {
      _resolveHeaderColor();
    }
  }

  Future<void> _resolveHeaderColor() async {
    // Categories 1 & 2 (Smart & Favorites): flat header color, NO ambient gradient.
    if (widget.category != PlaylistCategory.custom) {
      _dominantColor = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAmbientColorResolved?.call(Colors.transparent);
      });
      return;
    }

    // Category 3 (Custom): if a custom cover image is set, extract from it first.
    final customCoverPath = widget.customPlaylist?.coverPath?.trim();
    if (customCoverPath != null &&
        customCoverPath.isNotEmpty &&
        File(customCoverPath).existsSync()) {
      final key = 'pl_cover:${widget.playlistId}:$customCoverPath';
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
      final extracted = await extractDominantColorFromFile(
        cacheKey: key,
        filePath: customCoverPath,
      );
      if (!mounted) return;
      if (widget.customPlaylist?.coverPath?.trim() == customCoverPath) {
        setState(() => _dominantColor = extracted);
        widget.onAmbientColorResolved?.call(extracted ?? Colors.transparent);
      }
      return;
    }

    // Otherwise: live ambient gradient from the FIRST track in list (or flat bg).
    final firstTrack = widget.tracks.isNotEmpty ? widget.tracks.first : null;
    final hasArt = firstTrack != null &&
        ((firstTrack.artworkPath != null &&
                firstTrack.artworkPath!.isNotEmpty) ||
            firstTrack.hasEmbeddedArt);
    if (!hasArt) {
      if (_dominantColor != null && mounted) {
        setState(() => _dominantColor = null);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAmbientColorResolved?.call(Colors.transparent);
      });
      return;
    }

    final key = 'pl_first:${widget.playlistId}:${firstTrack.path}';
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
      artTrack: firstTrack,
      libraryTracks: allTracks,
    );
    if (!mounted) return;
    final stillFirst =
        widget.tracks.isNotEmpty && widget.tracks.first.path == firstTrack.path;
    if (stillFirst) {
      setState(() => _dominantColor = extracted);
      widget.onAmbientColorResolved?.call(extracted ?? Colors.transparent);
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
    final count = widget.tracks.length;
    final totalSec = widget.tracks.fold<double>(
      0.0,
      (sum, t) => sum + t.duration,
    );
    return '$count ${count == 1 ? 'Track' : 'Tracks'} • Total: ${_formatTotalDuration(totalSec)}';
  }

  Widget _buildArtwork(double size) {
    final palette = context.auraColors;
    if (widget.category != PlaylistCategory.custom) {
      final accent = widget.badgeAccentColor ?? palette.accent;
      final badgeBg = Color.alphaBlend(
        accent.withValues(alpha: 0.18),
        palette.surface,
      );
      return Container(
        key: Key('playlist_badge_${widget.category.name}'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: badgeBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: widget.badgeIcon,
      );
    }

    final playlist = widget.customPlaylist ??
        Playlist(id: widget.playlistId, name: widget.title);
    return EntityHeroArtwork(
      entityType: EntityHeroType.playlist,
      entityId: playlist.id,
      size: size,
      shape: BoxShape.rectangle,
      borderRadius: 12.0,
      enableHero: widget.enableHeroTransition,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.34),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
      child: PlaylistCoverArtwork(
        playlist: playlist,
        coverTracks: widget.coverTracks,
        borderRadius: 12.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final hasTracks = widget.tracks.isNotEmpty;
    final isFlat = widget.category != PlaylistCategory.custom;
    final tint = _dominantColor;
    final hasGradient = !isFlat && tint != null && tint != Colors.transparent;

    final BoxDecoration decoration = isFlat
        ? BoxDecoration(
            color: widget.flatHeaderColor ?? palette.bg,
          )
        : (hasGradient
            ? BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tint.withValues(alpha: 0.34),
                    tint.withValues(alpha: 0.10),
                    palette.bg,
                  ],
                  stops: const [0.0, 0.55, 1.0],
                ),
              )
            : BoxDecoration(color: palette.bg));

    final categoryLabel = switch (widget.category) {
      PlaylistCategory.smart => 'SMART PLAYLIST',
      PlaylistCategory.favorites => 'FAVORITES',
      PlaylistCategory.custom => 'PLAYLIST',
    };

    return Container(
      key: const Key('playlist_detail_header_container'),
      decoration: decoration,
      padding: EdgeInsets.fromLTRB(
        widget.isDesktop ? 24 : 20,
        widget.isDesktop ? 16 : 12,
        widget.isDesktop ? 24 : 20,
        20,
      ),
      child: widget.isDesktop
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _buildArtwork(168),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        categoryLabel,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _metadataSubtitle(),
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          DetailPrimaryPillButton(
                            key: const Key('playlist_detail_play_button'),
                            icon: Icons.play_arrow_rounded,
                            label: 'Play',
                            onPressed: hasTracks ? widget.onPlay : null,
                          ),
                          DetailSecondaryPillButton(
                            key: const Key('playlist_detail_shuffle_button'),
                            icon: Icons.shuffle_rounded,
                            label: 'Shuffle',
                            onPressed: hasTracks ? widget.onShuffle : null,
                          ),
                          if (widget.category != PlaylistCategory.smart &&
                              widget.onEditPlaylist != null)
                            DetailSecondaryPillButton(
                              key: const Key('playlist_detail_edit_button'),
                              icon: Icons.edit_outlined,
                              label: 'Edit Playlist',
                              onPressed: widget.isEditDisabled
                                  ? null
                                  : widget.onEditPlaylist,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildArtwork(156),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _metadataSubtitle(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: DetailPrimaryPillButton(
                        key: const Key('playlist_detail_play_button'),
                        icon: Icons.play_arrow_rounded,
                        label: 'Play',
                        isMobile: true,
                        onPressed: hasTracks ? widget.onPlay : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DetailSecondaryPillButton(
                        key: const Key('playlist_detail_shuffle_button'),
                        icon: Icons.shuffle_rounded,
                        label: 'Shuffle',
                        isMobile: true,
                        onPressed: hasTracks ? widget.onShuffle : null,
                      ),
                    ),
                    if (widget.category != PlaylistCategory.smart &&
                        widget.onEditPlaylist != null) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        key: const Key('playlist_detail_edit_button'),
                        tooltip: 'Edit Playlist',
                        style: IconButton.styleFrom(
                          foregroundColor: palette.textPrimary,
                          backgroundColor:
                              palette.surface.withValues(alpha: 0.55),
                          side: BorderSide(color: palette.border),
                          shape: const StadiumBorder(),
                          minimumSize: const Size(38, 38),
                          fixedSize: const Size(38, 38),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.isEditDisabled
                            ? null
                            : widget.onEditPlaylist,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    ],
                  ],
                ),
              ],
            ),
    );
  }
}
