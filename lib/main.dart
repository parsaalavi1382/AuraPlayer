import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/audio/aura_audio_handler.dart';
import 'core/database/app_database.dart';
import 'core/permissions/folder_picker_service.dart';
import 'core/providers/app_providers.dart';
import 'ui/shell/main_shell.dart';
import 'ui/theme/aura_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    MediaKit.ensureInitialized();
  }

  final database = AppDatabase();
  await database.open();

  final audioHandler = await AuraAudioHandler.initIfSupported();

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        auraAudioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const AuraPlayerApp(),
    ),
  );

  // Request Android 13+ notification permission once the Activity is mounted
  // so foreground media notifications & lock-screen controls are never blocked.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    FolderPickerService.requestNotificationPermission();
  });
}

class AuraPlayerApp extends ConsumerWidget {
  const AuraPlayerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeKey =
        ref.watch(libraryProvider.select((s) => s.settings.theme));

    return MaterialApp(
      title: 'AuraPlayer',
      debugShowCheckedModeBanner: false,
      theme: buildAuraTheme(themeKey),
      home: const MainShell(),
    );
  }
}
