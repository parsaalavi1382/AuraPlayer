import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Shared responsive Grid Card wrapper for Albums, Artists, Genres, and
/// Playlists:
/// - Smooth accent border + subtle hover elevation/tint on hover
/// - Strictly NO overlay action buttons (neither Play nor Trash/Delete)
/// - Desktop: left-click navigates via [onTap]; context menu strictly on
///   Right-Click ([onSecondaryTapDown])
/// - Mobile: long-press opens the collection action sheet ([onLongPress]).
class LibraryGridCard extends StatefulWidget {
  final Key? cardKey;
  final Widget artwork;
  final Widget subtitleSection;
  final VoidCallback onTap;
  final GestureTapDownCallback? onSecondaryTapDown;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;

  const LibraryGridCard({
    super.key,
    this.cardKey,
    required this.artwork,
    required this.subtitleSection,
    required this.onTap,
    this.onSecondaryTapDown,
    this.onLongPress,
    this.padding = const EdgeInsets.all(10),
  });

  @override
  State<LibraryGridCard> createState() => _LibraryGridCardState();
}

class _LibraryGridCardState extends State<LibraryGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: InkWell(
          key: widget.cardKey,
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          onLongPress: isDesktop ? null : widget.onLongPress,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: widget.padding,
            decoration: BoxDecoration(
              color: _hovered
                  ? Color.alphaBlend(
                      palette.accent.withValues(alpha: 0.06),
                      palette.surface,
                    )
                  : palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _hovered
                    ? palette.accent.withValues(alpha: 0.45)
                    : palette.border,
              ),
              boxShadow: _hovered
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : const [],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Center(child: widget.artwork),
                ),
                const SizedBox(height: 8),
                widget.subtitleSection,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
