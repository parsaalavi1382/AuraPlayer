import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../theme/aura_theme.dart';

/// Multi-genre interactive link text widget mirroring `ArtistLinksText`:
/// - Splits multi-genre strings using the shared `splitGenres` parser into
///   individual genre segments separated by plain, non-interactive `', '`.
/// - Wraps each genre in an independent `MouseRegion` + immediate `Listener` +
///   `GestureDetector(behavior: HitTestBehavior.opaque)` so individual genre
///   clicks trigger immediately and win the gesture arena over parent rows
///   (even rows with `onDoubleTap`).
/// - On Desktop mouse hover, underlines and highlights **ONLY the hovered
///   genre's text** (never commas, adjacent genres, or trailing whitespace).
class GenreLinksText extends ConsumerWidget {
  final String genre;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign textAlign;
  final bool enableHover;
  final bool interactive;
  final ValueChanged<String>? onGenreTap;
  final bool userEdited;

  const GenreLinksText({
    super.key,
    required this.genre,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign = TextAlign.start,
    this.enableHover = true,
    this.interactive = true,
    this.onGenreTap,
    this.userEdited = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final multiGenreEnabled = ref.watch(
      libraryProvider.select((s) => s.settings.multiGenreEnabled),
    );
    final activeGenreSeparators = ref.watch(
      libraryProvider.select((s) => s.settings.activeGenreSeparators),
    );
    final resolvedGenres = splitGenres(
      genre,
      userEdited: userEdited,
      multiGenreEnabled: multiGenreEnabled,
      activeSeparators: activeGenreSeparators,
    );

    if (resolvedGenres.isEmpty) {
      return Text(
        '—',
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        style: style,
      );
    }

    if (!interactive) {
      return Text(
        resolvedGenres.join(', '),
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        style: style,
      );
    }

    void handleTap(String genreName) {
      if (onGenreTap != null) {
        onGenreTap!(genreName);
      } else {
        ref.read(detailNavigationProvider.notifier).openGenre(
              genreName,
              enableHeroTransition: false,
            );
      }
    }

    final mainAlign = textAlign == TextAlign.center
        ? MainAxisAlignment.center
        : (textAlign == TextAlign.end || textAlign == TextAlign.right
            ? MainAxisAlignment.end
            : MainAxisAlignment.start);

    final children = <Widget>[];
    for (var i = 0; i < resolvedGenres.length; i++) {
      final name = resolvedGenres[i];
      children.add(
        Flexible(
          child: _GenreLinkSegment(
            name: name,
            style: style,
            enableHover: enableHover,
            onTap: () => handleTap(name),
          ),
        ),
      );
      if (i < resolvedGenres.length - 1) {
        children.add(
          Text(
            ', ',
            maxLines: 1,
            softWrap: false,
            style: style,
          ),
        );
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAlign,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: children,
    );
  }
}

class _GenreLinkSegment extends StatefulWidget {
  final String name;
  final TextStyle style;
  final bool enableHover;
  final VoidCallback onTap;

  const _GenreLinkSegment({
    required this.name,
    required this.style,
    required this.enableHover,
    required this.onTap,
  });

  @override
  State<_GenreLinkSegment> createState() => _GenreLinkSegmentState();
}

class _GenreLinkSegmentState extends State<_GenreLinkSegment> {
  bool _hovered = false;
  Offset? _downPosition;

  bool get _isDesktopPlatform =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final showHover = widget.enableHover && _isDesktopPlatform;
    final activeHover = showHover && _hovered;

    final effectiveStyle = activeHover
        ? widget.style.copyWith(
            color: palette.accent,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.solid,
            decorationColor: palette.accent,
          )
        : widget.style;

    final child = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (event.buttons == kPrimaryButton || event.buttons == 0) {
          _downPosition = event.position;
        }
      },
      onPointerUp: (event) {
        final start = _downPosition;
        _downPosition = null;
        if (start != null && (event.position - start).distance < 10.0) {
          widget.onTap();
        }
      },
      onPointerCancel: (_) => _downPosition = null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Text(
          widget.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: effectiveStyle,
        ),
      ),
    );

    if (!showHover) return child;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: child,
    );
  }
}
