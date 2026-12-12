import 'package:material_ui/material_ui.dart';

import '../theme/aura_theme.dart';

/// Shared draft-state sort menu content with field radio options,
/// Ascending / Descending direction toggles, and an `Apply` button that stays
/// disabled until the user changes either the sort field or direction.
class SortMenuContent<T> extends StatefulWidget {
  final List<T> fields;
  final String Function(T field) labelBuilder;
  final T initialField;
  final bool initialAscending;
  final void Function(T field, bool ascending) onApply;
  final bool compact;

  /// Optional field (e.g. `Custom` in playlist detail) that closes the menu
  /// and invokes [onApply] immediately on tap—even if already selected—and
  /// hides the Ascending/Descending direction toggle while selected.
  final T? instantSelectField;

  const SortMenuContent({
    super.key,
    required this.fields,
    required this.labelBuilder,
    required this.initialField,
    required this.initialAscending,
    required this.onApply,
    this.compact = false,
    this.instantSelectField,
  });

  @override
  State<SortMenuContent<T>> createState() => _SortMenuContentState<T>();
}

class _SortMenuContentState<T> extends State<SortMenuContent<T>> {
  late T _draftField;
  late bool _draftAscending;

  @override
  void initState() {
    super.initState();
    _draftField = widget.initialField;
    _draftAscending = widget.initialAscending;
  }

  bool get _hasChanges =>
      _draftField != widget.initialField ||
      _draftAscending != widget.initialAscending;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final rowPadV = widget.compact ? 8.0 : 10.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(left: 8, bottom: widget.compact ? 4 : 6),
          child: Text(
            'Sort by',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: widget.compact ? 14.5 : 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final field in widget.fields)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              if (widget.instantSelectField != null &&
                  field == widget.instantSelectField) {
                Navigator.of(context).pop();
                widget.onApply(field, _draftAscending);
                return;
              }
              setState(() => _draftField = field);
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: rowPadV),
              child: Row(
                children: [
                  Icon(
                    _draftField == field
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: widget.compact ? 18 : 20,
                    color: _draftField == field
                        ? palette.accent
                        : palette.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.labelBuilder(field),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _draftField == field
                            ? palette.accent
                            : palette.textPrimary,
                        fontSize: widget.compact ? 13.5 : 14,
                        fontWeight: _draftField == field
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.instantSelectField == null ||
            _draftField != widget.instantSelectField) ...[
          Divider(height: widget.compact ? 14 : 16, color: palette.border),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _draftAscending = true),
                  child: Container(
                    padding:
                        EdgeInsets.symmetric(vertical: widget.compact ? 8 : 10),
                    decoration: BoxDecoration(
                      color: _draftAscending
                          ? palette.surfaceSelected
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.arrow_upward_rounded,
                          size: 16,
                          color: _draftAscending
                              ? palette.accent
                              : palette.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Ascending',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _draftAscending
                                  ? palette.accent
                                  : palette.textPrimary,
                              fontSize: 13.5,
                              fontWeight: _draftAscending
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _draftAscending = false),
                  child: Container(
                    padding:
                        EdgeInsets.symmetric(vertical: widget.compact ? 8 : 10),
                    decoration: BoxDecoration(
                      color: !_draftAscending
                          ? palette.surfaceSelected
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.arrow_downward_rounded,
                          size: 16,
                          color: !_draftAscending
                              ? palette.accent
                              : palette.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Descending',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: !_draftAscending
                                  ? palette.accent
                                  : palette.textPrimary,
                              fontSize: 13.5,
                              fontWeight: !_draftAscending
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
        SizedBox(height: widget.compact ? 10 : 12),
        SizedBox(
          height: widget.compact ? 36 : 42,
          child: FilledButton(
            key: const Key('sort_apply_button'),
            onPressed: _hasChanges
                ? () {
                    widget.onApply(_draftField, _draftAscending);
                    Navigator.of(context).pop();
                  }
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: Colors.white,
              disabledBackgroundColor: palette.surfaceHover,
              disabledForegroundColor:
                  palette.textSecondary.withValues(alpha: 0.55),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Apply',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
        ),
      ],
    );
  }
}

/// Mobile presentation: compact bottom sheet rising from the bottom.
Future<void> showSortBottomSheet<T>({
  required BuildContext context,
  required List<T> fields,
  required String Function(T field) labelBuilder,
  required T initialField,
  required bool initialAscending,
  required void Function(T field, bool ascending) onApply,
  T? instantSelectField,
}) {
  final palette = context.auraColors;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: SortMenuContent<T>(
          fields: fields,
          labelBuilder: labelBuilder,
          initialField: initialField,
          initialAscending: initialAscending,
          onApply: onApply,
          instantSelectField: instantSelectField,
        ),
      ),
    ),
  );
}

/// Desktop presentation: compact dropdown popover anchored directly underneath
/// the sort trigger button (`anchorKey`). Clicking anywhere outside dismisses
/// and discards unapplied draft changes.
Future<void> showAnchoredSortPopover<T>({
  required BuildContext context,
  required GlobalKey anchorKey,
  required List<T> fields,
  required String Function(T field) labelBuilder,
  required T initialField,
  required bool initialAscending,
  required void Function(T field, bool ascending) onApply,
}) {
  final palette = context.auraColors;
  final renderBox = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  final overlayBox = Overlay.of(context, rootOverlay: true)
      .context
      .findRenderObject() as RenderBox?;

  double left = 20.0;
  double top = 120.0;
  const double popoverWidth = 264.0;

  if (renderBox != null && overlayBox != null) {
    final pos = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    left = pos.dx.clamp(
      12.0,
      (overlayBox.size.width - popoverWidth - 12.0).clamp(12.0, double.infinity),
    );
    top = pos.dy + renderBox.size.height + 6.0;
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss sort menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, _) {
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: popoverWidth,
            child: Material(
              color: palette.surface,
              elevation: 10,
              shadowColor: Colors.black.withValues(alpha: 0.45),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: palette.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SortMenuContent<T>(
                  fields: fields,
                  labelBuilder: labelBuilder,
                  initialField: initialField,
                  initialAscending: initialAscending,
                  onApply: onApply,
                  compact: true,
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          alignment: Alignment.topLeft,
          child: child,
        ),
      );
    },
  );
}
