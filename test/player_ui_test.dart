import 'package:auraplayer/core/lyrics/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/stash_lyrics_motion.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/main.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/models/lyric_line.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/player_bars.dart';
import 'package:auraplayer/ui/widgets/synced_lyrics_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Lyrics Rendering & Parsing', () {
    test(
        'parses Apple Music / Stash JSON timed lyrics with overlapping words & bg',
        () {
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
      final db = await openTestDatabase();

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
      final db = await openTestDatabase();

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
      final db = await openTestDatabase();

      final parsed = ParsedLyrics(
        lines: parseLrc(
          '[00:01.00]<00:01.00>سلام<00:02.50> <00:02.60>دنیا<00:04.00>',
        ),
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

    testWidgets(
        'renders plain unsynced lyrics in smaller 14sp reading typography',
        (tester) async {
      final db = await openTestDatabase();

      const plain = ParsedLyrics(
        lines: [
          LyricLine(
            timestamp: 0,
            endTime: 0,
            text: 'Plain lyric reading line',
          ),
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

      final textWidget =
          tester.widget<Text>(find.text('Plain lyric reading line'));
      expect(textWidget.style?.fontSize, closeTo(14.0, 0.1));
      expect(textWidget.style?.fontWeight, FontWeight.w400);
    });
  });

  group('Full-Screen Now-Playing View (Desktop & Mobile)', () {
    testWidgets(
      'Desktop (>=700px): centered by default, slides left with Lyrics/Queue, single utility row with volume & device picker',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));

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
        setTestViewport(tester, const Size(420, 840));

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
        AnimatedOpacity mobileArtworkOpacity() =>
            tester.widget<AnimatedOpacity>(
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

    testWidgets(
      'MobileFullPlayer keeps active cover steady with zero PageView animation when Shuffle reorders queue',
      (tester) async {
        setTestViewport(tester, const Size(420, 840));
        final (db, container) = (await tester.runAsync(createPlayingHarness))!;
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        await tester.runAsync(() async {
          await container.read(playbackControllerProvider).playAll([
            '/music/track1.mp3',
            '/music/track2.mp3',
          ], startTrackPath: '/music/track2.mp3');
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

        final pageViewFinder = find.byType(PageView);
        expect(pageViewFinder, findsOneWidget);
        final pageCtrl = tester.widget<PageView>(pageViewFinder).controller!;
        expect(pageCtrl.page?.round(), 1);
        expect(
          container.read(playbackStateProvider).currentTrackPath,
          '/music/track2.mp3',
        );

        // Toggle Shuffle ON -> active track stays '/music/track2.mp3' and
        // PageController jumps silently to the new index without intermediate animation.
        await tester.runAsync(
          () => container.read(playbackControllerProvider).toggleShuffle(),
        );
        await tester.pump();

        final shuffledState = container.read(playbackStateProvider);
        expect(shuffledState.shuffle, isTrue);
        expect(shuffledState.currentTrackPath, '/music/track2.mp3');
        expect(pageCtrl.page?.round(), shuffledState.queueIndex);
        expect(
          find.byKey(const ValueKey<String>('mobile_cover_page_/music/track2.mp3')),
          findsOneWidget,
        );

        // Toggle Shuffle OFF -> restores original index silently.
        await tester.runAsync(
          () => container.read(playbackControllerProvider).toggleShuffle(),
        );
        await tester.pump();

        final unshuffledState = container.read(playbackStateProvider);
        expect(unshuffledState.shuffle, isFalse);
        expect(unshuffledState.currentTrackPath, '/music/track2.mp3');
        expect(unshuffledState.queueIndex, 1);
        expect(pageCtrl.page?.round(), 1);
      },
    );

    testWidgets(
      'Desktop FullPlayerOverlay More (...) button opens unified menu and dismisses on Go to genre',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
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

        expect(find.byKey(const Key('fs_more_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('fs_more_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Play'), findsNothing);
        expect(find.text('Go to album'), findsNothing);
        expect(find.text('Go to artist'), findsNothing);
        expect(find.text('Go to genre'), findsOneWidget);
        expect(find.text('Properties'), findsOneWidget);

        await tester.tap(find.text('Go to genre'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final stack = container.read(detailNavigationProvider);
        expect(stack.length, 1);
        expect(stack.first, isA<GenreDetailRouteEntry>());
      },
    );

    testWidgets(
      'Mobile FullPlayerOverlay More (...) button opens unified bottom sheet and navigates cleanly',
      (tester) async {
        setTestViewport(tester, const Size(420, 840));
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

        expect(find.byKey(const Key('fs_more_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('fs_more_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Go to album'), findsOneWidget);
        expect(find.text('Go to artist'), findsOneWidget);
        expect(find.text('Go to genre'), findsOneWidget);
        expect(find.text('Delete from files'), findsOneWidget);

        await tester.tap(find.text('Go to album'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final stack = container.read(detailNavigationProvider);
        expect(stack.length, 1);
        expect(stack.first, isA<AlbumDetailRouteEntry>());
      },
    );

    testWidgets(
      'Mobile unified MiniPlayer-to-Player-Screen morph expands Edge-to-Edge, pushes BottomNavBar down, and supports interactive drag-to-dismiss',
      (tester) async {
        setTestViewport(tester, const Size(420, 840));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/morph1.mp3',
              title: 'Morph Track',
              artists: ['Aura Artist'],
              album: 'Aura Album',
              genre: 'Electronic',
              duration: 210,
            ),
          ],
        );
        await pumpAuraPlayerApp(tester, db);

        // Start playback by tapping the track row so MobileMiniPlayerBar docks
        await tester.tap(find.text('Morph Track'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final containerFinder =
            find.byKey(const Key('mobile_morph_player_container'));
        expect(containerFinder, findsOneWidget);

        // Collapsed state: MiniPlayer docked above bottom nav, not full height
        final collapsedRect = tester.getRect(containerFinder);
        expect(collapsedRect.height, closeTo(62.0, 2.0));
        expect(collapsedRect.top, greaterThan(650.0));

        // Tap MiniPlayer to expand into Edge-to-Edge Player Screen
        await tester.tap(containerFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        // Mid-transition: flying cover art is visible
        expect(
          find.byKey(const Key('mobile_morph_flying_cover')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 200));

        // Fully expanded: covers 100% of screen (0..840) Edge-to-Edge
        final expandedRect = tester.getRect(containerFinder);
        expect(expandedRect.top, closeTo(0.0, 0.5));
        expect(expandedRect.bottom, closeTo(840.0, 0.5));
        expect(find.byKey(const Key('fs_collapse_button')), findsOneWidget);

        // Interactive downward drag dismisses back to docked MiniPlayer
        await tester.fling(containerFinder, const Offset(0, 420), 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        final reCollapsedRect = tester.getRect(containerFinder);
        expect(reCollapsedRect.height, closeTo(62.0, 2.0));
      },
    );

    testWidgets(
      'Desktop unified MiniPlayer-to-Player-Screen morph keeps inner bar stationary, flies cover, and collapses cleanly',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/dmorph1.mp3',
              title: 'Desktop Morph Track',
              artists: ['Aura Artist'],
              album: 'Aura Album',
              genre: 'Electronic',
              duration: 210,
            ),
          ],
        );
        await pumpAuraPlayerApp(tester, db);

        // Start playback via Play All so DesktopBottomTransportBar has an active track
        await tester.tap(find.text('Play All'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final containerFinder =
            find.byKey(const Key('desktop_morph_player_container'));
        final stationaryFinder =
            find.byKey(const Key('desktop_stationary_mini_player'));
        expect(containerFinder, findsOneWidget);
        expect(stationaryFinder, findsOneWidget);

        final collapsedRect = tester.getRect(containerFinder);
        expect(collapsedRect.height, closeTo(94.0, 1.0));
        final stationaryBefore = tester.getRect(stationaryFinder);

        // Verify active track is shown in Desktop bottom bar before expanding
        expect(find.text('Desktop Morph Track'), findsAtLeastNWidgets(2));

        // Tap album cover on Desktop bottom bar to morph into Full Player
        await tester.tapAt(Offset(46, collapsedRect.center.dy));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('desktop_morph_flying_cover')),
          findsOneWidget,
        );
        final stationaryDuring = tester.getRect(stationaryFinder);
        expect(stationaryDuring.top, closeTo(stationaryBefore.top, 0.5));
        expect(stationaryDuring.bottom, closeTo(stationaryBefore.bottom, 0.5));

        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 150));

        final expandedRect = tester.getRect(containerFinder);
        expect(expandedRect.top, closeTo(0.0, 0.5));
        expect(expandedRect.bottom, closeTo(800.0, 0.5));

        // Collapse via chevron-down button
        await tester.tap(find.byKey(const Key('fs_collapse_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final reCollapsedRect = tester.getRect(containerFinder);
        expect(reCollapsedRect.height, closeTo(94.0, 1.0));
      },
    );

    testWidgets(
      'Mobile Light theme switching updates MaterialApp ThemeMode.light & Settings Scaffold live, and Light Player backdrop applies saturation boost + localized readability gradient',
      (tester) async {
        setTestViewport(tester, const Size(412, 915));
        final db = await openTestDatabase();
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

        // Starts in dark mode
        final appBefore =
            tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appBefore.themeMode, ThemeMode.dark);

        // Open Mobile Settings and tap Light theme chip
        await tester.tap(find.byKey(const Key('mobile_appbar_settings_button')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.widgetWithText(ChoiceChip, 'Light'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.widgetWithText(ChoiceChip, 'Light'));
        await tester.pumpAndSettle();

        final appAfter = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appAfter.themeMode, ThemeMode.light);

        // Settings Scaffold background must immediately update to AuraPalette.light.bg
        final scaffolds = tester.widgetList<Scaffold>(find.byType(Scaffold));
        expect(
          scaffolds.any((s) => s.backgroundColor == AuraPalette.light.bg),
          isTrue,
        );

        // Verify AuraBlurredCoverBackdrop Light mode vs Dark mode layers
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAuraTheme('light'),
            home: Scaffold(
              body: AuraBlurredCoverBackdrop(
                artworkPath: null,
                bgColor: AuraPalette.light.bg,
              ),
            ),
          ),
        );
        expect(
          find.byKey(const Key('light_player_saturation_filter')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('light_player_washout_scrim')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('light_player_readability_gradient')),
          findsOneWidget,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAuraTheme('dark'),
            home: Scaffold(
              body: AuraBlurredCoverBackdrop(
                artworkPath: null,
                bgColor: AuraPalette.dark.bg,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('light_player_saturation_filter')),
          findsNothing,
        );
      },
    );
  });
}
