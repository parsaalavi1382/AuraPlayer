import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/artist_splitter.dart';
import '../../../core/providers/app_providers.dart';
import '../../theme/aura_theme.dart';

/// Multi-artist interactive link text widget powered by `artist_splitter.dart`:
/// - Splits multi-artist metadata into individual artist names separated by
///   plain, non-interactive `', '` delimiters.
/// - Wraps each artist in an independent `MouseRegion` + `Listener` +
///   `GestureDetector(behavior: HitTestBehavior.opaque)` so individual artist
///   taps trigger immediately and reliably win the gesture arena over parent
///   `InkWell` / `GestureDetector` rows and cards (even rows with `onDoubleTap`).
/// - On Desktop mouse hover, underlines and highlights **ONLY the hovered
///   artist's name** (never commas, adjacent artists, or trailing whitespace).
class ArtistLinksText extends ConsumerWidget {
  final List<String> artists;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign textAlign;
  final bool enableHover;
  final bool interactive;
  final ValueChanged<String>? onArtistTap;
  final String? trailingSuffix;
  final bool userEdited;

  const ArtistLinksText({
    super.key,
    required this.artists,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign = TextAlign.start,
    this.enableHover = true,
    this.interactive = true,
    this.onArtistTap,
    this.trailingSuffix,
    this.userEdited = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeSeparators = ref.watch(
      appSettingsProvider.select((s) => s.activeSeparators),
    );
    final resolvedArtists = splitArtists(
      artists,
      activeSeparators,
      userEdited: userEdited,
    );

    if (!interactive) {
      final fullText = resolvedArtists.join(', ') + (trailingSuffix ?? '');
      return Text(
        fullText,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        style: style,
      );
    }

    void handleTap(String artistName) {
      if (onArtistTap != null) {
        onArtistTap!(artistName);
      } else {
        ref.read(detailNavigationProvider.notifier).openArtist(
              artistName,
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
    for (var i = 0; i < resolvedArtists.length; i++) {
      final name = resolvedArtists[i];
      children.add(
        Flexible(
          child: _ArtistLinkSegment(
            name: name,
            style: style,
            enableHover: enableHover,
            onTap: () => handleTap(name),
          ),
        ),
      );
      if (i < resolvedArtists.length - 1) {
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

    if (trailingSuffix != null && trailingSuffix!.isNotEmpty) {
      children.add(
        Flexible(
          child: Text(
            trailingSuffix!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: style,
          ),
        ),
      );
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

class _ArtistLinkSegment extends StatefulWidget {
  final String name;
  final TextStyle style;
  final bool enableHover;
  final VoidCallback onTap;

  const _ArtistLinkSegment({
    required this.name,
    required this.style,
    required this.enableHover,
    required this.onTap,
  });

  @override
  State<_ArtistLinkSegment> createState() => _ArtistLinkSegmentState();
}

class _ArtistLinkSegmentState extends State<_ArtistLinkSegment> {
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
