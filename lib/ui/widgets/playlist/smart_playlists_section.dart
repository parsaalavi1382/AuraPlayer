import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/playlist.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../library/collection_context_menu.dart';
import 'edit_playlist_modal.dart';
import 'playlist_detail_header.dart';

/// Descriptor for one built-in Smart Playlist card.
class SmartPlaylistItem {
  final String playlistId;
  final Key cardKey;
  final String title;
  final IconData? icon;
  final Widget? customIcon;
  final Color accent;
  final List<Track> tracks;

  const SmartPlaylistItem({
    required this.playlistId,
    required this.cardKey,
    required this.title,
    this.icon,
    this.customIcon,
    required this.accent,
    required this.tracks,
  }) : assert(icon != null || customIcon != null);
}

/// Responsive `SMART PLAYLISTS` section:
/// - Header row: `SMART PLAYLISTS` on the left + `+ New Playlist` pill button
///   on the right, vertically centered (`MainAxisAlignment.spaceBetween`).
/// - **Desktop (`>= 700px`):** Single full-width 4-column row (`1x4`).
/// - **Mobile (`< 700px`):** Full-width `2x2` grid with `12px` spacing.
class SmartPlaylistsSection extends StatelessWidget {
  final List<SmartPlaylistItem> items;
  final bool isDesktop;
  final VoidCallback onCreatePlaylist;

  const SmartPlaylistsSection({
    super.key,
    required this.items,
    required this.isDesktop,
    required this.onCreatePlaylist,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'SMART PLAYLISTS',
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
            FilledButton.tonalIcon(
              key: const Key('playlists_new_button'),
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onCreatePlaylist,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text(
                'New Playlist',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (isDesktop)
          LayoutBuilder(
            builder: (context, constraints) {
              // At narrow desktop widths (e.g. side panel open), wrap cleanly
              // into a 2x2 grid so cards never overflow horizontally.
              if (constraints.maxWidth < 520 && items.length >= 4) {
                return Column(
                  key: const Key('smart_playlists_desktop_row'),
                  children: [
                    Row(
                      children: [
                        Expanded(child: _SmartPlaylistCard(item: items[0])),
                        const SizedBox(width: 12),
                        Expanded(child: _SmartPlaylistCard(item: items[1])),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _SmartPlaylistCard(item: items[2])),
                        const SizedBox(width: 12),
                        Expanded(child: _SmartPlaylistCard(item: items[3])),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                key: const Key('smart_playlists_desktop_row'),
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: _SmartPlaylistCard(item: items[i])),
                  ],
                ],
              );
            },
          )
        else
          Column(
            key: const Key('smart_playlists_mobile_grid'),
            children: [
              Row(
                children: [
                  Expanded(child: _SmartPlaylistCard(item: items[0])),
                  const SizedBox(width: 12),
                  Expanded(child: _SmartPlaylistCard(item: items[1])),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _SmartPlaylistCard(item: items[2])),
                  const SizedBox(width: 12),
                  Expanded(child: _SmartPlaylistCard(item: items[3])),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

class _SmartPlaylistCard extends ConsumerWidget {
  final SmartPlaylistItem item;

  const _SmartPlaylistCard({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final count = item.tracks.length;
    final paths = item.tracks.map((t) => t.path).toList(growable: false);
    final isFavorites = item.playlistId == SmartPlaylistIds.favorites;

    void openEditFavorites() {
      showEditPlaylistModal(
        context: context,
        category: PlaylistCategory.favorites,
        playlistId: item.playlistId,
        currentName: item.title,
        initialOrderedTrackPaths: paths,
      );
    }

    return GestureDetector(
      onSecondaryTapDown: (details) => showDesktopCollectionContextMenu(
        context: context,
        ref: ref,
        globalPosition: details.globalPosition,
        trackPaths: paths,
        showAddToPlaylist: false,
        editLabel: isFavorites ? 'Edit playlist' : null,
        onEdit: isFavorites ? openEditFavorites : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: item.cardKey,
          borderRadius: BorderRadius.circular(12),
          onTap: () => ref.read(detailNavigationProvider.notifier).openPlaylist(
                item.playlistId,
                originTab: DetailOriginTab.playlists,
                enableHeroTransition: false,
              ),
          onLongPress: MediaQuery.sizeOf(context).width >= 700.0
              ? null
              : () => showMobileCollectionActionSheet(
            context: context,
            ref: ref,
            leadingArtwork: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: item.accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: item.customIcon ??
                    Icon(item.icon, size: 22, color: item.accent),
              ),
            ),
            title: item.title,
            subtitle: '$count ${count == 1 ? 'track' : 'tracks'}',
            trackPaths: paths,
            showAddToPlaylist: false,
            editLabel: isFavorites ? 'Edit playlist' : null,
            onEdit: isFavorites ? openEditFavorites : null,
          ),
          child: LayoutBuilder(
            builder: (context, cardConstraints) {
              final compactCard = cardConstraints.maxWidth < 110;
              final pad = compactCard ? 8.0 : 12.0;
              final iconBoxSize = compactCard ? 34.0 : 42.0;
              final gap = compactCard ? 6.0 : 10.0;
              return Container(
                padding: EdgeInsets.all(pad),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: iconBoxSize,
                      height: iconBoxSize,
                      decoration: BoxDecoration(
                        color: item.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: item.customIcon ??
                          Icon(
                            item.icon,
                            color: item.accent,
                            size: compactCard ? 18 : 22,
                          ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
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
                    ),
                  ],
                ),
              );
            },
          ),
      ),
      ),
    );
  }
}

/// Exact vector port of `python/assets/recently_added.svg` (32x32 viewBox):
/// two overlapping rounded squares with a centered rounded `+` inside.
class RecentlyAddedVectorIcon extends StatelessWidget {
  final Color color;
  final double size;

  const RecentlyAddedVectorIcon({
    super.key,
    required this.color,
    this.size = 22.0,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: const Key('recently_added_vector_icon'),
      size: Size.square(size),
      painter: _RecentlyAddedIconPainter(color: color),
    );
  }
}

class _RecentlyAddedIconPainter extends CustomPainter {
  final Color color;

  const _RecentlyAddedIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 32.0;
    canvas.save();
    canvas.scale(scale, scale);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.87
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final frontOuter = RRect.fromLTRBR(8.22, 8.22, 30.0, 30.0, const Radius.circular(2.81));
    final backCenter = RRect.fromLTRBR(2.935, 2.935, 22.845, 22.845, const Radius.circular(2.485));
    final frontCenter = RRect.fromLTRBR(9.15, 9.15, 29.07, 29.07, const Radius.circular(1.87));

    // Back rounded square clipped outside the front rounded square
    canvas.save();
    final clipOutFront = Path.combine(
      PathOperation.difference,
      Path()..addRect(const Rect.fromLTWH(0, 0, 32, 32)),
      Path()..addRRect(frontOuter),
    );
    canvas.clipPath(clipOutFront);
    canvas.drawRRect(backCenter, strokePaint);
    canvas.restore();

    // Front rounded square
    canvas.drawRRect(frontCenter, strokePaint);

    // Centered rounded '+' inside the front rounded square
    final plusPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.86
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(14.1, 19.11),
      const Offset(24.09, 19.11),
      plusPaint,
    );
    canvas.drawLine(
      const Offset(19.07, 14.1),
      const Offset(19.07, 24.09),
      plusPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RecentlyAddedIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
