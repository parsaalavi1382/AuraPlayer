import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../ico_logo.dart';
import 'track_properties_view.dart';

/// Launches the Track Properties view:
/// - **Desktop (`>= 700px`):** Presents a cleanly framed `540x620` sub-window
///   dialog with the AuraPlayer icon and title
///   `Properties — <Track Title> - AuraPlayer`.
/// - **Mobile (`< 700px`):** Presents the shared [TrackPropertiesContent]
///   inside a dark scrollable modal bottom sheet.
Future<void> showTrackProperties(BuildContext context, Track track) {
  final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;
  if (isDesktop) {
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) => DesktopPropertiesWindow(track: track),
    );
  }

  final palette = context.auraColors;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.86,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Properties — ${track.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: palette.textSecondary,
                    ),
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            Flexible(
              child: TrackPropertiesContent(
                track: track,
                isDesktop: false,
                onClose: () => Navigator.of(sheetCtx).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Framed Desktop sub-window dialog (`~540x620px`) displaying the AuraPlayer
/// window icon, `Properties — <Track Title> - AuraPlayer` title bar, and
/// [TrackPropertiesContent].
class DesktopPropertiesWindow extends StatelessWidget {
  final Track track;

  const DesktopPropertiesWindow({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Dialog(
      key: const Key('desktop_track_properties_window'),
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 500,
          maxWidth: 540,
          maxHeight: 620,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 42,
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
              decoration: BoxDecoration(
                color: palette.bg,
                border: Border(bottom: BorderSide(color: palette.border)),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: const AuraIcoLogo(size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Properties — ${track.title} - AuraPlayer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: palette.textSecondary,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: TrackPropertiesContent(
                track: track,
                isDesktop: true,
                onClose: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
