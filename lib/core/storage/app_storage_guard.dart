import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/aura_theme.dart';

/// Universal, app-wide storage write/delete authorization guard.
///
/// On Android 11+ (API 30+), strictly requires `MANAGE_EXTERNAL_STORAGE`
/// ("All Files Access") before any file-modifying operation (embedded tags,
/// cover art, sidecar lyrics, track deletion, or enqueueing deferred writes).
class AppStorageGuard {
  AppStorageGuard._();

  static const MethodChannel _channel = MethodChannel('com.auraplayer/file_ops');

  /// Global navigator key wired to [MaterialApp.navigatorKey] so core services
  /// can present the All Files Access dialog without UI boilerplate.
  static final GlobalKey<NavigatorState> rootNavigatorKey =
      GlobalKey<NavigatorState>();

  /// Optional test hooks.
  static bool testForceAndroidMode = false;
  static Future<bool> Function()? hasAllFilesAccessOverride;
  static Future<bool> Function()? requestAllFilesAccessOverride;
  static Future<void> Function()? waitForResumeOverride;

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

  /// Strictly enforces All Files Access on Android 11+ before any file mutation:
  /// 1. If already granted, returns `true` immediately.
  /// 2. If not granted, shows a clear dialog with `Open Settings` and `Cancel`.
  /// 3. If `Open Settings` is tapped, opens Android settings, waits for
  ///    `AppLifecycleState.resumed`, and re-checks `hasAllFilesAccess()`.
  /// 4. If `Cancel` is tapped or permission remains ungranted, returns `false`
  ///    so the caller aborts cleanly (and re-triggers on the next attempt).
  static Future<bool> ensureFullAccess({BuildContext? context}) async {
    if (!Platform.isAndroid && !testForceAndroidMode) {
      return true;
    }
    if (await hasAllFilesAccess()) {
      return true;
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
            'All Files Access Required',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 17,
            ),
          ),
          content: Text(
            'All Files Access is required to edit metadata, manage lyrics, or delete tracks on this device. Grant permission once in Android Settings to enable full file management.',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              key: const Key('storage_guard_cancel_button'),
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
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
      return false;
    }

    final opened = await requestAllFilesAccess();
    if (!opened) {
      return false;
    }

    await _waitForNextAppResume();
    return hasAllFilesAccess();
  }

  /// Generic wrapper for file-mutating services across the app.
  static Future<T> runWithWriteAccess<T>({
    required Future<T> Function() action,
    required T Function() onDenied,
    BuildContext? context,
  }) async {
    final granted = await ensureFullAccess(context: context);
    if (!granted) return onDenied();
    return action();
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
