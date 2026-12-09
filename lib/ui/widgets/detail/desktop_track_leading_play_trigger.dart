import 'package:material_ui/material_ui.dart';

/// Shared Desktop-only leading play trigger for track rows inside detail views:
/// - Wraps the leading `#` index cell (`AlbumDetailView`) or small square
///   cover thumbnail (`ArtistDetailView` / `GenreDetailView`).
/// - Shows `SystemMouseCursors.click` when hovering directly over the trigger
///   without altering the rest of the row's cursor.
/// - Single-clicking immediately starts playing that track via [onPlay], while
///   clicks elsewhere on the row preserve single-click selection and
///   double-click playback.
class DesktopTrackLeadingPlayTrigger extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPlay;
  final bool enabled;

  const DesktopTrackLeadingPlayTrigger({
    super.key,
    required this.child,
    required this.onPlay,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled || onPlay == null) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPlay,
        child: child,
      ),
    );
  }
}
