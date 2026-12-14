import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/player_state_model.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../detail/entity_hero_artwork.dart';
import '../library/collection_context_menu.dart';
import '../library/library_grid_card.dart';
import '../library/library_toolbar.dart';
import '../sort_menu_panel.dart';
import 'edit_playlist_modal.dart';
import 'playlist_cover_artwork.dart';
import 'playlist_detail_header.dart';

/// Sliver-based `CUSTOM PLAYLISTS` section:
/// - Header row with `CUSTOM PLAYLISTS`, muted count (`N playlists`), and a
///   compact Apply-gated sort trigger (`Name`, `Recently Created`, `Track Count`).
/// - Polished full-width dashed-border empty state with `+ Create Playlist` CTA.
/// - Responsive `SliverGrid` matching `Albums` / `Genres` / `Artists` card
///   breakpoints (`maxCrossAxisExtent: 190`, `16px` spacing) with `1:1` square
///   cover artwork / initial placeholder, bold title, and muted track count.
class CustomPlaylistsSection extends StatelessWidget {
  final List<Playlist> playlists;
  final bool isDesktop;
  final GlobalKey sortButtonKey;
  final PlaylistSortField sortField;
  final bool sortAscending;
  final void Function(PlaylistSortField field, bool ascending) onApplySort;
  final VoidCallback onCreatePlaylist;
  final Track? Function(String path) trackByPath;

  const CustomPlaylistsSection({
    super.key,
    required this.playlists,
    required this.isDesktop,
    required this.sortButtonKey,
    required this.sortField,
    required this.sortAscending,
    required this.onApplySort,
    required this.onCreatePlaylist,
    required this.trackByPath,
  });

  static String sortFieldLabel(PlaylistSortField field) => switch (field) {
        PlaylistSortField.name => 'Name',
        PlaylistSortField.recentlyCreated => 'Recently Created',
        PlaylistSortField.trackCount => 'Track Count',
      };

  void _openSortMenu(BuildContext context) {
    if (isDesktop) {
      showAnchoredSortPopover<PlaylistSortField>(
        context: context,
        anchorKey: sortButtonKey,
        fields: PlaylistSortField.values,
        labelBuilder: sortFieldLabel,
        initialField: sortField,
        initialAscending: sortAscending,
        onApply: onApplySort,
      );
    } else {
      showSortBottomSheet<PlaylistSortField>(
        context: context,
        fields: PlaylistSortField.values,
        labelBuilder: sortFieldLabel,
        initialField: sortField,
        initialAscending: sortAscending,
        onApply: onApplySort,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final count = playlists.length;
    final countLabel = '$count ${count == 1 ? 'playlist' : 'playlists'}';

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'CUSTOM PLAYLISTS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        countLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary.withValues(alpha: 0.75),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                LibrarySortTriggerButton(
                  triggerKey: sortButtonKey,
                  label: sortFieldLabel(sortField),
                  ascending: sortAscending,
                  onTap: () => _openSortMenu(context),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (playlists.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyCustomPlaylistsCard(onCreatePlaylist: onCreatePlaylist),
          )
        else
          SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.76,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final playlist = playlists[index];
                final coverTracks =
                    resolvePlaylistCoverTracks(playlist, trackByPath);
                return _CustomPlaylistGridCard(
                  playlist: playlist,
                  coverTracks: coverTracks,
                );
              },
              childCount: playlists.length,
            ),
          ),
      ],
    );
  }
}

class _EmptyCustomPlaylistsCard extends StatelessWidget {
  final VoidCallback onCreatePlaylist;

  const _EmptyCustomPlaylistsCard({required this.onCreatePlaylist});

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return CustomPaint(
      key: const Key('custom_playlists_empty_state'),
      painter: _DashedRoundedBorderPainter(
        color: palette.border.withValues(alpha: 0.9),
        radius: 12.0,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        decoration: BoxDecoration(
          color: palette.surface.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: 38,
              color: palette.textSecondary.withValues(alpha: 0.65),
            ),
            const SizedBox(height: 10),
            Text(
              'No custom playlists yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Create a playlist to organize your favorite tracks',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('empty_create_playlist_button'),
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                side: BorderSide(color: palette.border),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              onPressed: onCreatePlaylist,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text(
                'Create Playlist',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomPlaylistGridCard extends ConsumerWidget {
  final Playlist playlist;
  final List<Track> coverTracks;

  const _CustomPlaylistGridCard({
    required this.playlist,
    required this.coverTracks,
  });

  Future<void> _openEditModal(BuildContext context) async {
    await showEditPlaylistModal(
      context: context,
      category: PlaylistCategory.custom,
      playlistId: playlist.id,
      currentName: playlist.name,
      currentCoverPath: playlist.coverPath,
      initialOrderedTrackPaths: playlist.trackPaths,
    );
  }

  Future<void> _confirmAndDelete(BuildContext context, WidgetRef ref) async {
    final palette = context.auraColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.border),
        ),
        title: Text(
          'Delete playlist?',
          style: TextStyle(color: palette.textPrimary, fontSize: 16),
        ),
        content: Text(
          'Delete "${playlist.name}"? Your audio files will not be deleted.',
          style: TextStyle(color: palette.textSecondary, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: TextButton.styleFrom(foregroundColor: palette.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(libraryProvider.notifier).deletePlaylist(playlist.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final pl = playlist;
    final count = pl.trackPaths.length;

    return LibraryGridCard(
      cardKey: Key('custom_playlist_card_${pl.id}'),
      onTap: () => ref.read(detailNavigationProvider.notifier).openPlaylist(
            pl.id,
            originTab: DetailOriginTab.playlists,
            enableHeroTransition: true,
          ),
      onSecondaryTapDown: (details) => showDesktopCollectionContextMenu(
        context: context,
        ref: ref,
        globalPosition: details.globalPosition,
        trackPaths: pl.trackPaths,
        showAddToPlaylist: false,
        editLabel: 'Edit playlist',
        onEdit: () => _openEditModal(context),
        deleteLabel: 'Delete playlist',
        onDelete: () => _confirmAndDelete(context, ref),
      ),
      onLongPress: () => showMobileCollectionActionSheet(
        context: context,
        ref: ref,
        leadingArtwork: SizedBox(
          width: 46,
          height: 46,
          child: PlaylistCoverArtwork(
            playlist: pl,
            coverTracks: coverTracks,
            borderRadius: 8,
          ),
        ),
        title: pl.name,
        subtitle: '$count ${count == 1 ? 'track' : 'tracks'}',
        trackPaths: pl.trackPaths,
        showAddToPlaylist: false,
        editLabel: 'Edit playlist',
        onEdit: () => _openEditModal(context),
        deleteLabel: 'Delete playlist',
        onDelete: () => _confirmAndDelete(context, ref),
      ),
      artwork: LayoutBuilder(
        builder: (context, box) {
          final side = box.biggest.shortestSide.isFinite &&
                  box.biggest.shortestSide > 0
              ? box.biggest.shortestSide
              : 120.0;
          return EntityHeroArtwork(
            entityType: EntityHeroType.playlist,
            entityId: pl.id,
            size: side,
            shape: BoxShape.rectangle,
            borderRadius: 8,
            child: PlaylistCoverArtwork(
              playlist: pl,
              coverTracks: coverTracks,
              borderRadius: 8,
            ),
          );
        },
      ),
      subtitleSection: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pl.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count ${count == 1 ? 'track' : 'tracks'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedRoundedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedRoundedBorderPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dashLen = 6.0;
    const gapLen = 5.0;

    for (final ui.PathMetric metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLen).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
