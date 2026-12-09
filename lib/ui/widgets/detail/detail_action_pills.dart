import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Shared compact pill-shaped primary action button (`Play Album`, `Play All`,
/// etc.) used across all detail page headers and Desktop sticky top bars so
/// every detail view (`AlbumDetailView`, and future Artist/Genre/Playlist
/// views) shares identical sleek proportions:
/// - Desktop: `34px` height, `16px` horizontal padding, `16px` icon, `13px`
///   label, `6px` icon-text gap.
/// - Mobile: `38px` height, `18px` horizontal padding, `18px` icon, `13.5px`
///   label, `6px` icon-text gap.
class DetailPrimaryPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isMobile;

  const DetailPrimaryPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isMobile = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final height = isMobile ? 38.0 : 34.0;
    final hPad = isMobile ? 18.0 : 16.0;
    final iconSize = isMobile ? 18.0 : 16.0;
    final fontSize = isMobile ? 13.5 : 13.0;

    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        fixedSize: Size.fromHeight(height),
        minimumSize: Size(0, height),
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: iconSize),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: fontSize,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared compact pill-shaped secondary outlined action button (`Shuffle`,
/// `Edit Album`, etc.) matching [DetailPrimaryPillButton]'s exact dimensions.
class DetailSecondaryPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isMobile;

  const DetailSecondaryPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isMobile = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final height = isMobile ? 38.0 : 34.0;
    final hPad = isMobile ? 18.0 : 16.0;
    final iconSize = isMobile ? 18.0 : 16.0;
    final fontSize = isMobile ? 13.5 : 13.0;

    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.textPrimary,
        backgroundColor: palette.surface.withValues(alpha: 0.55),
        side: BorderSide(color: palette.border),
        shape: const StadiumBorder(),
        fixedSize: Size.fromHeight(height),
        minimumSize: Size(0, height),
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: iconSize),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: fontSize,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
