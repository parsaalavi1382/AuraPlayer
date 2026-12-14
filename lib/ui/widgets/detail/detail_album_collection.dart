import 'package:material_ui/material_ui.dart';

import '../../../models/library_groups.dart';
import '../../theme/aura_theme.dart';
import '../album/album_detail_header.dart';
import '../artwork_widget.dart';
import '../common/artist_links_text.dart';
import 'multi_select_lock.dart';

/// Shared titled album collection widget used in `ArtistDetailView` (for
/// `Albums` and `Appears on`) and future detail pages:
/// - **Desktop:** Responsive multi-row matrix matching `AlbumsView` card sizing.
/// - **Mobile:** Single-row horizontal scrollable shelf so covers don't push
///   the track list far down the screen.
/// - **Scoped `Hero`:** Album cards do NOT attach active `Hero` widgets when
///   the parent detail page opens or closes (preventing stray album-cover
///   flights); only the single clicked album card activates its `Hero` when
///   explicitly tapped to push `AlbumDetailView`.
/// - **Automatic Visibility:** Renders `SizedBox.shrink()` when [albums] is empty.
class DetailAlbumCollection extends StatefulWidget {
  final String title;
  final List<AlbumGroup> albums;
  final bool isDesktop;
  final ValueChanged<AlbumGroup> onAlbumTap;
  final bool enableHeroTransition;
  final bool isMultiSelectActive;

  const DetailAlbumCollection({
    super.key,
    required this.title,
    required this.albums,
    required this.isDesktop,
    required this.onAlbumTap,
    this.enableHeroTransition = true,
    this.isMultiSelectActive = false,
  });

  @override
  State<DetailAlbumCollection> createState() => _DetailAlbumCollectionState();
}

class _DetailAlbumCollectionState extends State<DetailAlbumCollection> {
  String? _activeHeroAlbumKey;
  bool _wasCurrentRoute = true;

  void _handleAlbumTap(AlbumGroup album) {
    if (!widget.enableHeroTransition) {
      widget.onAlbumTap(album);
      return;
    }
    setState(() => _activeHeroAlbumKey = album.albumKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onAlbumTap(album);
      }
    });
  }

  void _scheduleHeroClearAfterReturn(String keyToClear) {
    Future<void>.delayed(const Duration(milliseconds: 340), () {
      if (!mounted) return;
      final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
      if (isCurrent && _activeHeroAlbumKey == keyToClear) {
        setState(() => _activeHeroAlbumKey = null);
      }
    });
  }

  Widget _buildAlbumCard(
    BuildContext context,
    AuraPalette palette,
    AlbumGroup album, {
    double? fixedWidth,
  }) {
    final artTrack = album.representativeArtworkTrack;
    final attachHero = widget.enableHeroTransition &&
        _activeHeroAlbumKey == album.albumKey;

    final card = InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _handleAlbumTap(album),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final art = ArtworkWidget(
                    track: artTrack,
                    size: box.biggest.shortestSide,
                    borderRadius: 8,
                  );
                  if (!attachHero) return art;
                  return Hero(
                    tag: albumCoverHeroTag(album.albumKey),
                    createRectTween: (begin, end) =>
                        MaterialRectCenterArcTween(begin: begin, end: end),
                    child: art,
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              album.albumName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 2),
            ArtistLinksText(
              artists: album.albumArtists,
              userEdited: album.hasUserEditedMetadata,
              interactive: widget.isDesktop,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );

    if (fixedWidth != null) {
      return SizedBox(width: fixedWidth, child: card);
    }
    return card;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.albums.isEmpty) return const SizedBox.shrink();

    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!_wasCurrentRoute && isCurrentRoute && _activeHeroAlbumKey != null) {
      _scheduleHeroClearAfterReturn(_activeHeroAlbumKey!);
    }
    _wasCurrentRoute = isCurrentRoute;

    final palette = context.auraColors;
    final hPad = widget.isDesktop ? 24.0 : 16.0;

    return MultiSelectInteractionLock(
      locked: widget.isMultiSelectActive,
      child: Padding(
        padding: EdgeInsets.only(bottom: widget.isDesktop ? 24 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 12),
            child: Text(
              widget.title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: widget.isDesktop ? 17 : 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ),
          if (widget.isDesktop)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.76,
                ),
                itemCount: widget.albums.length,
                itemBuilder: (context, index) => _buildAlbumCard(
                  context,
                  palette,
                  widget.albums[index],
                ),
              ),
            )
          else
            SizedBox(
              height: 204,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: hPad),
                itemCount: widget.albums.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) => _buildAlbumCard(
                  context,
                  palette,
                  widget.albums[index],
                  fixedWidth: 146,
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}
