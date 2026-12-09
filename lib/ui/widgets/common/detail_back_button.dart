import 'package:material_ui/material_ui.dart';

/// Reusable high-contrast circular translucent Back button (`40x40`) for
/// Mobile detail views (`AlbumDetailView`, Artist, Genre, Playlist).
///
/// Designed to float in the top-left corner inside `SafeArea` (`top: 8,
/// left: 12`) over ambient cover gradients so it stays legible on both bright
/// and dark artwork.
class DetailBackButton extends StatelessWidget {
  final VoidCallback onPressed;

  const DetailBackButton({
    super.key,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        key: const Key('album_detail_back_button'),
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
