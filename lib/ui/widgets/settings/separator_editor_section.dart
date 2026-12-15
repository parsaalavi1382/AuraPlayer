import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// Reusable separator chip editor section used for both Multi-Artist and
/// Multi-Genre settings, preserving all widget keys, tooltips, and Save/Reset
/// draft semantics.
class SeparatorEditorSection extends StatelessWidget {
  final String headerTitle;
  final String description;
  final double descriptionTopSpacing;
  final List<String> separators;
  final List<String> disabledSeparators;
  final bool enabled;
  final bool dirty;
  final bool isScanning;
  final Key Function(String sep)? chipKeyBuilder;
  final Key addButtonKey;
  final String addTooltip;
  final Key saveButtonKey;
  final Key resetButtonKey;
  final ValueChanged<String> onToggleSeparator;
  final ValueChanged<String> onDeleteSeparator;
  final VoidCallback onAddPressed;
  final VoidCallback onSavePressed;
  final VoidCallback onResetPressed;

  const SeparatorEditorSection({
    super.key,
    required this.headerTitle,
    required this.description,
    this.descriptionTopSpacing = 6,
    required this.separators,
    required this.disabledSeparators,
    this.enabled = true,
    required this.dirty,
    required this.isScanning,
    this.chipKeyBuilder,
    required this.addButtonKey,
    required this.addTooltip,
    required this.saveButtonKey,
    required this.resetButtonKey,
    required this.onToggleSeparator,
    required this.onDeleteSeparator,
    required this.onAddPressed,
    required this.onSavePressed,
    required this.onResetPressed,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          headerTitle,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        SizedBox(height: descriptionTopSpacing),
        Text(
          description,
          style: TextStyle(color: palette.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...separators.map((sep) {
              final isSelected = !disabledSeparators.contains(sep);
              final canDelete = separators.length > 1;
              return InputChip(
                key: chipKeyBuilder?.call(sep),
                label: Text(sep),
                selected: isSelected,
                onSelected: enabled ? (_) => onToggleSeparator(sep) : null,
                deleteIcon: const Icon(Icons.close_rounded, size: 16),
                deleteButtonTooltipMessage: canDelete
                    ? 'Remove separator'
                    : 'At least one separator is required',
                onDeleted: (canDelete && enabled)
                    ? () => onDeleteSeparator(sep)
                    : null,
              );
            }),
            ActionChip(
              key: addButtonKey,
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add'),
              tooltip: addTooltip,
              onPressed: enabled ? onAddPressed : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              key: saveButtonKey,
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: (!dirty || isScanning) ? null : onSavePressed,
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: resetButtonKey,
              onPressed: isScanning ? null : onResetPressed,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Prompts the user to enter a new artist or genre separator token.
Future<String?> showAddSeparatorDialog(
  BuildContext context, {
  required String title,
  required String hintText,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _AddSeparatorDialog(
      title: title,
      hintText: hintText,
    ),
  );
}

class _AddSeparatorDialog extends StatefulWidget {
  final String title;
  final String hintText;

  const _AddSeparatorDialog({
    required this.title,
    required this.hintText,
  });

  @override
  State<_AddSeparatorDialog> createState() => _AddSeparatorDialogState();
}

class _AddSeparatorDialogState extends State<_AddSeparatorDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.hintText,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
