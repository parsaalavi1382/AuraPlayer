import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';
import '../sort_menu_panel.dart';
import 'resizable_table_header.dart';

/// Full-blue (`palette.accent`) top-left sort trigger button shared across
/// Albums, Artists, Genres, and Mobile Tracks tabs.
class LibrarySortTriggerButton extends StatelessWidget {
  final Key? triggerKey;
  final String label;
  final bool ascending;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;

  const LibrarySortTriggerButton({
    super.key,
    this.triggerKey,
    required this.label,
    required this.ascending,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return InkWell(
      key: triggerKey,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ascending
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              size: 16,
              color: palette.accent,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: palette.accent,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 2-state View Mode toggle button (`Icons.format_list_bulleted_rounded` when
/// in Grid view; `Icons.view_module_rounded` when in List view).
class LibraryViewModeToggleButton extends StatelessWidget {
  final Key? buttonKey;
  final bool isGrid;
  final VoidCallback onToggle;

  const LibraryViewModeToggleButton({
    super.key,
    this.buttonKey,
    required this.isGrid,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return IconButton(
      key: buttonKey,
      tooltip: isGrid ? 'Switch to List view' : 'Switch to Grid view',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(
        minWidth: 36,
        minHeight: 36,
        maxWidth: 36,
        maxHeight: 36,
      ),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        enabledMouseCursor: SystemMouseCursors.click,
      ),
      icon: Icon(
        isGrid
            ? Icons.format_list_bulleted_rounded
            : Icons.view_module_rounded,
        size: 21,
        color: palette.textSecondary,
      ),
      onPressed: onToggle,
    );
  }
}

/// Shared top control bar for Grid/List library tabs (Albums, Artists, Genres).
///
/// Keeps a fixed `44px` height and identical horizontal padding in both Grid
/// and List modes so the far-right View Mode toggle button stays at the exact
/// same screen coordinates when switching views.
class LibraryControlBar<T> extends StatelessWidget {
  final bool isDesktop;
  final bool isGrid;
  final GlobalKey sortAnchorKey;
  final List<T> sortFields;
  final String Function(T field) sortLabelBuilder;
  final T activeSortField;
  final bool sortAscending;
  final void Function(T field, bool ascending) onApplySort;
  final Key viewToggleKey;
  final VoidCallback onToggleViewMode;
  final List<ResizableTableColumn> desktopColumns;
  final void Function(int leftIndex, double deltaX) onResizeAdjacent;
  final VoidCallback? onResizeEnd;

  const LibraryControlBar({
    super.key,
    required this.isDesktop,
    required this.isGrid,
    required this.sortAnchorKey,
    required this.sortFields,
    required this.sortLabelBuilder,
    required this.activeSortField,
    required this.sortAscending,
    required this.onApplySort,
    required this.viewToggleKey,
    required this.onToggleViewMode,
    required this.desktopColumns,
    required this.onResizeAdjacent,
    this.onResizeEnd,
  });

  void _openSortMenu(BuildContext context) {
    if (isDesktop) {
      showAnchoredSortPopover<T>(
        context: context,
        anchorKey: sortAnchorKey,
        fields: sortFields,
        labelBuilder: sortLabelBuilder,
        initialField: activeSortField,
        initialAscending: sortAscending,
        onApply: onApplySort,
      );
    } else {
      showSortBottomSheet<T>(
        context: context,
        fields: sortFields,
        labelBuilder: sortLabelBuilder,
        initialField: activeSortField,
        initialAscending: sortAscending,
        onApply: onApplySort,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isDesktopList = isDesktop && !isGrid;

    final toggleButton = LibraryViewModeToggleButton(
      buttonKey: viewToggleKey,
      isGrid: isGrid,
      onToggle: onToggleViewMode,
    );

    return Container(
      height: 44,
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 20 : 16,
        0,
        isDesktop ? 16 : 12,
        0,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDesktopList ? palette.border : Colors.transparent,
          ),
        ),
      ),
      child: isDesktopList
          ? LayoutBuilder(
              builder: (context, constraints) {
                const toggleSlotW = 48.0;
                final tableAvailableWidth =
                    (constraints.maxWidth - toggleSlotW)
                        .clamp(0.0, double.infinity);
                return Row(
                  children: [
                    SizedBox(
                      width: tableAvailableWidth,
                      child: ClipRect(
                        child: ResizableTableHeaderRow(
                          columns: desktopColumns,
                          onResizeAdjacent: onResizeAdjacent,
                          onResizeEnd: onResizeEnd,
                        ),
                      ),
                    ),
                    SizedBox(
                      key: const Key('library_header_view_toggle_slot'),
                      width: toggleSlotW,
                      child: Center(child: toggleButton),
                    ),
                  ],
                );
              },
            )
          : Row(
              children: [
                LibrarySortTriggerButton(
                  triggerKey: sortAnchorKey,
                  label: sortLabelBuilder(activeSortField),
                  ascending: sortAscending,
                  onTap: () => _openSortMenu(context),
                ),
                const Spacer(),
                SizedBox(
                  key: const Key('library_header_view_toggle_slot'),
                  width: 48,
                  child: Center(child: toggleButton),
                ),
              ],
            ),
    );
  }
}
