import 'package:material_ui/material_ui.dart';

import '../../../core/artist_splitter.dart';
import '../../theme/aura_theme.dart';

/// Inline chip input box for `Artist(s)`, `Album Artist(s)`, and `Genre(s)`.
///
/// - Only creates a new chip on **Enter** or tapping **`+`** (never auto-splits
///   on `,`, `&`, or `/` while typing).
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

  static final RegExp _splittablePattern = RegExp(
    r'[,&/;]|\bfeat\.?\b|\bft\.?\b',
    caseSensitive: false,
  );

  @override
  void dispose() {
    if (_ownsController) {
      _ctrl.dispose();
    }
    super.dispose();
  }

  void _addFromInput() {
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
    final next = List<String>.of(widget.chips)..removeAt(index);
    widget.onChanged(next);
  }

  void _splitChipAt(int index) {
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
                      _MetadataChipPill(
                        key: Key('${widget.fieldKeyPrefix}_chip_$i'),
                        label: widget.chips[i],
                        canSplit: _splittablePattern.hasMatch(widget.chips[i]),
                        onSplit: () => _splitChipAt(i),
                        onRemove: () => _removeAt(i),
                      ),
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
  final VoidCallback onSplit;
  final VoidCallback onRemove;

  const _MetadataChipPill({
    super.key,
    required this.label,
    required this.canSplit,
    required this.onSplit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 4, 4, 4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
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
