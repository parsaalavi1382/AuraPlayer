import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:auraplayer/core/artist_splitter.dart';
import 'package:auraplayer/core/audio/aura_audio_handler.dart';
import 'package:auraplayer/core/audio/os_media_controls.dart';
import 'package:auraplayer/core/audio/playback_controller.dart';
import 'package:auraplayer/core/database/app_database.dart';
import 'package:auraplayer/core/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/stash_lyrics_motion.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/main.dart';
import 'package:auraplayer/models/lyric_line.dart';
import 'package:auraplayer/models/player_state_model.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/player_bars.dart';
import 'package:auraplayer/ui/widgets/synced_lyrics_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('Multi-artist splitter (artist_splitter.dart)', () {
    test('splits delimited strings and preserves word boundaries', () {
      final result = splitArtists(
        'Daft Punk & Pharrell Williams feat. Nile Rodgers, Soft Cell',
        kDefaultArtistSeparators,
      );
      expect(result, [
        'Daft Punk',
        'Pharrell Williams',
        'Nile Rodgers',
        'Soft Cell',
      ]);
    });

    test('splits multi-value tag lists and strips trailing semicolons', () {
      final result = splitArtists(
        ['Travis Scott', 'Future; 2 Chainz;', 'travis scott'],
        kDefaultArtistSeparators,
      );
      expect(result, ['Travis Scott', 'Future', '2 Chainz']);
    });

    test('falls back to Unknown Artist on null or empty input', () {
      expect(splitArtists(null, kDefaultArtistSeparators), ['Unknown Artist']);
      expect(splitArtists('   ', kDefaultArtistSeparators), ['Unknown Artist']);
    });
  });

  group('Enhanced LRC parser (lrc_parser.dart)', () {
    test('parses standard and syllable-timed LRC lines', () {
      const sample = '''
[00:05.00]First line
[00:10.50]<00:10.50>Hello <00:11.20>world
''';
      final lines = parseLrc(sample);
      expect(lines.length, 2);
      expect(lines[0].timestamp, closeTo(5.0, 0.01));
      expect(lines[0].text, 'First line');
      expect(lines[0].syllables, isNull);

      expect(lines[1].timestamp, closeTo(10.5, 0.01));
      expect(lines[1].text, 'Hello world');
      expect(lines[1].syllables, isNotNull);
      expect(lines[1].syllables!.length, 2);
    });

    test(
        'parses trailing end-timestamps, intra-word syllables, voice & [bg:...] markers',
        () {
      const sample = '''
[00:01.00]v1: <00:01.00>beau<00:01.20>ti<00:01.40>ful<00:01.60> <00:01.80>day<00:02.20> [bg:<00:01.90>ooh<00:02.30>]
[00:05.00]Hello [00:05.50]inline [00:06.00]
''';
      final lines = parseLrc(sample);
      expect(lines.length, 2);

      // Intra-word syllables stay joined without extra spaces and respect explicit end times
      expect(lines[0].voice, 'v1');
      expect(lines[0].text, 'beautiful day');
      expect(lines[0].endTime, closeTo(2.20, 0.01));
      expect(lines[0].syllables!.length, 4);
      expect(lines[0].syllables![2].endTime, closeTo(1.60, 0.01));
      expect(lines[0].syllables![3].endTime, closeTo(2.20, 0.01));
      expect(lines[0].backgroundVocals.length, 1);
      expect(lines[0].backgroundVocals.first.text, 'ooh');
      expect(lines[0].backgroundVocals.first.isBackground, isTrue);

      // Inline bracket word timing
      expect(lines[1].text, 'Hello inline');
      expect(lines[1].hasWordTiming, isTrue);
      expect(lines[1].endTime, closeTo(6.00, 0.01));
    });

    test('parses Apple Music TTML timed lyrics with background vocals', () {
      const ttml = '''
<tt><body><div>
  <p begin="00:01.000" end="00:03.500" ttm:agent="v1">
    <span begin="00:01.000" end="00:01.500">Star</span>
    <span begin="00:01.600" end="00:02.400">light</span>
    <span ttm:role="x-bg"><span begin="00:02.500" end="00:03.400">(shine)</span></span>
  </p>
</div></body></tt>
''';
      final lines = parseTtml(ttml);
      expect(lines.length, 1);
      expect(lines.first.voice, 'v1');
      expect(lines.first.text, 'Star light');
      expect(lines.first.syllables!.length, 2);
      expect(lines.first.backgroundVocals.length, 1);
      // Stash TtmlParser strips parens from x-bg spans: "(shine)" -> "shine"
      expect(lines.first.backgroundVocals.first.text, 'shine');
    });

    test('ports Stash CubicSpline, MotionSpring, EmphasisMotion, breaks & layout math 1:1', () {
      // Spline knots match Stash LyricsMotion.kt exactly
      expect(StashLyricsMotion.wordScale.at(0.0), closeTo(0.95, 1e-4));
      expect(StashLyricsMotion.wordScale.at(0.7), closeTo(1.0505, 1e-4));
      expect(StashLyricsMotion.wordScale.at(1.0), closeTo(1.0, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseUpcoming, 0.0), closeTo(-0.2, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseActive, 0.5), closeTo(0.4, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseSung, 1.0), closeTo(1.0, 1e-4));

      // Underdamped MotionSpring settles cleanly toward goal
      final spring = MotionSpring(0.95, StashLyricsMotion.scaleFreq, StashLyricsMotion.scaleDamp);
      spring.setGoal(1.0);
      for (var i = 0; i < 180; i++) {
        spring.step(1.0 / 60.0);
      }
      expect(spring.value, closeTo(1.0, 0.01));

      // isEmphasis: >=1000ms LTR true; RTL false (preserves cursive ligatures)
      const longLtr = LyricSyllable(text: 'hold', startTime: 1.0, endTime: 2.2, charStart: 0, charEnd: 4);
      const longRtl = LyricSyllable(text: 'سلام', startTime: 1.0, endTime: 2.2, charStart: 0, charEnd: 4);
      expect(stashIsEmphasis(longLtr), isTrue);
      expect(stashIsEmphasis(longRtl), isFalse);

      // Layout math matches Stash LyricsModeModel.kt
      expect(stashLyricFontSizeSp(393.0), closeTo((393.0 - 48.0) / 14.0, 0.01));
      expect(stashLyricBlurDp(0, 24.0), 0.0);
      expect(stashLyricBlurDp(1, 24.0), 0.0);
      expect(stashLyricBlurDp(2, 24.0), greaterThan(0.0));
      expect(stashLyricBlurDp(3, 24.0), greaterThan(stashLyricBlurDp(2, 24.0)));

      // linesWithBreaks inserts intro break for >=3s intro & keeps >=3s gaps
      final broken = linesWithBreaks(const [
        LyricLine(timestamp: 4.0, endTime: 6.0, text: 'First'),
        LyricLine(timestamp: 6.0, endTime: 10.0, text: ''),
        LyricLine(timestamp: 10.0, endTime: 12.0, text: 'Second'),
      ]);
      expect(broken.length, 4);
      expect(broken.first.text, isEmpty);
      expect(broken[2].text, isEmpty);
    });

    test('parses Spicy Lyrics Syllable JSON format (Stash SpicyLyricsSource.kt)', () {
      const spicyJson = '''
      {
        "Status": 200,
        "Body": {
          "Type": "Syllable",
          "StartTime": 1.0,
          "EndTime": 4.0,
          "Content": [
            {
              "Type": "Vocal",
              "OppositeAligned": true,
              "Lead": {
                "StartTime": 1.0,
                "EndTime": 3.0,
                "Syllables": [
                  {"Text": "beau", "StartTime": 1.0, "EndTime": 1.4, "IsPartOfWord": true},
                  {"Text": "tiful", "StartTime": 1.4, "EndTime": 2.0, "IsPartOfWord": false},
                  {"Text": "sky", "StartTime": 2.1, "EndTime": 3.0, "IsPartOfWord": false}
                ]
              },
              "Background": [
                {
                  "StartTime": 2.5,
                  "EndTime": 3.6,
                  "Syllables": [
                    {"Text": "yeah", "StartTime": 2.5, "EndTime": 3.6, "IsPartOfWord": false}
                  ]
                }
              ]
            }
          ]
        }
      }
      ''';
      final lines = parseJsonLyrics(spicyJson);
      expect(lines.length, 1);
      expect(lines.first.oppositeAligned, isTrue);
      expect(lines.first.text, 'beautiful sky');
      expect(lines.first.syllables!.length, 3);
      expect(lines.first.syllables![0].partOfWord, isTrue);
      expect(lines.first.syllables![1].partOfWord, isFalse);
      expect(lines.first.effectiveEndTime, closeTo(3.6, 0.01));
      expect(lines.first.backgroundVocals.length, 1);
      expect(lines.first.backgroundVocals.first.text, 'yeah');
    });
  });

  group('AuraAudioHandler 5-platform MediaItem & artUri', () {
    test('builds valid file:// artUri only for existing artwork files', () async {
      final tempDir = await Directory.systemTemp.createTemp('auraplayer_art_');
      try {
        final artFile = File('${tempDir.path}/cover.png');
        await artFile.writeAsBytes([0x89, 0x50, 0x4E, 0x47]);

        final validUri = AuraAudioHandler.buildValidArtUri(artFile.path);
        expect(validUri, isNotNull);
        expect(validUri!.scheme, 'file');

        final missingUri =
            AuraAudioHandler.buildValidArtUri('${tempDir.path}/missing.png');
        expect(missingUri, isNull);

        final handler = AuraAudioHandler();
        final track = Track(
          path: '/music/test.mp3',
          title: 'Midnight',
          artists: const ['Daft Punk'],
          album: 'Discovery',
          duration: 240.0,
          artworkPath: artFile.path,
        );
        handler.syncMediaItem(track);
        expect(handler.mediaItem.value?.title, 'Midnight');
        expect(handler.mediaItem.value?.artUri?.scheme, 'file');

        handler.syncPlaybackState(
          isPlaying: true,
          position: const Duration(seconds: 12),
          hasQueue: true,
          queueIndex: 0,
        );
        expect(handler.playbackState.value.playing, isTrue);
        expect(handler.playbackState.value.androidCompactActionIndices, [0, 1, 2]);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('SQLite AppDatabase & PlaybackController', () {
    late AppDatabase db;

    setUp(() async {
      sqfliteFfiInit();
      db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('persists tracks, favorites, and enforces queue uniqueness', () async {
      const t1 = Track(
        path: '/music/a.mp3',
        title: 'Song A',
        artists: ['Artist 1'],
        album: 'Album X',
        duration: 180,
      );
      const t2 = Track(
        path: '/music/b.flac',
        title: 'Song B',
        artists: ['Artist 2'],
        album: 'Album Y',
        duration: 210,
      );
      await db.upsertTracks([t1, t2]);

      final stored = await db.getAllTracks();
      expect(stored.length, 2);

      final favAdded = await db.toggleFavorite(t1.path);
      expect(favAdded, isTrue);

      final byPath = {for (final t in stored) t.path: t};
      final controller = PlaybackController(
        database: db,
        trackLookup: (p) => byPath[p],
        osMediaControls: NoopOsMediaControls(),
        enableNativeAudio: false,
      );
      await controller.initialize();

      await controller.playAll([t1.path, t2.path]);
      expect(controller.state.queue, [t1.path, t2.path]);

      // Adding an already-queued track moves it instead of duplicating.
      await controller.addToQueue(t1.path);
      expect(controller.state.queue.length, 2);

      await controller.dispose();
    });

    test(
        'toggling Shuffle ON and OFF preserves active track, metadata, isPlaying, and position',
        () async {
      final tracks = List<Track>.generate(
        10,
        (i) => Track(
          path: '/music/track_$i.mp3',
          title: 'Track $i',
          artists: ['Artist $i'],
          album: 'Album $i',
          artworkPath: '/art/cover_$i.png',
          duration: 200,
        ),
      );
      await db.upsertTracks(tracks);
      final byPath = {for (final t in tracks) t.path: t};

      final controller = PlaybackController(
        database: db,
        trackLookup: (p) => byPath[p],
        osMediaControls: NoopOsMediaControls(),
        enableNativeAudio: false,
      );
      await controller.initialize();

      final originalPaths = tracks.map((t) => t.path).toList();
      final target = tracks[2]; // Track #3
      await controller.playAll(originalPaths, startTrackPath: target.path);
      await controller.seek(45.0);

      expect(controller.state.currentTrackPath, target.path);
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.positionSeconds, closeTo(45.0, 0.01));
      expect(controller.state.queueIndex, 2);

      // Toggle Shuffle ON
      await controller.setShuffleEnabled(true);
      expect(controller.state.shuffle, isTrue);
      expect(controller.state.currentTrackPath, target.path);
      expect(byPath[controller.state.currentTrackPath]!.title, target.title);
      expect(
        byPath[controller.state.currentTrackPath]!.artistsDisplay,
        target.artistsDisplay,
      );
      expect(
        byPath[controller.state.currentTrackPath]!.artworkPath,
        target.artworkPath,
      );
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.positionSeconds, closeTo(45.0, 0.01));
      expect(controller.state.queueIndex, 0);
      expect(controller.state.queue.first, target.path);
      expect(controller.state.queue.length, 10);

      // Advancing to Next must play exact queue[1] (single source of truth)
      final expectedNextPath = controller.state.queue[1];
      await controller.nextTrack();
      expect(controller.state.queueIndex, 1);
      expect(controller.state.currentTrackPath, expectedNextPath);
      expect(
        byPath[controller.state.currentTrackPath]!.title,
        byPath[expectedNextPath]!.title,
      );

      // Return to Track #3 at 0:45, then toggle Shuffle OFF
      await controller.previousTrack();
      await controller.seek(45.0);
      await controller.setShuffleEnabled(false);
      expect(controller.state.shuffle, isFalse);
      expect(controller.state.currentTrackPath, target.path);
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.positionSeconds, closeTo(45.0, 0.01));
      expect(controller.state.queue, originalPaths);
      expect(controller.state.queueIndex, 2);

      await controller.dispose();
    });
  });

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
      expect(find.byType(NavigationBar), findsNothing);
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

      // Bottom NavigationBar has Genres, no Settings
      expect(find.byType(NavigationBar), findsOneWidget);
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

        final (db, container) = await createPlayingHarness();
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

        final (db, container) = await createPlayingHarness();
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
        expect(find.text('Midnight Echo'), findsOneWidget);
        expect(find.byKey(const Key('fs_seek_slider')), findsOneWidget);
        expect(find.byKey(const Key('fs_transport_row')), findsOneWidget);

        // Tap Lyrics -> ONLY artwork fades out (opacity 0.0) and Lyrics fades in (opacity 1.0); bottom controls stay visible.
        await tester.tap(find.byKey(const Key('fs_lyrics_button')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(mobileArtworkOpacity().opacity, 0.0);
        expect(mobileLyricsOpacity().opacity, 1.0);
        expect(mobileQueueOpacity().opacity, 0.0);
        expect(find.text('Midnight Echo'), findsOneWidget);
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

  group('Next Track / Queue Index Synchronization', () {
    test('nextTrack() advances queueIndex from 0 -> 1 -> 2 without sticking on 0', () async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );

      final t1 = Track(
        path: 'C:/music/seq_1.mp3',
        title: 'Track One',
        artists: const ['Artist'],
        album: 'Album',
        duration: 120.0,
      );
      final t2 = Track(
        path: 'C:/music/seq_2.mp3',
        title: 'Track Two',
        artists: const ['Artist'],
        album: 'Album',
        duration: 130.0,
      );
      final t3 = Track(
        path: 'C:/music/seq_3.mp3',
        title: 'Track Three',
        artists: const ['Artist'],
        album: 'Album',
        duration: 140.0,
      );
      await db.upsertTracks([t1, t2, t3]);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      container.read(libraryProvider);
      for (var i = 0; i < 20; i++) {
        if (container.read(libraryProvider).isInitialized) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      final ctrl = container.read(playbackControllerProvider);
      await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t1.path);
      expect(container.read(playbackStateProvider).queueIndex, 0);
      expect(container.read(playbackStateProvider).currentTrackPath, t1.path);

      await ctrl.nextTrack();
      expect(container.read(playbackStateProvider).queueIndex, 1);
      expect(container.read(playbackStateProvider).currentTrackPath, t2.path);

      await ctrl.nextTrack();
      expect(container.read(playbackStateProvider).queueIndex, 2);
      expect(container.read(playbackStateProvider).currentTrackPath, t3.path);
    });

    test('persists & restores queue, track, modes, volume, and 01:45 position in paused state', () async {
      sqfliteFfiInit();
      final db = AppDatabase();
      await db.open(
        overridePath: inMemoryDatabasePath,
        customFactory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final t1 = Track(
        path: 'C:/music/restore_1.mp3',
        title: 'Restore One',
        artists: const ['Artist'],
        album: 'Album',
        duration: 210.0,
      );
      final t2 = Track(
        path: 'C:/music/restore_2.mp3',
        title: 'Restore Two',
        artists: const ['Artist'],
        album: 'Album',
        duration: 240.0,
      );
      final t3 = Track(
        path: 'C:/music/restore_3.mp3',
        title: 'Restore Three',
        artists: const ['Artist'],
        album: 'Album',
        duration: 195.0,
      );
      await db.upsertTracks([t1, t2, t3]);

      final container1 = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      container1.read(libraryProvider);
      for (var i = 0; i < 20; i++) {
        if (container1.read(libraryProvider).isInitialized) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      final ctrl1 = container1.read(playbackControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await ctrl1.playAll([t1.path, t2.path, t3.path], startTrackPath: t2.path);
      await ctrl1.seek(105.0); // 01:45
      await ctrl1.setShuffleEnabled(true);
      await ctrl1.setRepeatMode(AuraRepeatMode.all);
      await ctrl1.setVolume(0.55);
      await ctrl1.saveSessionNow();
      final savedQueue = List<String>.of(
        container1.read(playbackStateProvider).queue,
      );
      container1.dispose();

      // Simulate cold app restart using the same SQLite DB.
      final container2 = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container2.dispose);

      final sub = container2.listen(playbackStateProvider, (_, _) {});
      addTearDown(sub.close);
      final ctrl2 = container2.read(playbackControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final restored = container2.read(playbackStateProvider);
      expect(restored.queue, savedQueue);
      expect(restored.currentTrackPath, t2.path);
      expect(restored.positionSeconds, closeTo(105.0, 0.01));
      expect(restored.shuffle, isTrue);
      expect(restored.repeatMode, AuraRepeatMode.all);
      expect(restored.volume, closeTo(0.55, 0.01));
      expect(restored.isPlaying, isFalse);

      // Pressing Play resumes from 01:45 (not 0:00).
      await ctrl2.play();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final resumed = container2.read(playbackStateProvider);
      expect(resumed.isPlaying, isTrue);
      expect(resumed.positionSeconds, closeTo(105.0, 0.01));
    });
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
