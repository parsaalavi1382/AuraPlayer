import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/lyrics/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/lyrics_storage_service.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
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
        LyricsStorageService.detectFormat('[00:10.00] Line').suggestedFormat,
        LyricsFormat.lrc,
      );
      expect(
        LyricsStorageService.detectFormat('<tt><body><p>Hi</p></body></tt>')
            .suggestedFormat,
        LyricsFormat.ttml,
      );
      expect(
        LyricsStorageService.detectFormat('{"lines": []}').suggestedFormat,
        LyricsFormat.json,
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

        // Switch to TXT tab and paste synced LRC -> mismatch banner appears
        await tester.tap(find.byKey(const Key('lyrics_format_tab_txt')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(
          find.byKey(const Key('lyrics_editor_text_field')),
          '[00:00.50] Live refreshed lyric line',
        );
        await tester.pump();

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
  });
}
