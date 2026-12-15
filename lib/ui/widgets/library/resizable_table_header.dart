import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Pure bidirectional adjacent-pair resize calculation.
///
/// Dragging the divider between column [leftIndex] and [leftIndex] + 1 strictly
/// trades width between those two adjacent columns while keeping their sum
/// constant and clamping against BOTH `minWidths` and `maxWidths` so no other
/// column ever shifts or overflows.
///
/// Returns `null` when `actualDelta == 0` (already at a clamp boundary).
List<double>? computeBidirectionalAdjacentResize({
  required List<double> currentWidths,
  required List<double> minWidths,
  required List<double> maxWidths,
  required int leftIndex,
  required double deltaX,
}) {
  if (leftIndex < 0 || leftIndex + 1 >= currentWidths.length) return null;

  final leftW = currentWidths[leftIndex];
  final rightW = currentWidths[leftIndex + 1];

  final minDeltaL = minWidths[leftIndex] - leftW;
  final maxDeltaL = maxWidths[leftIndex] - leftW;
  final minDeltaR = rightW - maxWidths[leftIndex + 1];
  final maxDeltaR = rightW - minWidths[leftIndex + 1];

  final minDelta = minDeltaL > minDeltaR ? minDeltaL : minDeltaR;
  final maxDelta = maxDeltaL < maxDeltaR ? maxDeltaL : maxDeltaR;
  if (minDelta > maxDelta) return null;

  final actualDelta = deltaX.clamp(minDelta, maxDelta);
  if (actualDelta == 0.0) return null;

  final next = List<double>.of(currentWidths);
  next[leftIndex] = leftW + actualDelta;
  next[leftIndex + 1] = rightW - actualDelta;
  return next;
}

/// Column definition for [ResizableTableHeaderRow].
class ResizableTableColumn {
  final Key? headerKey;
  final Key? dividerKey;
  final String label;
  final double width;
  final bool isActive;
  final bool ascending;
  final VoidCallback onTap;
  final MainAxisAlignment alignment;

  const ResizableTableColumn({
    this.headerKey,
    this.dividerKey,
    required this.label,
    required this.width,
    required this.isActive,
    required this.ascending,
    required this.onTap,
    this.alignment = MainAxisAlignment.start,
  });
}

/// Shared Title-Case sortable column header with a left-side Material sort
/// arrow (`Icons.arrow_upward_rounded` / `Icons.arrow_downward_rounded`) and
/// `Flexible` ellipsis protection.
class LibraryTableSortHeader extends StatefulWidget {
  final String label;
  final bool isActive;
  final bool ascending;
  final VoidCallback onTap;
  final MainAxisAlignment alignment;

  const LibraryTableSortHeader({
    super.key,
    required this.label,
    required this.isActive,
    required this.ascending,
    required this.onTap,
    this.alignment = MainAxisAlignment.start,
  });

  @override
  State<LibraryTableSortHeader> createState() => _LibraryTableSortHeaderState();
}

class _LibraryTableSortHeaderState extends State<LibraryTableSortHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final textColor = widget.isActive
        ? palette.accent
        : (_hovered ? palette.textPrimary : palette.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: widget.alignment,
            children: [
              if (widget.isActive) ...[
                Icon(
                  widget.ascending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 13,
                  color: palette.accent,
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: widget.alignment == MainAxisAlignment.center
                      ? TextAlign.center
                      : TextAlign.start,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draggable vertical column divider handle (`12px` hit target) between
/// desktop library table headers.
class LibraryColumnResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDragDelta;
  final VoidCallback? onDragEnd;

  const LibraryColumnResizeDivider({
    super.key,
    required this.onDragDelta,
    this.onDragEnd,
  });

  @override
  State<LibraryColumnResizeDivider> createState() =>
      _LibraryColumnResizeDividerState();
}

class _LibraryColumnResizeDividerState
    extends State<LibraryColumnResizeDivider> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: (details) =>
            widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onDragEnd?.call();
        },
        onHorizontalDragCancel: () {
          setState(() => _dragging = false);
          widget.onDragEnd?.call();
        },
        child: SizedBox(
          width: 12,
          height: 20,
          child: Center(
            child: Container(
              width: (_hovered || _dragging) ? 2 : 1,
              height: 14,
              color: (_hovered || _dragging) ? palette.accent : palette.border,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared Desktop sortable & resizable table header row with optional trailing
/// widget (e.g., Grid/List view toggle or action spacer).
class ResizableTableHeaderRow extends StatelessWidget {
  final List<ResizableTableColumn> columns;
  final void Function(int leftIndex, double deltaX) onResizeAdjacent;
  final VoidCallback? onResizeEnd;
  final Widget? trailing;

  const ResizableTableHeaderRow({
    super.key,
    required this.columns,
    required this.onResizeAdjacent,
    this.onResizeEnd,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < columns.length; i++) ...[
          if (i > 0)
            LibraryColumnResizeDivider(
              key: columns[i - 1].dividerKey,
              onDragDelta: (dx) => onResizeAdjacent(i - 1, dx),
              onDragEnd: onResizeEnd,
            ),
          SizedBox(
            width: columns[i].width,
            child: LibraryTableSortHeader(
              key: columns[i].headerKey,
              label: columns[i].label,
              isActive: columns[i].isActive,
              ascending: columns[i].ascending,
              onTap: columns[i].onTap,
              alignment: columns[i].alignment,
            ),
          ),
        ],
        ?trailing,
      ],
    );
  }
}

/// Formats total collection duration in seconds as `H:MM:SS` or `MM:SS`.
String formatCollectionDuration(double totalSeconds) {
  final secs = totalSeconds.round().clamp(0, 86400 * 10);
  final h = secs ~/ 3600;
  final m = (secs % 3600) ~/ 60;
  final s = secs % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Computes effective `(primaryW, middleW, durationW)` widths for 3-column
/// Desktop collection tables (`Albums`, `Artists`, `Genres`) aligned with the
/// 48px trailing View Mode toggle button.
({double primaryW, double middleW, double durationW})
    computeThreeColumnCollectionWidths({
  required double maxWidth,
  required double desiredMiddleW,
  required double desiredDurationW,
}) {
  const leftPad = 20.0;
  const rightPad = 16.0;
  const toggleSlotW = 48.0;
  const dividerW = 12.0;
  final rawUsableW = maxWidth - leftPad - rightPad - toggleSlotW - dividerW * 2;
  final usableW = rawUsableW > 0 ? rawUsableW : 0.0;

  final maxSideW = (usableW - 140.0).clamp(0.0, usableW);
  final minDur = maxSideW >= 64.0 ? 64.0 : 0.0;
  final minMid = maxSideW >= 152.0 ? 88.0 : 0.0;
  final effMiddleW = desiredMiddleW.clamp(
    minMid,
    (maxSideW - minDur).clamp(minMid, maxSideW),
  );
  final effDurW = desiredDurationW.clamp(
    minDur,
    (maxSideW - effMiddleW).clamp(minDur, maxSideW),
  );
  final primaryW = (usableW - effMiddleW - effDurW).clamp(0.0, usableW);
  return (primaryW: primaryW, middleW: effMiddleW, durationW: effDurW);
}
