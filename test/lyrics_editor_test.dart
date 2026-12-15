import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/lyrics/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/lyrics_storage_service.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/core/storage/app_storage_guard.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/lyrics/lyrics_editor_modal.dart';
import 'package:auraplayer/ui/widgets/player_bars.dart';
import 'package:auraplayer/ui/widgets/side_panel.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('LyricsStorageService (Resilient Multi-Format Storage)', () {
    late Directory tempRoot;
    late Directory fallbackRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_lyrics_test_');
      fallbackRoot = Directory(p.join(tempRoot.path, 'app_docs'));
      await fallbackRoot.create(recursive: true);
      LyricsStorageService.fallbackRootOverride = () async => fallbackRoot;
    });

    tearDown(() async {
      LyricsStorageService.fallbackRootOverride = null;
      LyricsStorageService.embeddedTagWriterOverride = null;
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('writes primary sidecar, falls back to app storage when primary is unwritable, and resolves priority', () async {
      final trackPath = p.join(tempRoot.path, 'song.flac');
      await File(trackPath).writeAsBytes(const [0, 1, 2]);

      // Save LRC to primary next to audio file
      final lrcRes = await LyricsStorageService.writeSidecarLyrics(
        trackPath,
        LyricsFormat.lrc,
        '[00:01.00] Hello primary',
      );
      expect(lrcRes.success, isTrue);
      expect(lrcRes.usedFallback, isFalse);
      expect(await File(p.join(tempRoot.path, 'song.lrc')).exists(), isTrue);

      final parsedPrimary = await loadLyricsForTrack(trackPath);
      expect(parsedPrimary.source, 'lrc');
      expect(parsedPrimary.lines.first.text, 'Hello primary');

      // Unwritable primary directory -> seamlessly falls back to app_docs/lyrics/<sha1>.txt
      final blockedTrack = p.join(
        tempRoot.path,
        'nonexistent_dir_xyz',
        'blocked.mp3',
      );
      final fbRes = await LyricsStorageService.writeSidecarLyrics(
        blockedTrack,
        LyricsFormat.txt,
        'Fallback plain line',
      );
      expect(fbRes.success, isTrue);
      expect(fbRes.usedFallback, isTrue);

      final parsedFb = await loadLyricsForTrack(blockedTrack);
      expect(parsedFb.source, 'txt');
      expect(parsedFb.isSynced, isFalse);
      expect(parsedFb.lines.first.text, 'Fallback plain line');

      // Delete removes fallback cleanly
      final delRes = await LyricsStorageService.deleteSidecarLyrics(
        blockedTrack,
        LyricsFormat.txt,
      );
      expect(delRes.success, isTrue);
      expect((await loadLyricsForTrack(blockedTrack)).isEmpty, isTrue);
    });

    test('writeEmbeddedLyrics guards unsupported containers and detects/validates formats', () async {
      final wavPath = p.join(tempRoot.path, 'master.wav');
      await File(wavPath).writeAsBytes(const [0, 1]);

      final wavRes = await LyricsStorageService.writeEmbeddedLyrics(
        wavPath,
        '[00:01.00] Line',
      );
      expect(wavRes.success, isFalse);
      expect(wavRes.embeddedUnavailable, isTrue);

      expect(
        LyricsStorageService.detectFormat('[00:10.00] Line').badgeLabel,
        'Line-Synced LRC',
      );
      expect(
        LyricsStorageService.detectFormat(
          '[00:10.00] <00:10.00>Hello <00:10.50>world',
        ).badgeLabel,
        'Apple-Style / Enhanced LRC',
      );
      expect(
        LyricsStorageService.detectFormat(
          '[00:10.00] v1: Lead vocal [bg: Echo]',
        ).badgeLabel,
        'Apple-Style / Enhanced LRC',
      );
      expect(
        LyricsStorageService.detectFormat('<tt><body><p>Hi</p></body></tt>')
            .badgeLabel,
        'Word-Synced TTML',
      );
      expect(
        LyricsStorageService.detectFormat('{"lines": []}').badgeLabel,
        'JSON Lyrics',
      );
      expect(
        LyricsStorageService.detectFormat('Just plain lines').badgeLabel,
        'Plain Text (Unsynced)',
      );
      expect(
        LyricsStorageService.detectFormat(
          '[02:10.00] Late line\n[01:05.00] Earlier line',
        ).hasOutOfOrderTimestamps,
        isTrue,
      );
      expect(
        LyricsStorageService.detectFormat(
          '[01:05.00] First\n[02:10.00] Second',
        ).hasOutOfOrderTimestamps,
        isFalse,
      );

      expect(
        LyricsStorageService.validateBeforeSave(
          LyricsFormat.ttml,
          '<tt><unclosed>',
        ),
        isNotNull,
      );
      expect(
        LyricsStorageService.validateBeforeSave(LyricsFormat.json, '{bad json'),
        isNotNull,
      );
      expect(
        LyricsStorageService.validateBeforeSave(
          LyricsFormat.lrc,
          'Plain text allowed in LRC',
        ),
        isNull,
      );
    });

    test(
      'per-track preferredSource overrides default priority and falls back cleanly when deleted',
      () async {
        final trackPath = p.join(tempRoot.path, 'override.mp3');
        await File(trackPath).writeAsBytes(const [0, 1, 2]);

        await LyricsStorageService.writeSidecarLyrics(
          trackPath,
          LyricsFormat.lrc,
          '[00:01.00] LRC line',
        );
        await LyricsStorageService.writeSidecarLyrics(
          trackPath,
          LyricsFormat.txt,
          'TXT plain line',
        );

        // Default priority: lrc wins over txt
        final autoRes = await loadLyricsForTrack(
          trackPath,
          preferredSource: 'auto',
        );
        expect(autoRes.source, 'lrc');

        // Explicit override: txt wins over lrc
        final txtPrefRes = await loadLyricsForTrack(
          trackPath,
          preferredSource: 'txt',
        );
        expect(txtPrefRes.source, 'txt');
        expect(txtPrefRes.lines.first.text, 'TXT plain line');

        // Delete txt -> falls back seamlessly to lrc
        await LyricsStorageService.deleteSidecarLyrics(
          trackPath,
          LyricsFormat.txt,
        );
        final fallbackRes = await loadLyricsForTrack(
          trackPath,
          preferredSource: 'txt',
        );
        expect(fallbackRes.source, 'lrc');
      },
    );

    test(
      'LibraryNotifier markPathUpdating suppresses watcher delete events and keeps active track in queue',
      () async {
        final trackPath = p.join(tempRoot.path, 'guarded.mp3');
        await File(trackPath).writeAsBytes(const [0, 1, 2]);
        final db = await openTestDatabase(
          tracks: [
            Track(
              path: trackPath,
              title: 'Guarded Track',
              artists: const ['Artist'],
              album: 'Album',
              duration: 120,
            ),
          ],
        );

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        container.read(libraryProvider);
        for (var i = 0; i < 20; i++) {
          if (container.read(libraryProvider).isInitialized) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await container
            .read(playbackControllerProvider)
            .playAll([trackPath], shuffle: false);

        final libNotifier = container.read(libraryProvider.notifier);
        libNotifier.markPathUpdating(trackPath);

        // Simulate OS FileSystemDeleteEvent during atomic embedded tag rewrite
        libNotifier.handleWatchDeleteEventForTest(trackPath);
        await Future<void>.delayed(const Duration(milliseconds: 40));

        // Track remains in library AND active queue untouched
        expect(container.read(libraryProvider).tracks.length, 1);
        expect(
          container.read(playbackStateProvider).currentTrackPath,
          trackPath,
        );
        expect(container.read(playbackStateProvider).queue, [trackPath]);

        // Post-write cooldown continues suppressing delayed OS events
        libNotifier.unmarkPathUpdating(
          trackPath,
          cooldown: const Duration(seconds: 2),
        );
        expect(libNotifier.isPathUpdating(trackPath), isTrue);
        libNotifier.handleWatchDeleteEventForTest(trackPath);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(container.read(playbackStateProvider).queue, [trackPath]);
      },
    );

    test(
      'writeEmbeddedLyrics persists & verifies real MP3 (ID3v2.3 USLT) and FLAC (Vorbis LYRICS) while preserving existing tags and artwork',
      () async {
        // 1. Real MP3 round-trip (ID3v2.3 with title/artist/album/cover)
        final mp3Path = p.join(tempRoot.path, 'real_tagged.mp3');
        await File(mp3Path).writeAsBytes(
          buildMinimalTaggedMp3(
            title: 'Keep Title',
            artist: 'Keep Artist',
            album: 'Keep Album',
          ),
        );

        final mp3Save = await LyricsStorageService.writeEmbeddedLyrics(
          mp3Path,
          '[00:05.00] Embedded MP3 Line',
        );
        expect(mp3Save.success, isTrue, reason: mp3Save.error);

        final mp3Meta = readMetadata(File(mp3Path), getImage: true);
        expect(mp3Meta.lyrics?.trim(), '[00:05.00] Embedded MP3 Line');
        expect(mp3Meta.title, 'Keep Title');
        expect(mp3Meta.artist, 'Keep Artist');
        expect(mp3Meta.album, 'Keep Album');
        expect(mp3Meta.pictures, isNotEmpty);

        // Clear embedded lyrics on MP3 -> removes USLT, preserves other tags
        final mp3Clear =
            await LyricsStorageService.writeEmbeddedLyrics(mp3Path, '');
        expect(mp3Clear.success, isTrue, reason: mp3Clear.error);
        final mp3ClearedMeta = readMetadata(File(mp3Path), getImage: false);
        expect(mp3ClearedMeta.lyrics?.trim() ?? '', isEmpty);
        expect(mp3ClearedMeta.title, 'Keep Title');

        // 2. Real FLAC round-trip (STREAMINFO + Vorbis comments)
        final flacPath = p.join(tempRoot.path, 'real_tagged.flac');
        await File(flacPath).writeAsBytes(_buildMinimalFlac());

        final flacSave = await LyricsStorageService.writeEmbeddedLyrics(
          flacPath,
          '[00:03.00] Embedded FLAC Line',
        );
        expect(flacSave.success, isTrue, reason: flacSave.error);

        final flacMeta = readMetadata(File(flacPath), getImage: false);
        expect(flacMeta.lyrics?.trim(), '[00:03.00] Embedded FLAC Line');
        expect(flacMeta.title, 'Flac Song');
        expect(flacMeta.artist, 'Flac Artist');

        // Clear embedded lyrics on FLAC -> removes LYRICS, preserves TITLE/ARTIST
        final flacClear =
            await LyricsStorageService.writeEmbeddedLyrics(flacPath, '');
        expect(flacClear.success, isTrue, reason: flacClear.error);
        final flacClearedMeta = readMetadata(File(flacPath), getImage: false);
        expect(flacClearedMeta.lyrics?.trim() ?? '', isEmpty);
        expect(flacClearedMeta.title, 'Flac Song');
      },
    );
  });

  group('Edit Lyrics Modal & FullPlayer Entry Points', () {
    late Directory tempRoot;
    late Directory fallbackRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_lyrics_ui_');
      fallbackRoot = Directory(p.join(tempRoot.path, 'app_docs'));
      await fallbackRoot.create(recursive: true);
      LyricsStorageService.fallbackRootOverride = () async => fallbackRoot;
    });

    tearDown(() async {
      LyricsStorageService.fallbackRootOverride = null;
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets(
      'Empty-state pill opens editor, auto-detect banner moves LRC from TXT, saves & refreshes live lyrics, and FullPlayer exposes top-right Edit & More menu Edit lyrics',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        setTestViewport(tester, const Size(1200, 820));
        final trackPath = p.join(tempRoot.path, 'demo.mp3');
        File(trackPath).writeAsBytesSync(const [0, 1, 2]);

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: trackPath,
              title: 'Demo Song',
              artists: const ['Demo Artist'],
              album: 'Demo Album',
              genre: 'Pop',
              duration: 180,
            ),
          ],
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          container.read(libraryProvider);
          for (var i = 0; i < 20; i++) {
            if (container.read(libraryProvider).isInitialized) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          await container
              .read(playbackControllerProvider)
              .playAll([trackPath], shuffle: false);
          final initialLyrics =
              await container.read(currentLyricsProvider.future);
          expect(initialLyrics.isEmpty, isTrue);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildAuraTheme('dark'),
              home: const FullScreenPlayerSheet(
                initialPanel: SidePanelTab.lyrics,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        // Verify top-right Edit icon & empty-state pill are both present
        expect(find.byKey(const Key('fs_edit_lyrics_button')), findsOneWidget);
        expect(
          find.byKey(const Key('lyrics_empty_add_edit_button')),
          findsOneWidget,
        );

        // Open editor via empty-state pill
        await tester.tap(find.byKey(const Key('lyrics_empty_add_edit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Verify all 5 format tabs exist
        for (final f in LyricsFormat.values) {
          expect(find.byKey(Key('lyrics_format_tab_${f.ext}')), findsOneWidget);
        }

        // Embedded tab NEVER shows Move banner even when pasting synced LRC,
        // and shows out-of-order warning when timestamps go backward.
        await tester.tap(find.byKey(const Key('lyrics_format_tab_embedded')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(
          find.byKey(const Key('lyrics_editor_text_field')),
          '[02:10.00] Late\n[01:05.00] Early',
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('lyrics_editor_mismatch_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('lyrics_editor_out_of_order_badge')),
          findsOneWidget,
        );

        // Switch to TXT tab and paste synced LRC -> mismatch banner appears
        await tester.tap(find.byKey(const Key('lyrics_format_tab_txt')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(
          find.byKey(const Key('lyrics_editor_text_field')),
          '[00:00.50] Live refreshed lyric line',
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('lyrics_editor_mismatch_banner')),
          findsOneWidget,
        );
        expect(find.text('Move to LRC'), findsOneWidget);

        // 1-click Move to LRC and Save
        await tester.tap(
          find.byKey(const Key('lyrics_editor_move_tab_button')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('lyrics_editor_save_button')));
        for (var i = 0; i < 6; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
        }
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('lyrics_format_active_lrc')),
          findsOneWidget,
        );

        // Close editor -> SyncedLyricsView immediately shows the saved lyric line
        await tester.tap(find.byKey(const Key('lyrics_editor_close_button')));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Live refreshed lyric line'), findsOneWidget);

        // Verify bottom ... More menu exposes Edit lyrics
        await tester.tap(find.byKey(const Key('fs_more_button')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Edit lyrics'), findsOneWidget);
      },
    );

    testWidgets(
      'Mobile lyrics editor opens as opaque full-screen route and AppStorageGuard handles Open Settings / Fallback flows',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final trackPath = p.join(tempRoot.path, 'mobile_demo.mp3');
        File(trackPath).writeAsBytesSync(const [0, 1, 2]);

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: trackPath,
              title: 'Mobile Song',
              artists: const ['Mobile Artist'],
              album: 'Mobile Album',
              genre: 'Pop',
              duration: 150,
            ),
          ],
        );

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(() {
          AppStorageGuard.testForceAndroidMode = false;
          AppStorageGuard.hasAllFilesAccessOverride = null;
          AppStorageGuard.requestAllFilesAccessOverride = null;
          AppStorageGuard.waitForResumeOverride = null;
          container.dispose();
        });

        await tester.runAsync(() async {
          container.read(libraryProvider);
          for (var i = 0; i < 20; i++) {
            if (container.read(libraryProvider).isInitialized) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          await container
              .read(playbackControllerProvider)
              .playAll([trackPath], shuffle: false);
          await container.read(currentLyricsProvider.future);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: AppStorageGuard.rootNavigatorKey,
              theme: buildAuraTheme('dark'),
              home: const FullScreenPlayerSheet(
                initialPanel: SidePanelTab.lyrics,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        // Open Mobile Lyrics Editor -> opaque full-screen Scaffold route
        await tester.tap(find.byKey(const Key('lyrics_empty_add_edit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('lyrics_editor_mobile_scaffold')),
          findsOneWidget,
        );

        // Exercise AppStorageGuard on simulated Android 11+
        var granted = false;
        var settingsOpened = 0;
        AppStorageGuard.testForceAndroidMode = true;
        AppStorageGuard.hasAllFilesAccessOverride = () async => granted;
        AppStorageGuard.requestAllFilesAccessOverride = () async {
          settingsOpened++;
          granted = true;
          return true;
        };
        AppStorageGuard.waitForResumeOverride = () async {};

        // 1. Open Settings -> grants access and proceeds
        final openFuture = AppStorageGuard.ensureFullAccess();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('storage_guard_open_settings_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('storage_guard_cancel_button')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('storage_guard_open_settings_button')),
        );
        await tester.pumpAndSettle();
        expect(await openFuture, isTrue);
        expect(settingsOpened, 1);

        // 2. Subsequent call when already granted -> zero prompts
        expect(await AppStorageGuard.ensureFullAccess(), isTrue);
        expect(settingsOpened, 1);

        // 3. Cancel path: aborts cleanly and re-triggers on every future attempt
        granted = false;
        final cancelFuture1 = AppStorageGuard.ensureFullAccess();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('storage_guard_cancel_button')));
        await tester.pumpAndSettle();
        expect(await cancelFuture1, isFalse);

        // Second attempt while still ungranted re-shows the dialog
        final cancelFuture2 = AppStorageGuard.ensureFullAccess();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('storage_guard_cancel_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('storage_guard_cancel_button')));
        await tester.pumpAndSettle();
        expect(await cancelFuture2, isFalse);
      },
    );

    testWidgets(
      'Plain text hides Move to banner in LRC/TXT/Embedded and suggests Move to LRC in TTML/JSON',
      (tester) async {
        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('aura_plain_move_'),
        ))!;
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final trackPath = p.join(dir.path, 'plain_move.mp3');
        await tester.runAsync(
          () => File(trackPath).writeAsBytes(const <int>[0, 1, 2, 3]),
        );
        final track = Track(
          path: trackPath,
          title: 'Plain Move',
          artists: const ['Artist'],
          album: 'Album',
          duration: 180,
        );
        final db = (await tester.runAsync(
          () => openTestDatabase(tracks: [track]),
        ))!;
        addTearDown(() async => db.close());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enableNativeAudioProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: buildAuraTheme('dark'),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: FilledButton(
                      onPressed: () => showLyricsEditorModal(ctx, track: track),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        for (var i = 0; i < 6; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
        }
        await tester.pump(const Duration(milliseconds: 250));

        const plainLyrics = 'Just some plain unsynced lyrics\nSecond line';

        for (final tabKey in const [
          'lyrics_format_tab_lrc',
          'lyrics_format_tab_txt',
          'lyrics_format_tab_embedded',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pump(const Duration(milliseconds: 150));
          await tester.enterText(
            find.byKey(const Key('lyrics_editor_text_field')),
            plainLyrics,
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.byKey(const Key('lyrics_editor_mismatch_banner')),
            findsNothing,
            reason: 'Plain text in $tabKey should not show Move to banner',
          );
        }

        for (final tabKey in const [
          'lyrics_format_tab_ttml',
          'lyrics_format_tab_json',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pump(const Duration(milliseconds: 150));
          await tester.enterText(
            find.byKey(const Key('lyrics_editor_text_field')),
            plainLyrics,
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.byKey(const Key('lyrics_editor_mismatch_banner')),
            findsOneWidget,
            reason: 'Plain text in $tabKey should show Move to LRC banner',
          );
          expect(find.text('Move to LRC'), findsOneWidget);
        }

        // Close modal cleanly and flush any pending debounce timers before teardown.
        await tester.tap(find.byKey(const Key('lyrics_editor_close_button')));
        await tester.pump(const Duration(milliseconds: 350));
      },
    );
  });
}

/// Builds a minimal valid FLAC file with STREAMINFO + Vorbis comments
/// (`TITLE=Flac Song`, `ARTIST=Flac Artist`) and dummy audio payload.
Uint8List _buildMinimalFlac() {
  final out = BytesBuilder();
  out.add(const [0x66, 0x4C, 0x61, 0x43]); // 'fLaC'

  // Block 0: STREAMINFO (34 bytes, not last)
  final streamInfo = Uint8List(34);
  // 44100 Hz (20 bits), 2 channels (3 bits), 16 bps (5 bits)
  streamInfo[10] = 0x0A;
  streamInfo[11] = 0xC4;
  streamInfo[12] = 0x42;
  streamInfo[13] = 0xF0;
  out.add([0x00, 0x00, 0x00, 34]);
  out.add(streamInfo);

  // Block 4: VORBIS_COMMENT (last block)
  final vc = BytesBuilder();
  void addLE32(int v) => vc.add([
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ]);
  final vendor = utf8.encode('test');
  addLE32(vendor.length);
  vc.add(vendor);
  final comments = [utf8.encode('TITLE=Flac Song'), utf8.encode('ARTIST=Flac Artist')];
  addLE32(comments.length);
  for (final c in comments) {
    addLE32(c.length);
    vc.add(c);
  }
  final vcBytes = vc.takeBytes();
  out.add([
    0x84, // last=1, type=4
    (vcBytes.length >> 16) & 0xFF,
    (vcBytes.length >> 8) & 0xFF,
    vcBytes.length & 0xFF,
  ]);
  out.add(vcBytes);

  // Dummy audio frame bytes (>= 128 total file length)
  out.add(Uint8List(128));
  return out.takeBytes();
}
