import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';

/// Platform-safe directory picker, audio storage, and Android notification
/// permission helper.
///
/// Pure service inside `lib/core/` with zero Flutter widget dependencies.
class FolderPickerService {
  static bool _notificationPermissionChecked = false;

  /// Requests runtime audio/media read permissions on Android & iOS.
  /// Desktop platforms (`Windows`, `macOS`, `Linux`) grant user-picked
  /// directory access via the native file dialog directly.
  static Future<bool> requestAudioPermissions() async {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return true;
    }

    if (Platform.isAndroid) {
      try {
        final audioStatus = await Permission.audio.request();
        if (audioStatus.isGranted || audioStatus.isLimited) {
          return true;
        }
        final storageStatus = await Permission.storage.request();
        return storageStatus.isGranted || storageStatus.isLimited;
      } catch (_) {
        return true;
      }
    }

    if (Platform.isIOS) {
      try {
        final status = await Permission.mediaLibrary.request();
        return status.isGranted || status.isLimited;
      } catch (_) {
        return true;
      }
    }

    return true;
  }

  /// Checks (without prompting) whether audio/storage permissions are currently
  /// granted on Android & iOS.
  static Future<bool> hasAudioPermissions() async {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return true;
    }

    if (Platform.isAndroid) {
      try {
        final audio = await Permission.audio.status;
        if (audio.isGranted || audio.isLimited) return true;
        final storage = await Permission.storage.status;
        if (storage.isGranted || storage.isLimited) return true;
        final manage = await Permission.manageExternalStorage.status;
        return manage.isGranted;
      } catch (_) {
        return true;
      }
    }

    if (Platform.isIOS) {
      // User-picked folders via Files / UIDocumentPickerViewController do not
      // require Apple Music (`Permission.mediaLibrary`) access.
      return true;
    }

    return true;
  }

  /// Requests `POST_NOTIFICATIONS` on Android 13+ (API 33+, including HyperOS /
  /// MIUI) so foreground media notifications and lock-screen controls are never
  /// suppressed by the OS.
  ///
  /// Safe no-op on iOS, Windows, macOS, and Linux.
  static Future<bool> requestNotificationPermission({
    bool forcePrompt = false,
  }) async {
    if (!Platform.isAndroid) return true;
    if (_notificationPermissionChecked && !forcePrompt) return true;

    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited) {
        _notificationPermissionChecked = true;
        return true;
      }
      if (status.isPermanentlyDenied) {
        _notificationPermissionChecked = true;
        return false;
      }
      final requested = await Permission.notification.request();
      _notificationPermissionChecked = true;
      return requested.isGranted || requested.isLimited;
    } catch (_) {
      return true;
    }
  }

  /// Opens the native OS directory chooser and resolves a readable local path
  /// across Android, iOS, Windows, macOS, and Linux.
  static Future<String?> pickMusicDirectory() async {
    await requestAudioPermissions();

    if (Platform.isMacOS) {
      try {
        await FilePicker.skipEntitlementsChecks();
      } catch (_) {}
    }

    Uri? uri;
    try {
      uri = await FilePicker.pickDirectory(
        dialogTitle: 'Select Music Folder',
      );
    } catch (_) {
      return null;
    }
    if (uri == null) return null;

    if (uri.scheme == 'file') {
      final resolved = uri.toFilePath(windows: Platform.isWindows);
      return resolved.isNotEmpty ? p.normalize(resolved) : null;
    }

    // Android Storage Access Framework `content://` tree URI conversion for
    // primary shared storage (`primary:Music` -> `/storage/emulated/0/Music`)
    // and removable SD cards (`XXXX-XXXX:Music` -> `/storage/XXXX-XXXX/Music`).
    if (uri.scheme == 'content') {
      final decoded = Uri.decodeFull(uri.toString());
      final primaryMatch = RegExp(r'primary:([^\?&#]+)').firstMatch(decoded);
      if (primaryMatch != null) {
        final relative = primaryMatch.group(1) ?? '';
        return '/storage/emulated/0/$relative';
      }
      final sdMatch = RegExp(
        r'tree/([A-Za-z0-9_-]+):([^\?&#]*)',
      ).firstMatch(decoded);
      if (sdMatch != null) {
        final volumeId = sdMatch.group(1) ?? '';
        final relative = sdMatch.group(2) ?? '';
        if (volumeId.isNotEmpty) {
          return relative.isEmpty
              ? '/storage/$volumeId'
              : '/storage/$volumeId/$relative';
        }
      }
    }

    // Handle iOS/macOS/Linux raw file paths cleanly.
    final decodedPath = Uri.decodeFull(uri.path);
    return decodedPath.isNotEmpty ? p.normalize(decodedPath) : null;
  }
}
