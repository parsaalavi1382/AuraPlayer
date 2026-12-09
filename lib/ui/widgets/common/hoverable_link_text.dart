import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Desktop-friendly interactive text link:
/// - On Desktop mouse hover (when [onTap] is non-null and [enableHover] is
///   true), highlights text in [palette.accent], shows a dashed underline, and
///   switches the cursor to [SystemMouseCursors.click].
/// - On Mobile or when [onTap] is null, renders clean plain text (still
///   tappable if [onTap] is provided).
class HoverableLinkText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign textAlign;
  final VoidCallback? onTap;
  final bool enableHover;

  const HoverableLinkText({
    super.key,
    required this.text,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign = TextAlign.start,
    this.onTap,
    this.enableHover = true,
  });

  @override
  State<HoverableLinkText> createState() => _HoverableLinkTextState();
}

class _HoverableLinkTextState extends State<HoverableLinkText> {
  bool _hovered = false;

  bool get _isDesktopPlatform =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final interactive = widget.onTap != null;
    final showHover = interactive && widget.enableHover && _isDesktopPlatform;
    final activeHover = showHover && _hovered;

    final effectiveStyle = activeHover
        ? widget.style.copyWith(
            color: palette.accent,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.solid,
            decorationColor: palette.accent,
          )
        : widget.style;

    final textWidget = Text(
      widget.text,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
      style: effectiveStyle,
    );

    if (!interactive) return textWidget;

    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: textWidget,
    );

    if (!showHover) return tappable;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: tappable,
    );
  }
}
