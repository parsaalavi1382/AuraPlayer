import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/aura_theme.dart';

/// Universal, app-wide storage write/delete authorization guard.
///
/// On Android 11+ (API 30+), coordinates optional `MANAGE_EXTERNAL_STORAGE`
/// ("All Files Access") so any file-modifying service (embedded tag writing,
/// sidecar lyrics, single/batch track deletion, future metadata/cover editors)
/// works seamlessly after a single one-time grant—while degrading gracefully
/// to per-file `MediaStore` or `app_docs` fallbacks if declined.
class AppStorageGuard {
  AppStorageGuard._();

  static const MethodChannel _channel = MethodChannel('com.auraplayer/file_ops');

  /// Global navigator key wired to [MaterialApp.navigatorKey] so core services
  /// can present the one-time storage dialog without requiring UI boilerplate.
  static final GlobalKey<NavigatorState> rootNavigatorKey =
      GlobalKey<NavigatorState>();

  static bool _fallbackChosenForSession = false;

  /// Optional test hooks.
  static bool testForceAndroidMode = false;
  static Future<bool> Function()? hasAllFilesAccessOverride;
  static Future<bool> Function()? requestAllFilesAccessOverride;
  static Future<void> Function()? waitForResumeOverride;

  /// Resets in-memory session state (useful in tests or after granting).
  static void resetSessionFallback() {
    _fallbackChosenForSession = false;
  }

  /// Returns `true` if the app currently holds full file write/delete access:
  /// - Android 11+: `Environment.isExternalStorageManager()`
  /// - Android 10 & below, Windows, macOS, Linux, iOS: always `true`
  static Future<bool> hasAllFilesAccess() async {
    if (hasAllFilesAccessOverride != null) {
      return hasAllFilesAccessOverride!();
    }
    if (!Platform.isAndroid && !testForceAndroidMode) {
      return true;
    }
    try {
      final granted = await _channel.invokeMethod<bool>('hasAllFilesAccess');
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's "All files access" system settings page for AuraPlayer.
  static Future<bool> requestAllFilesAccess() async {
    if (requestAllFilesAccessOverride != null) {
      return requestAllFilesAccessOverride!();
    }
    if (!Platform.isAndroid && !testForceAndroidMode) {
      return true;
    }
    try {
      final opened = await _channel.invokeMethod<bool>('requestAllFilesAccess');
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Ensures full storage access on Android 11+ before a file mutation:
  /// 1. If already granted, returns `true` immediately with zero prompts.
  /// 2. If not granted (first write/delete action in the session), shows one
  ///    generic explanation dialog with `Open Settings` and
  ///    `Use Single-File Fallback`.
  /// 3. If `Open Settings` is selected, opens Android settings, waits for
  ///    `AppLifecycleState.resumed`, and re-checks `hasAllFilesAccess()`.
  /// 4. If declined or still ungranted, returns `false` so callers degrade
  ///    cleanly to `MediaStore` / `app_docs` fallbacks.
  static Future<bool> ensureFullAccess({
    BuildContext? context,
    bool forcePrompt = false,
  }) async {
    if (!Platform.isAndroid && !testForceAndroidMode) {
      return true;
    }
    if (await hasAllFilesAccess()) {
      _fallbackChosenForSession = false;
      return true;
    }
    if (_fallbackChosenForSession && !forcePrompt) {
      return false;
    }

    final ctx = context ?? rootNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      return false;
    }

    final openSettings = await showDialog<bool>(
      context: ctx,
      useRootNavigator: true,
      builder: (dialogCtx) {
        final palette = dialogCtx.auraColors;
        return AlertDialog(
          backgroundColor: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border),
          ),
          title: Text(
            'All Files Access',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 17,
            ),
          ),
          content: Text(
            'Grant All Files Access once so AuraPlayer can edit tags, manage lyrics, and delete audio files across your device without repeated prompts.',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              key: const Key('storage_guard_fallback_button'),
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Use Single-File Fallback'),
            ),
            FilledButton(
              key: const Key('storage_guard_open_settings_button'),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Open Settings'),
            ),
          ],
        );
      },
    );

    if (openSettings != true) {
      _fallbackChosenForSession = true;
      return false;
    }

    final opened = await requestAllFilesAccess();
    if (!opened) {
      return false;
    }

    await _waitForNextAppResume();
    final granted = await hasAllFilesAccess();
    if (granted) {
      _fallbackChosenForSession = false;
    }
    return granted;
  }

  /// Generic wrapper for any file-mutating service across the app.
  static Future<T> runWithWriteAccess<T>({
    required Future<T> Function(bool hasFullAccess) action,
    BuildContext? context,
  }) async {
    final granted = await ensureFullAccess(context: context);
    return action(granted);
  }

  static Future<void> _waitForNextAppResume() async {
    if (waitForResumeOverride != null) {
      await waitForResumeOverride!();
      return;
    }
    final completer = Completer<void>();
    final observer = _ResumeLifecycleObserver(() {
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    WidgetsBinding.instance.addObserver(observer);
    try {
      await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () {},
      );
    } finally {
      WidgetsBinding.instance.removeObserver(observer);
    }
  }
}

class _ResumeLifecycleObserver with WidgetsBindingObserver {
  final VoidCallback onResumed;
  bool _sawPause = false;

  _ResumeLifecycleObserver(this.onResumed);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _sawPause = true;
    } else if (state == AppLifecycleState.resumed && _sawPause) {
      onResumed();
    }
  }
}
