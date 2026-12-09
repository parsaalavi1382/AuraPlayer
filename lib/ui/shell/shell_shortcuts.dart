import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Intent dispatched when the user presses Escape inside the application shell.
class ShellDismissIntent extends Intent {
  const ShellDismissIntent();
}

/// Manages global hardware keyboard shortcuts for `MainShell` (e.g., pressing
/// Escape to clear active multi-select or pop the active detail route).
class ShellHardwareKeyController {
  final bool Function() onEscapePressed;
  bool _attached = false;

  ShellHardwareKeyController({required this.onEscapePressed});

  void attach() {
    if (_attached) return;
    _attached = true;
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  void dispose() {
    if (!_attached) return;
    _attached = false;
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      return onEscapePressed();
    }
    return false;
  }
}

/// Reusable shortcut wrapper that invokes [onEscape] when Escape is pressed
/// within its focused subtree (used by the Desktop top search bar).
class ShellEscapeShortcut extends StatelessWidget {
  final VoidCallback onEscape;
  final Widget child;

  const ShellEscapeShortcut({
    super.key,
    required this.onEscape,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): onEscape,
      },
      child: child,
    );
  }
}
