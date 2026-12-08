import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:auraplayer/core/database/app_database.dart';
import 'package:auraplayer/core/lyrics/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/stash_lyrics_motion.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/main.dart';
import 'package:auraplayer/models/lyric_line.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/views/tracks_view.dart';
import 'package:auraplayer/ui/widgets/navigation/sliding_pill_nav_bar.dart';
import 'package:auraplayer/ui/widgets/player_bars.dart';
import 'package:auraplayer/ui/widgets/synced_lyrics_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('Responsive MainShell UI (< 700px Mobile vs >= 700px Desktop)', () {
    testWidgets(
        'renders Desktop layout with sidebar (Genres above Playlists), top search, & empty-state Select Folder only',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: const AuraPlayerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Select Music Folder removed from sidebar & toolbar, shown ONLY on empty welcome state
      expect(
        find.byKey(const Key('sidebar_select_music_folder_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('toolbar_select_music_folder_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('empty_state_select_music_folder_button')),
        findsOneWidget,
      );
      // Top-center search bar & Genres above Playlists in sidebar
      expect(find.byKey(const Key('desktop_top_search_field')), findsOneWidget);
      final genresY = tester.getTopLeft(find.text('Genres')).dy;
      final playlistsY = tester.getTopLeft(find.text('Playlists')).dy;
      expect(genresY, lessThan(playlistsY));
      // Right section: Heart -> Lyrics -> Queue -> Headphones, Mute below
      final heartPos = tester
          .getTopLeft(find.byKey(const Key('desktop_bar_heart_button')));
      final lyricsPos = tester
          .getTopLeft(find.byKey(const Key('desktop_bar_lyrics_button')));
      final queuePos = tester
          .getTopLeft(find.byKey(const Key('desktop_bar_queue_button')));
      final fsPos = tester
          .getTopLeft(find.byKey(const Key('desktop_bar_fullscreen_button')));
      final mutePos =
          tester.getTopLeft(find.byKey(const Key('desktop_bar_mute_button')));
      expect(heartPos.dx, lessThan(lyricsPos.dx));
      expect(lyricsPos.dx, lessThan(queuePos.dx));
      expect(queuePos.dx, lessThan(fsPos.dx));
      expect(mutePos.dy, greaterThan(heartPos.dy));

      // Compact 28x28 Play/Pause circle & uniform 36x36 outer transport siblings
      expect(
        tester.getSize(find.byKey(const Key('desktop_bar_play_pause_circle'))),
        const Size(28, 28),
      );
      expect(
        tester.getSize(find.byKey(const Key('desktop_bar_play_pause_button'))),
        const Size(28, 28),
      );
      for (final k in const [
        Key('desktop_bar_shuffle_button'),
        Key('desktop_bar_prev_button'),
        Key('desktop_bar_next_button'),
        Key('desktop_bar_repeat_button'),
      ]) {
        expect(tester.getSize(find.byKey(k)), const Size(36, 36));
      }

      // Uniform 34x34 right-section action siblings
      for (final k in const [
        Key('desktop_bar_heart_button'),
        Key('desktop_bar_lyrics_button'),
        Key('desktop_bar_queue_button'),
        Key('desktop_bar_fullscreen_button'),
        Key('desktop_bar_mute_button'),
      ]) {
        expect(tester.getSize(find.byKey(k)), const Size(34, 34));
      }
      expect(find.byType(MobileSlidingPillNavBar), findsNothing);
      expect(find.byType(DesktopSlidingPillSidebar), findsOneWidget);
    });

    testWidgets(
        'renders Mobile layout with Genres in bottom NavigationBar, Search+Settings in AppBar, & Sort sheet',
        (tester) async {
      tester.view.physicalSize = const Size(420, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      await db.upsertTracks(const [
        Track(
          path: '/music/a.mp3',
          title: 'Alpha',
          artists: ['Zeta'],
          album: 'First',
          genre: 'Pop',
          duration: 180,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: const AuraPlayerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Bottom MobileSlidingPillNavBar has Genres, no Settings
      expect(find.byType(MobileSlidingPillNavBar), findsOneWidget);
      expect(find.text('Genres'), findsOneWidget);
      expect(find.text('Settings'), findsNothing);

      // AppBar has Search immediately to the left of Settings (no Select Music Folder button)
      expect(
        find.byKey(const Key('appbar_select_music_folder_button')),
        findsNothing,
      );
      final searchX = tester
          .getTopLeft(find.byKey(const Key('mobile_appbar_search_button')))
          .dx;
      final settingsX = tester
          .getTopLeft(find.byKey(const Key('mobile_appbar_settings_button')))
          .dx;
      expect(searchX, lessThan(settingsX));

      // Tap track to show MobileMiniPlayerBar and verify uniform 38x38 controls
      await tester.tap(find.text('Alpha'));
      await tester.pump(const Duration(milliseconds: 200));
      for (final k in const [
        Key('mobile_mini_prev_button'),
        Key('mobile_mini_play_pause_button'),
        Key('mobile_mini_next_button'),
      ]) {
        expect(tester.getSize(find.byKey(k)), const Size(38, 38));
      }

      // Tapping sort indicator opens compact "Sort by" bottom sheet
      await tester.tap(find.byKey(const Key('mobile_sort_indicator_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sort by'), findsOneWidget);
      expect(find.text('Ascending'), findsOneWidget);
      expect(find.text('Descending'), findsOneWidget);
    });

    testWidgets(
        'preserves Desktop Tracks scroll position when switching to Albums and back',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      await db.upsertTracks(
        List<Track>.generate(
          30,
          (i) => Track(
            path: '/music/track_${i.toString().padLeft(2, '0')}.mp3',
            title: 'Track ${i.toString().padLeft(2, '0')}',
            artists: ['Artist ${i % 5}'],
            album: 'Album ${i % 4}',
            genre: 'Pop',
            duration: 180,
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: const AuraPlayerApp(),
        ),
      );
      await tester.pumpAndSettle();

      final tracksListFinder = find.descendant(
        of: find.byType(TracksView),
        matching: find.byType(ListView),
      );
      expect(tracksListFinder, findsOneWidget);

      await tester.drag(tracksListFinder, const Offset(0, -400));
      await tester.pumpAndSettle();

      final scrolledController =
          tester.widget<ListView>(tracksListFinder).controller!;
      final savedOffset = scrolledController.offset;
      expect(savedOffset, greaterThan(100));

      // Switch to Albums and wait for the 320ms crossfade to finish
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();

      // Switch back to Tracks and verify scroll position is preserved
      await tester.tap(find.text('Tracks'));
      await tester.pumpAndSettle();

      final restoredController =
          tester.widget<ListView>(tracksListFinder).controller!;
      expect(restoredController.offset, equals(savedOffset));
    });

    testWidgets(
        'animates Desktop side panel slide open/close and crossfades Lyrics/Queue while open',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: const AuraPlayerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Side panel starts open on Queue
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsOneWidget,
      );
      expect(find.text('Queue is empty'), findsOneWidget);

      // Switch to Lyrics via bottom mini-player bar while open (stays mounted & crossfades)
      await tester.tap(find.byKey(const Key('desktop_bar_lyrics_button')));
      await tester.pump(const Duration(milliseconds: 140));
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.byType(SyncedLyricsView), findsOneWidget);

      // Close side panel by toggling active Lyrics button off (slides out & unmounts)
      await tester.tap(find.byKey(const Key('desktop_bar_lyrics_button')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsNothing,
      );

      // Re-open side panel on Queue via bottom bar (slides back in)
      await tester.tap(find.byKey(const Key('desktop_bar_queue_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsOneWidget,
      );
      expect(find.text('Queue is empty'), findsOneWidget);
      expect(find.text('Queue (0)'), findsOneWidget);

      // Sliding pill tracks exact left/width of Queue (0) and Lyrics
      final pillFinder = find.byKey(const Key('side_panel_tab_sliding_pill'));
      final queuePill = tester.widget<AnimatedPositioned>(pillFinder);
      expect(queuePill.left, 0.0);
      await tester.tap(find.text('Lyrics'));
      await tester.pumpAndSettle();
      final lyricsPill = tester.widget<AnimatedPositioned>(pillFinder);
      expect(lyricsPill.left, greaterThan(0.0));
      expect(lyricsPill.width, lessThan(queuePill.width!));
      expect(find.text('Queue (0)'), findsOneWidget);

      // Drag left-edge resize handle left by 60px -> width expands from 320 to 380 and persists
      final panelFinder = find.byKey(const Key('desktop_side_panel_container'));
      expect(tester.getSize(panelFinder).width, 320.0);
      await tester.drag(
        find.byKey(const Key('desktop_side_panel_resize_handle')),
        const Offset(-60, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(panelFinder).width, 380.0);
      final savedSettings = await db.loadSettings();
      expect(savedSettings.sidePanelWidth, 380.0);

      // Drag right by 120px -> clamps to minWidth 280.0 without overflow or truncation
      await tester.drag(
        find.byKey(const Key('desktop_side_panel_resize_handle')),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(panelFinder).width, 280.0);
      expect(find.text('Queue (0)'), findsOneWidget);
    });

    testWidgets(
        'scans folder, extracts ID3 metadata + embedded artwork, and renders track list',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late final Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('auraplayer_test_');
        final mp3File = File('${tempDir.path}/get_lucky.mp3');
        await mp3File.writeAsBytes(
          _buildMinimalTaggedMp3(
            title: 'Get Lucky',
            artist: 'Daft Punk & Pharrell Williams feat. Nile Rodgers',
            album: 'Random Access Memories',
          ),
        );
        final lrcFile = File('${tempDir.path}/get_lucky.lrc');
        await lrcFile
            .writeAsString('[00:01.00]Like the legend of the phoenix\n');
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
      });

      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AuraPlayerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final summary = await container
            .read(libraryProvider.notifier)
            .addAndScanFolder(tempDir.path);
        expect(summary, isNotNull);
        expect(summary!.added, 1);
      });
      await tester.pumpAndSettle();

      final tracks = container.read(libraryProvider).tracks;
      expect(tracks.length, 1);
      expect(tracks.first.title, 'Get Lucky');
      expect(tracks.first.artists, [
        'Daft Punk',
        'Pharrell Williams',
        'Nile Rodgers',
      ]);
      expect(tracks.first.album, 'Random Access Memories');
      expect(tracks.first.hasEmbeddedArt, isTrue);
      expect(tracks.first.artworkPath, isNotNull);
      expect(tracks.first.lyricsSource, 'lrc');

      expect(find.text('Get Lucky'), findsOneWidget);
      expect(find.text('Random Access Memories'), findsOneWidget);
    });

    test('parses Apple Music / Stash JSON timed lyrics with overlapping words & bg', () {
      const jsonRaw = '''
      {
        "lines": [
          {
            "startTimeMs": 1000,
            "endTimeMs": 3000,
            "words": [
              {"text": "Shine", "startTimeMs": 1000, "endTimeMs": 1600},
              {"text": "bright", "startTimeMs": 1700, "endTimeMs": 3800}
            ],
            "bg": [
              {"text": "oh yeah", "startTimeMs": 2000, "endTimeMs": 3200}
            ]
          },
          {
            "startTimeMs": 3100,
            "endTimeMs": 5000,
            "text": "Next line"
          }
        ]
      }
      ''';
      final lines = parseJsonLyrics(jsonRaw);
      expect(lines.length, 2);
      expect(lines[0].hasWordTiming, isTrue);
      expect(lines[0].syllables!.length, 2);
      expect(lines[0].effectiveEndTime, closeTo(3.8, 0.01));
      expect(lines[0].backgroundVocals.length, 1);
      expect(lines[0].backgroundVocals.first.text, 'oh yeah');
      expect(lines[1].text, 'Next line');
    });

    testWidgets(
        'renders Stash word-by-word SyllableRenderer with theme accent & background vocals',
        (tester) async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final parsed = ParsedLyrics(
        lines: parseLrc('''
[00:01.00]<00:01.00>Hello<00:01.40> <00:01.50>world<00:02.00> [bg:<00:01.70>echo<00:02.10>]
[00:06.00]Next upcoming line
'''),
        rawText: 'sample',
        isSynced: true,
        source: 'lrc',
      );

      final theme = buildAuraTheme('dark');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SyncedLyricsView(
                lyricsOverride: parsed,
                positionOverride: 1.55,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Word-synced mode renders CustomPaint glyphs & edge-fade ShaderMask
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.byType(ShaderMask), findsOneWidget);
      // Semantics label carries the full lead line text (matching Stash)
      expect(find.bySemanticsLabel('Hello world'), findsOneWidget);
      expect(find.bySemanticsLabel('Next upcoming line'), findsOneWidget);
    });

    testWidgets(
        'renders Stash line-synced LineRenderer with themePrimary & instrumental break notes',
        (tester) async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final parsed = ParsedLyrics(
        lines: parseLrc('''
[00:01.00]First sung line
[00:04.00]Second active line
[00:08.00]Third upcoming line
'''),
        rawText: 'line_synced',
        isSynced: true,
        source: 'lrc',
      );

      final theme = buildAuraTheme('dark');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SyncedLyricsView(
                lyricsOverride: parsed,
                positionOverride: 4.50,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('First sung line'), findsOneWidget);
      expect(find.text('Second active line'), findsOneWidget);
      expect(find.text('Third upcoming line'), findsOneWidget);

      // Active line uses themePrimary (`colorScheme.primary`)
      final activeStyle = tester
          .widget<DefaultTextStyle>(
            find
                .ancestor(
                  of: find.text('Second active line'),
                  matching: find.byType(DefaultTextStyle),
                )
                .first,
          )
          .style;
      expect(activeStyle.color, theme.colorScheme.primary);

      // Past line uses Stash's SUNG_ALPHA = 0.497
      final pastOpacity = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.text('First sung line'),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(pastOpacity.opacity, closeTo(stashSungAlpha, 0.001));

      // Upcoming line uses Stash's UPCOMING_ALPHA = 0.51
      final upcomingOpacity = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.text('Third upcoming line'),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(upcomingOpacity.opacity, closeTo(stashUpcomingAlpha, 0.001));
    });

    testWidgets(
        'keeps Persian/Arabic RTL active syllables intact (non-emphasis) in SyllableRenderer',
        (tester) async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final parsed = ParsedLyrics(
        lines: parseLrc('[00:01.00]<00:01.00>سلام<00:02.50> <00:02.60>دنیا<00:04.00>'),
        rawText: 'rtl',
        isSynced: true,
        source: 'lrc',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: buildAuraTheme('dark'),
            home: Scaffold(
              body: SyncedLyricsView(
                lyricsOverride: parsed,
                positionOverride: 1.50,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.bySemanticsLabel('سلام دنیا'), findsOneWidget);
      expect(stashIsEmphasis(parsed.lines.first.syllables!.first), isFalse);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders plain unsynced lyrics in smaller 14sp reading typography',
        (tester) async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      const plain = ParsedLyrics(
        lines: [
          LyricLine(timestamp: 0, endTime: 0, text: 'Plain lyric reading line'),
        ],
        rawText: 'Plain lyric reading line',
        isSynced: false,
        source: 'txt',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: buildAuraTheme('dark'),
            home: const Scaffold(
              body: SyncedLyricsView(lyricsOverride: plain),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final textWidget = tester.widget<Text>(find.text('Plain lyric reading line'));
      expect(textWidget.style?.fontSize, closeTo(14.0, 0.1));
      expect(textWidget.style?.fontWeight, FontWeight.w400);
    });
  });

  group('Full-Screen Now-Playing View (Desktop & Mobile)', () {
    Future<(AppDatabase, ProviderContainer)> createPlayingHarness() async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );

      final track1 = Track(
        path: 'C:/music/fs_track_1.mp3',
        title: 'Midnight Echo',
        artists: const ['Aura Artist'],
        album: 'Nightfall',
        duration: 202.0,
      );
      final track2 = Track(
        path: 'C:/music/fs_track_2.mp3',
        title: 'Dawn Horizon',
        artists: const ['Aura Artist'],
        album: 'Nightfall',
        duration: 185.0,
      );
      await db.upsertTracks([track1, track2]);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      // Trigger LibraryNotifier._loadInitialData() and wait for it to finish.
      container.read(libraryProvider);
      for (var i = 0; i < 20; i++) {
        if (container.read(libraryProvider).isInitialized) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final ctrl = container.read(playbackControllerProvider);
      await ctrl.playAll(
        [track1.path, track2.path],
        startTrackPath: track1.path,
      );
      await ctrl.seek(68.0);
      return (db, container);
    }

    testWidgets(
      'Desktop (>=700px): centered by default, slides left with Lyrics/Queue, single utility row with volume & device picker',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final (db, container) = (await tester.runAsync(createPlayingHarness))!;
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildAuraTheme('dark'),
              home: const FullScreenPlayerSheet(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // No top switcher tabs; collapse button present.
        expect(find.byType(SegmentedButton), findsNothing);
        expect(find.byKey(const Key('fs_collapse_button')), findsOneWidget);

        // Elapsed (1:08) and remaining (-2:14) time labels.
        expect(find.text('1:08'), findsOneWidget);
        expect(find.text('-2:14'), findsOneWidget);

        // Single Desktop utility row contains Heart, Lyrics, Queue, Headphones, Mute, Volume Slider.
        expect(find.byKey(const Key('fs_desktop_action_row')), findsOneWidget);
        expect(find.byKey(const Key('fs_heart_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_lyrics_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_queue_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_device_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_mute_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_volume_slider')), findsOneWidget);

        // Initially centered, right panel hidden.
        AnimatedAlign alignWidget() => tester.widget<AnimatedAlign>(
          find.byKey(const Key('fs_desktop_player_align')),
        );
        AnimatedOpacity panelOpacity() => tester.widget<AnimatedOpacity>(
          find.byKey(const Key('fs_desktop_panel_opacity')),
        );
        expect(alignWidget().alignment, Alignment.center);
        expect(panelOpacity().opacity, 0.0);

        // Tap Lyrics -> player column slides left, right panel fades in.
        await tester.tap(find.byKey(const Key('fs_lyrics_button')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(alignWidget().alignment, Alignment.centerLeft);
        expect(panelOpacity().opacity, 1.0);
        expect(
          find.byKey(const ValueKey('fs_desktop_panel_lyrics')),
          findsOneWidget,
        );

        // Tap Queue -> switches right panel while staying left-aligned.
        await tester.tap(find.byKey(const Key('fs_queue_button')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(alignWidget().alignment, Alignment.centerLeft);
        expect(panelOpacity().opacity, 1.0);
        expect(
          find.byKey(const ValueKey('fs_desktop_panel_queue')),
          findsOneWidget,
        );

        // Tap Queue again -> closes right panel and re-centers player column.
        await tester.tap(find.byKey(const Key('fs_queue_button')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(alignWidget().alignment, Alignment.center);
        expect(panelOpacity().opacity, 0.0);

        // Audio output device picker opens on tap.
        await tester.tap(find.byKey(const Key('fs_device_button')));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('System Default'), findsOneWidget);
      },
    );

    testWidgets(
      'Mobile (<700px): no volume slider, Headphones present, Lyrics/Queue replaces ONLY album artwork',
      (tester) async {
        tester.view.physicalSize = const Size(420, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final (db, container) = (await tester.runAsync(createPlayingHarness))!;
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildAuraTheme('dark'),
              home: const FullScreenPlayerSheet(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // No top switcher tabs, no volume slider or mute button on mobile.
        expect(find.byType(SegmentedButton), findsNothing);
        expect(find.byKey(const Key('fs_mobile_action_row')), findsOneWidget);
        expect(find.byKey(const Key('fs_volume_slider')), findsNothing);
        expect(find.byKey(const Key('fs_mute_button')), findsNothing);

        // Heart, Lyrics, Queue, Headphones are all present in one row.
        expect(find.byKey(const Key('fs_heart_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_lyrics_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_queue_button')), findsOneWidget);
        expect(find.byKey(const Key('fs_device_button')), findsOneWidget);

        // Artwork visible initially alongside bottom controls.
        AnimatedOpacity mobileArtworkOpacity() => tester.widget<AnimatedOpacity>(
          find.byKey(const Key('fs_mobile_artwork_opacity')),
        );
        AnimatedOpacity mobileLyricsOpacity() => tester.widget<AnimatedOpacity>(
          find.byKey(const Key('fs_mobile_lyrics_opacity')),
        );
        AnimatedOpacity mobileQueueOpacity() => tester.widget<AnimatedOpacity>(
          find.byKey(const Key('fs_mobile_queue_opacity')),
        );
        expect(mobileArtworkOpacity().opacity, 1.0);
        expect(mobileLyricsOpacity().opacity, 0.0);
        expect(mobileQueueOpacity().opacity, 0.0);
        expect(find.text('Midnight Echo'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('fs_seek_slider')), findsOneWidget);
        expect(find.byKey(const Key('fs_transport_row')), findsOneWidget);

        // Tap Lyrics -> ONLY artwork fades out (opacity 0.0) and Lyrics fades in (opacity 1.0); bottom controls stay visible.
        await tester.tap(find.byKey(const Key('fs_lyrics_button')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(mobileArtworkOpacity().opacity, 0.0);
        expect(mobileLyricsOpacity().opacity, 1.0);
        expect(mobileQueueOpacity().opacity, 0.0);
        expect(find.text('Midnight Echo'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('fs_seek_slider')), findsOneWidget);
        expect(find.byKey(const Key('fs_transport_row')), findsOneWidget);
        expect(find.byKey(const Key('fs_mobile_action_row')), findsOneWidget);

        // Tap Queue -> switches to Queue panel.
        await tester.tap(find.byKey(const Key('fs_queue_button')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(mobileArtworkOpacity().opacity, 0.0);
        expect(mobileLyricsOpacity().opacity, 0.0);
        expect(mobileQueueOpacity().opacity, 1.0);

        // Tap Queue again -> album artwork fades back in.
        await tester.tap(find.byKey(const Key('fs_queue_button')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(mobileArtworkOpacity().opacity, 1.0);
        expect(mobileLyricsOpacity().opacity, 0.0);
        expect(mobileQueueOpacity().opacity, 0.0);
      },
    );
  });

}

Uint8List _buildMinimalTaggedMp3({
  required String title,
  required String artist,
  required String album,
}) {
  // 1x1 valid PNG image bytes
  final pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
  );

  List<int> textFrame(String id, String value) {
    final encoded = utf8.encode(value);
    final payload = <int>[0x03, ...encoded]; // 0x03 = UTF-8 text encoding
    return _id3v23Frame(id, payload);
  }

  // APIC frame: encoding(0x00 ISO-8859-1), mime + 0x00, picType(0x03 front), desc(0x00), data
  final apicPayload = <int>[
    0x00,
    ...ascii.encode('image/png'),
    0x00,
    0x03,
    0x00,
    ...pngBytes,
  ];

  final frames = <int>[
    ...textFrame('TIT2', title),
    ...textFrame('TPE1', artist),
    ...textFrame('TALB', album),
    ..._id3v23Frame('APIC', apicPayload),
  ];

  final tagSize = frames.length;
  final synchsafe = <int>[
    (tagSize >> 21) & 0x7F,
    (tagSize >> 14) & 0x7F,
    (tagSize >> 7) & 0x7F,
    tagSize & 0x7F,
  ];

  // Minimal valid 417-byte MPEG-1 Layer 3 128kbps 44.1kHz frame
  final mp3Frame = List<int>.filled(417, 0);
  mp3Frame[0] = 0xFF;
  mp3Frame[1] = 0xFB;
  mp3Frame[2] = 0x90;
  mp3Frame[3] = 0x00;

  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    0x03,
    0x00,
    0x00,
    ...synchsafe,
    ...frames,
    ...mp3Frame,
  ]);
}

List<int> _id3v23Frame(String id, List<int> payload) {
  final len = payload.length;
  return <int>[
    ...ascii.encode(id),
    (len >> 24) & 0xFF,
    (len >> 16) & 0xFF,
    (len >> 8) & 0xFF,
    len & 0xFF,
    0x00,
    0x00,
    ...payload,
  ];
}
