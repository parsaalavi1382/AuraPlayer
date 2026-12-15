import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/audio/aura_audio_handler.dart';
import 'core/database/app_database.dart';
import 'core/metadata/pending_tag_write_service.dart';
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

  // Trigger C (App Startup Fallback): flush any leftover pending tag writes
  // before library scanning or playback restoration begins.
  await PendingTagWriteService.flushAll(database);

  final initialSettings = await database.loadSettings();
  final initialPalette = AuraPalette.byKey(initialSettings.theme);
  final audioHandler = await AuraAudioHandler.initIfSupported(
    notificationColor: initialPalette.accent,
  );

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
  Future<AppExitResponse> didRequestAppExit() async {
    // Trigger B (App Exit / Window Close): release active player file handle
    // and flush any remaining deferred tag writes before process exit.
    try {
      final ctrl = ref.read(playbackControllerProvider);
      await ctrl.saveSessionNow();
      await ctrl.stop();
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await PendingTagWriteService.flushAll(ref.read(appDatabaseProvider));
    } catch (_) {}
    return AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(libraryProvider.notifier).onAppResumed();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      ref.read(playbackControllerProvider).saveSessionNow();
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        PendingTagWriteService.flushAll(ref.read(appDatabaseProvider));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeKey = ref.watch(libraryProvider.select((s) => s.settings.theme));
    final palette = AuraPalette.byKey(themeKey);
    final isLight = palette.brightness == Brightness.light;
    final themeData = buildAuraTheme(themeKey);

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
      statusBarBrightness: isLight ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness: isLight
          ? Brightness.dark
          : Brightness.light,
    );

    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setSystemUIOverlayStyle(overlayStyle);
    }
    ref.read(auraAudioHandlerProvider)?.updateNotificationColor(palette.accent);

    return MaterialApp(
      navigatorKey: AppStorageGuard.rootNavigatorKey,
      title: 'AuraPlayer',
      debugShowCheckedModeBanner: false,
      themeMode: isLight ? ThemeMode.light : ThemeMode.dark,
      theme: themeData,
      darkTheme: themeData,
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: const MainShell(),
      ),
    );
  }
}
