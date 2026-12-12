import 'package:material_ui/material_ui.dart';

/// Shared multi-select interaction lock matching `TracksView`:
/// when [locked] is `true`, blocks all pointer interactions and dims the
/// subtree (`lockedOpacity`, default `0.45`) so only track rows remain
/// interactive for toggling selection.
class MultiSelectInteractionLock extends StatelessWidget {
  final bool locked;
  final double lockedOpacity;
  final Widget child;

  const MultiSelectInteractionLock({
    super.key,
    required this.locked,
    this.lockedOpacity = 0.45,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: locked,
      child: Opacity(
        opacity: locked ? lockedOpacity : 1.0,
        child: child,
      ),
    );
  }
}
