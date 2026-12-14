import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/artist_splitter.dart';
import '../../theme/aura_theme.dart';

class _ChipDragPayload {
  final Object owner;
  final int index;

  const _ChipDragPayload({required this.owner, required this.index});
}

/// Inline chip input box for `Artist(s)`, `Album Artist(s)`, and `Genre(s)`.
///
/// - Creates a new chip only on **Enter** or tapping **`+`** (never auto-splits
///   on `,`, `&`, or `/` while typing).
/// - Supports **drag-and-drop reordering** across wrapped multi-line layouts
///   (mouse drag on Desktop, long-press drag on Mobile) with drop-target
///   highlight feedback.
/// - Supports **inline editing** by tapping any chip label (Enter / focus loss
///   commits in-place, Escape cancels, empty removes, duplicate merges).
/// - Displays a subtle one-tap **`Split`** action on any chip containing `,`,
///   `&`, `/`, `;`, or `feat.` so the user can manually split it if desired.
class MetadataChipInput extends StatefulWidget {
  final String label;
  final String hintText;
  final List<String> chips;
  final ValueChanged<List<String>> onChanged;
  final TextEditingController? inputController;
  final String fieldKeyPrefix;

  const MetadataChipInput({
    super.key,
    required this.label,
    required this.hintText,
    required this.chips,
    required this.onChanged,
    this.inputController,
    required this.fieldKeyPrefix,
  });

  @override
  State<MetadataChipInput> createState() => _MetadataChipInputState();
}

class _MetadataChipInputState extends State<MetadataChipInput> {
  late final TextEditingController _ctrl =
      widget.inputController ?? TextEditingController();
  late final bool _ownsController = widget.inputController == null;

  final TextEditingController _editCtrl = TextEditingController();
  final FocusNode _editFocus = FocusNode();
  int? _editingIndex;
  bool _cancellingEdit = false;

  static final RegExp _splittablePattern = RegExp(
    r'[,&/;]|\bfeat\.?\b|\bft\.?\b',
    caseSensitive: false,
  );

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  void initState() {
    super.initState();
    _editFocus.addListener(_onEditFocusChanged);
  }

  @override
  void dispose() {
    _editFocus.removeListener(_onEditFocusChanged);
    _editFocus.dispose();
    _editCtrl.dispose();
    if (_ownsController) {
      _ctrl.dispose();
    }
    super.dispose();
  }

  void _onEditFocusChanged() {
    if (!_editFocus.hasFocus && _editingIndex != null && !_cancellingEdit) {
      _commitInlineEdit();
    }
  }

  void _startInlineEdit(int index) {
    if (_editingIndex != null && _editingIndex != index) {
      _commitInlineEdit();
    }
    if (index < 0 || index >= widget.chips.length) return;
    final current = widget.chips[index];
    _cancellingEdit = false;
    _editCtrl.text = current;
    _editCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: current.length,
    );
    setState(() => _editingIndex = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingIndex == index) {
        _editFocus.requestFocus();
      }
    });
  }

  void _cancelInlineEdit() {
    if (_editingIndex == null) return;
    _cancellingEdit = true;
    setState(() => _editingIndex = null);
    _editFocus.unfocus();
    _cancellingEdit = false;
  }

  void _commitInlineEdit() {
    final idx = _editingIndex;
    if (idx == null || idx < 0 || idx >= widget.chips.length) {
      if (_editingIndex != null) setState(() => _editingIndex = null);
      return;
    }

    final trimmed = _editCtrl.text.trim();
    final next = List<String>.of(widget.chips);

    if (trimmed.isEmpty) {
      next.removeAt(idx);
    } else {
      final duplicateIdx = next.indexWhere(
        (c) => c.toLowerCase() == trimmed.toLowerCase(),
      );
      if (duplicateIdx >= 0 && duplicateIdx != idx) {
        // Merge cleanly by removing the edited duplicate.
        next.removeAt(idx);
      } else {
        next[idx] = trimmed;
      }
    }

    setState(() => _editingIndex = null);
    widget.onChanged(next);
  }

  void _addFromInput() {
    if (_editingIndex != null) _commitInlineEdit();
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) return;
    final exists = widget.chips.any(
      (c) => c.toLowerCase() == trimmed.toLowerCase(),
    );
    _ctrl.clear();
    if (exists) return;
    widget.onChanged([...widget.chips, trimmed]);
  }

  void _removeAt(int index) {
    if (_editingIndex == index) {
      _cancelInlineEdit();
    } else if (_editingIndex != null && _editingIndex! > index) {
      _editingIndex = _editingIndex! - 1;
    }
    final next = List<String>.of(widget.chips)..removeAt(index);
    widget.onChanged(next);
  }

  void _reorderChip(int fromIndex, int toIndex) {
    if (fromIndex == toIndex ||
        fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= widget.chips.length ||
        toIndex >= widget.chips.length) {
      return;
    }
    if (_editingIndex != null) _commitInlineEdit();
    final next = List<String>.of(widget.chips);
    final moved = next.removeAt(fromIndex);
    next.insert(toIndex, moved);
    widget.onChanged(next);
  }

  void _splitChipAt(int index) {
    if (_editingIndex != null) _commitInlineEdit();
    final raw = widget.chips[index];
    final parts = splitArtists(
      raw,
      const [';', ',', '&', '/', 'feat.', 'ft.'],
      userEdited: false,
    ).where((p) => p != 'Unknown Artist' && p.trim().isNotEmpty).toList();
    if (parts.length <= 1) return;

    final next = <String>[];
    final seen = <String>{};
    for (var i = 0; i < widget.chips.length; i++) {
      final items = i == index ? parts : [widget.chips[i]];
      for (final item in items) {
        if (seen.add(item.toLowerCase())) {
          next.add(item);
        }
      }
    }
    widget.onChanged(next);
  }

  Widget _buildInlineEditorChip(AuraPalette palette, int index) {
    return Container(
      key: Key('${widget.fieldKeyPrefix}_chip_edit_$index'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.accent, width: 1.4),
      ),
      child: IntrinsicWidth(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 68, maxWidth: 240),
          child: Focus(
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                _cancelInlineEdit();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              key: Key('${widget.fieldKeyPrefix}_chip_edit_field_$index'),
              controller: _editCtrl,
              focusNode: _editFocus,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _commitInlineEdit(),
              onTapOutside: (_) {
                if (_editingIndex == index && !_cancellingEdit) {
                  _commitInlineEdit();
                }
              },
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReorderableChip(AuraPalette palette, int index) {
    final label = widget.chips[index];
    final canSplit = _splittablePattern.hasMatch(label);

    return DragTarget<_ChipDragPayload>(
      key: Key('${widget.fieldKeyPrefix}_chip_target_$index'),
      onWillAcceptWithDetails: (details) =>
          details.data.owner == this && details.data.index != index,
      onAcceptWithDetails: (details) =>
          _reorderChip(details.data.index, index),
      builder: (context, candidateData, _) {
        final isDropHover = candidateData.isNotEmpty;
        final pill = _MetadataChipPill(
          key: Key('${widget.fieldKeyPrefix}_chip_$index'),
          label: label,
          canSplit: canSplit,
          isDropTarget: isDropHover,
          onTapLabel: () => _startInlineEdit(index),
          onSplit: () => _splitChipAt(index),
          onRemove: () => _removeAt(index),
        );

        final payload = _ChipDragPayload(owner: this, index: index);
        final feedback = Material(
          color: Colors.transparent,
          elevation: 6,
          borderRadius: BorderRadius.circular(16),
          child: Opacity(
            opacity: 0.92,
            child: _MetadataChipPill(
              label: label,
              canSplit: false,
              isDropTarget: true,
              onTapLabel: () {},
              onSplit: () {},
              onRemove: () {},
            ),
          ),
        );
        final childWhenDragging = Opacity(opacity: 0.35, child: pill);

        if (_isDesktop) {
          return Draggable<_ChipDragPayload>(
            data: payload,
            feedback: feedback,
            childWhenDragging: childWhenDragging,
            child: pill,
          );
        }
        return LongPressDraggable<_ChipDragPayload>(
          data: payload,
          delay: const Duration(milliseconds: 220),
          feedback: feedback,
          childWhenDragging: childWhenDragging,
          child: pill,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          decoration: BoxDecoration(
            color: palette.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.chips.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < widget.chips.length; i++)
                      if (_editingIndex == i)
                        _buildInlineEditorChip(palette, i)
                      else
                        _buildReorderableChip(palette, i),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: Key('${widget.fieldKeyPrefix}_input'),
                      controller: _ctrl,
                      onSubmitted: (_) => _addFromInput(),
                      textInputAction: TextInputAction.done,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          color: palette.textSecondary.withValues(alpha: 0.65),
                          fontSize: 12.5,
                        ),
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('${widget.fieldKeyPrefix}_add_button'),
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints.tightFor(width: 30, height: 30),
                    tooltip: 'Add ${widget.label}',
                    icon: Icon(
                      Icons.add_rounded,
                      size: 19,
                      color: palette.accent,
                    ),
                    onPressed: _addFromInput,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetadataChipPill extends StatelessWidget {
  final String label;
  final bool canSplit;
  final bool isDropTarget;
  final VoidCallback onTapLabel;
  final VoidCallback onSplit;
  final VoidCallback onRemove;

  const _MetadataChipPill({
    super.key,
    required this.label,
    required this.canSplit,
    required this.isDropTarget,
    required this.onTapLabel,
    required this.onSplit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.fromLTRB(9, 4, 4, 4),
      decoration: BoxDecoration(
        color: isDropTarget
            ? palette.accent.withValues(alpha: 0.16)
            : palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDropTarget ? palette.accent : palette.border,
          width: isDropTarget ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTapLabel,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
          if (canSplit) ...[
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onSplit,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Split',
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 2),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onRemove,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: palette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
