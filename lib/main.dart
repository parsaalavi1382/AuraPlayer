import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/audio/aura_audio_handler.dart';
import 'core/database/app_database.dart';
import 'core/permissions/folder_picker_service.dart';
import 'core/providers/app_providers.dart';
import 'core/storage/app_storage_guard.dart';
import 'ui/shell/main_shell.dart';
import 'ui/theme/aura_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }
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

class AuraPlayerApp extends ConsumerStatefulWidget {
  const AuraPlayerApp({super.key});

  @override
  ConsumerState<AuraPlayerApp> createState() => _AuraPlayerAppState();
}

class _AuraPlayerAppState extends ConsumerState<AuraPlayerApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(libraryProvider.notifier).onAppResumed();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      ref.read(playbackControllerProvider).saveSessionNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeKey = ref.watch(libraryProvider.select((s) => s.settings.theme));

    return MaterialApp(
      navigatorKey: AppStorageGuard.rootNavigatorKey,
      title: 'AuraPlayer',
      debugShowCheckedModeBanner: false,
      theme: buildAuraTheme(themeKey),
      home: const MainShell(),
    );
  }
}
