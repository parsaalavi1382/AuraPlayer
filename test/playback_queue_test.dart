import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:auraplayer/core/audio/aura_audio_handler.dart';
import 'package:auraplayer/core/audio/os_media_controls.dart';
import 'package:auraplayer/core/database/app_database.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/core/services/file_deletion_service.dart';
import 'package:auraplayer/models/player_state_model.dart';
import 'package:auraplayer/models/playlist.dart';
import 'package:auraplayer/models/track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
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
        expect(handler.playbackState.value.androidCompactActionIndices, [1, 2, 3]);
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

    test(
      'deleteTrackFilesFromDevice preserves state on cancel and cleans DB, playlists, Favorites, and Queue on confirmed delete',
      () async {
        sqfliteFfiInit();
        final db = AppDatabase();
        await db.open(
          overridePath: inMemoryDatabasePath,
          customFactory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(() async {
          FileDeletionService.testOverride = null;
          await db.close();
        });

        final t1 = Track(
          path: 'C:/music/del_1.mp3',
          title: 'Del One',
          artists: const ['Artist'],
          album: 'Album',
          duration: 180.0,
        );
        final t2 = Track(
          path: 'C:/music/del_2.mp3',
          title: 'Del Two',
          artists: const ['Artist'],
          album: 'Album',
          duration: 200.0,
        );
        await db.upsertTracks([t1, t2]);
        await db.toggleFavorite(t1.path);
        await db.upsertPlaylist(
          Playlist(
            id: 'pl_del',
            name: 'Delete Mix',
            trackPaths: [t1.path, t2.path],
            addedTrackPaths: [t1.path, t2.path],
          ),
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

        final ctrl = container.read(playbackControllerProvider);
        await ctrl.playAll([t1.path, t2.path], startTrackPath: t1.path);
        expect(container.read(playbackStateProvider).currentTrackPath, t1.path);

        // 1. Cancelled deletion (e.g. Android MediaStore dialog cancelled) keeps everything intact
        FileDeletionService.testOverride = (_) async =>
            const FileDeletionResult(cancelled: true);
        final cancelRes = await container
            .read(libraryProvider.notifier)
            .deleteTrackFilesFromDevice([t1.path]);
        expect(cancelRes.cancelled, isTrue);
        expect(container.read(libraryProvider).tracks.length, 2);
        expect(container.read(libraryProvider).favoritePaths, contains(t1.path));

        // 2. Confirmed deletion of active track removes from DB, playlists, Favorites, and skips to t2
        FileDeletionService.testOverride = (paths) async =>
            FileDeletionResult(deletedPaths: paths);
        final okRes = await container
            .read(libraryProvider.notifier)
            .deleteTrackFilesFromDevice([t1.path]);
        expect(okRes.deletedPaths, [t1.path]);
        expect(container.read(libraryProvider).tracks.map((t) => t.path), [t2.path]);
        expect(container.read(libraryProvider).favoritePaths, isEmpty);
        final plAfter = await db.getPlaylist('pl_del');
        expect(plAfter?.trackPaths, [t2.path]);
        expect(container.read(playbackStateProvider).queue, [t2.path]);
        expect(container.read(playbackStateProvider).currentTrackPath, t2.path);

        // 3. Deleting the last remaining track clears queue and currentTrackPath (hides MiniPlayer)
        await container
            .read(libraryProvider.notifier)
            .deleteTrackFilesFromDevice([t2.path]);
        expect(container.read(libraryProvider).tracks, isEmpty);
        expect(container.read(playbackStateProvider).queue, isEmpty);
        expect(container.read(playbackStateProvider).currentTrackPath, isNull);
      },
    );

    test(
      'External missing-track recovery traverses forward, preserves Playing vs Paused, obeys Repeat Off/One/All, and prunes session restore',
      () async {
        sqfliteFfiInit();
        final db = AppDatabase();
        await db.open(
          overridePath: inMemoryDatabasePath,
          customFactory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(db.close);

        final t1 = Track(
          path: 'C:/music/rec_1.mp3',
          title: 'Rec One',
          artists: const ['Artist'],
          album: 'Album',
          duration: 180.0,
        );
        final t2 = Track(
          path: 'C:/music/rec_2.mp3',
          title: 'Rec Two',
          artists: const ['Artist'],
          album: 'Album',
          duration: 190.0,
        );
        final t3 = Track(
          path: 'C:/music/rec_3.mp3',
          title: 'Rec Three',
          artists: const ['Artist'],
          album: 'Album',
          duration: 200.0,
        );
        await db.upsertTracks([t1, t2, t3]);

        final existing = <String>{t1.path, t2.path, t3.path};
        final tracksByPath = <String, Track>{
          t1.path: t1,
          t2.path: t2,
          t3.path: t3,
        };

        final backendReloads = <(String, bool)>[];
        var backendStopCount = 0;

        final ctrl = PlaybackController(
          database: db,
          trackLookup: (path) => tracksByPath[path],
          enableNativeAudio: false,
          fileExistsOverride: (path) async => existing.contains(path),
          onBackendReloadForTest: (path, {required bool autoPlay}) async {
            backendReloads.add((path, autoPlay));
          },
          onBackendStopForTest: () async {
            backendStopCount++;
          },
        );
        addTearDown(ctrl.dispose);
        await ctrl.initialize();

        // 0. Non-active track deletion prunes queue WITHOUT triggering backend reload or stop
        await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t1.path);
        existing.remove(t2.path);
        await ctrl.handleDeletedTracks([t2.path]);
        expect(ctrl.state.currentTrackPath, t1.path);
        expect(ctrl.state.queue, [t1.path, t3.path]);
        expect(backendReloads, isEmpty);
        expect(backendStopCount, 0);

        // 1. Paused active track + next track both deleted -> skips forward to t3 at 0:00, stays PAUSED, forces backend reload(autoPlay: false)
        existing.add(t2.path);
        await db.upsertTracks([t1, t2, t3]);
        await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t1.path);
        await ctrl.pause();
        expect(ctrl.state.isPlaying, isFalse);

        existing.remove(t1.path);
        existing.remove(t2.path);
        await ctrl.handleDeletedTracks([t1.path]);
        expect(ctrl.state.currentTrackPath, t3.path);
        expect(ctrl.state.queue, [t3.path]);
        expect(ctrl.state.positionSeconds, 0.0);
        expect(ctrl.state.isPlaying, isFalse);
        expect(backendReloads.last, (t3.path, false));

        // 2. Repeat Off at end of queue does NOT wrap -> enters clean empty-queue state & calls backend stop()
        existing.addAll([t1.path, t2.path, t3.path]);
        await db.upsertTracks([t1, t2, t3]);
        await ctrl.setRepeatMode(AuraRepeatMode.off);
        await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t3.path);
        existing.remove(t3.path);
        await ctrl.handleDeletedTracks([t3.path]);
        expect(ctrl.state.queue, isEmpty);
        expect(ctrl.state.currentTrackPath, isNull);
        expect(ctrl.state.isPlaying, isFalse);
        expect(backendStopCount, 1);

        // 3. Repeat One at end of queue does NOT wrap -> enters clean empty-queue state & calls backend stop()
        existing.add(t3.path);
        await db.upsertTracks([t1, t2, t3]);
        await ctrl.setRepeatMode(AuraRepeatMode.one);
        await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t3.path);
        existing.remove(t3.path);
        await ctrl.handleDeletedTracks([t3.path]);
        expect(ctrl.state.queue, isEmpty);
        expect(ctrl.state.currentTrackPath, isNull);
        expect(backendStopCount, 2);

        // 4. Repeat All at end of queue wraps around to t1 (or skips missing t1 -> t2) preserving PLAYING & forces backend reload(autoPlay: true)
        existing
          ..clear()
          ..addAll([t2.path, t3.path]);
        await db.upsertTracks([t1, t2, t3]);
        await ctrl.setRepeatMode(AuraRepeatMode.all);
        await ctrl.playAll([t1.path, t2.path, t3.path], startTrackPath: t3.path);
        expect(ctrl.state.isPlaying, isTrue);
        existing.remove(t3.path);
        await ctrl.handleDeletedTracks([t3.path]);
        expect(ctrl.state.currentTrackPath, t2.path);
        expect(ctrl.state.queue, [t2.path]);
        expect(ctrl.state.positionSeconds, 0.0);
        expect(ctrl.state.isPlaying, isTrue);
        expect(backendReloads.last, (t2.path, true));

        // 5. Startup session restore prunes missing active track -> loads first valid track PAUSED at 0:00
        await db.upsertTracks([t1, t2, t3]);
        await db.savePlayerState(
          SavedPlayerState(
            currentTrackPath: t1.path,
            positionSeconds: 75.0,
            queue: [t1.path, t2.path, t3.path],
            originalQueue: [t1.path, t2.path, t3.path],
            queueIndex: 0,
          ),
        );
        existing
          ..clear()
          ..add(t3.path);
        final ctrlRestore = PlaybackController(
          database: db,
          trackLookup: (path) => tracksByPath[path],
          enableNativeAudio: false,
          fileExistsOverride: (path) async => existing.contains(path),
        );
        addTearDown(ctrlRestore.dispose);
        await ctrlRestore.initialize();
        expect(ctrlRestore.state.queue, [t3.path]);
        expect(ctrlRestore.state.currentTrackPath, t3.path);
        expect(ctrlRestore.state.positionSeconds, 0.0);
        expect(ctrlRestore.state.isPlaying, isFalse);
      },
    );

    test(
      'Expanded hi-res extensions, iOS AVPlayer guard, and exclusiveAudioMode persistence work cleanly',
      () async {
        // Desktop / Android supports all expanded hi-res extensions
        for (final ext in [
          '.mp3',
          '.flac',
          '.m4a',
          '.wav',
          '.ogg',
          '.opus',
          '.aac',
          '.aiff',
          '.aif',
          '.wv',
          '.ape',
          '.dsf',
          '.dff',
        ]) {
          expect(
            isAudioExtensionSupportedOnPlatform(ext, isIos: false),
            isTrue,
            reason: '$ext should be supported on Desktop/Android',
          );
        }

        // iOS allows AVPlayer-native formats and guards unsupported containers
        for (final ext in ['.flac', '.m4a', '.wav', '.mp3', '.aac', '.aiff', '.aif']) {
          expect(isAudioExtensionSupportedOnPlatform(ext, isIos: true), isTrue);
        }
        for (final ext in ['.ogg', '.opus', '.wv', '.ape', '.dsf', '.dff']) {
          expect(isAudioExtensionSupportedOnPlatform(ext, isIos: true), isFalse);
        }

        // AppSettings exclusiveAudioMode defaults to false and persists cleanly
        sqfliteFfiInit();
        final db = AppDatabase();
        await db.open(
          overridePath: inMemoryDatabasePath,
          customFactory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(db.close);

        final initial = await db.loadSettings();
        expect(initial.exclusiveAudioMode, isFalse);

        await db.saveSettings(initial.copyWith(exclusiveAudioMode: true));
        final reloaded = await db.loadSettings();
        expect(reloaded.exclusiveAudioMode, isTrue);
      },
    );

    test(
      'AuraAudioHandler exposes 5-button MediaStyle layout [Shuffle, Prev, Play/Pause, Next, Repeat], compact indices [1,2,3], and state-synced custom actions',
      () async {
        sqfliteFfiInit();
        final db = AppDatabase();
        await db.open(
          overridePath: inMemoryDatabasePath,
          customFactory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(db.close);

        final tempDir =
            await Directory.systemTemp.createTemp('aura_handler_controls_');
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final trackFile = File('${tempDir.path}/song.flac')
          ..writeAsBytesSync([0x66, 0x4C, 0x61, 0x43]);
        final track = Track(
          path: trackFile.path,
          title: 'Song',
          artists: const ['Artist'],
          album: 'Album',
        );
        await db.upsertTracks([track]);

        final handler = AuraAudioHandler();
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            auraAudioHandlerProvider.overrideWithValue(handler),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(playbackControllerProvider);
        await ctrl.playAll([track.path], startTrackPath: track.path);

        // Verify exact 5-button order and compact indices [1, 2, 3]
        final state1 = handler.playbackState.value;
        expect(state1.controls.length, 5);
        expect(state1.controls[0].androidIcon, 'drawable/ic_shuffle_off');
        expect(state1.controls[1], MediaControl.skipToPrevious);
        expect(state1.controls[2], MediaControl.pause);
        expect(state1.controls[3], MediaControl.skipToNext);
        expect(state1.controls[4].androidIcon, 'drawable/ic_repeat_off');
        expect(state1.androidCompactActionIndices, const [1, 2, 3]);

        // Tapping Shuffle custom action toggles shuffle ON and updates icon
        await handler.customAction(AuraAudioHandler.kActionToggleShuffle);
        expect(ctrl.state.shuffle, isTrue);
        expect(
          handler.playbackState.value.controls[0].androidIcon,
          'drawable/ic_shuffle_on',
        );

        // Tapping Repeat custom action cycles off -> all -> one -> off
        await handler.customAction(AuraAudioHandler.kActionCycleRepeat);
        expect(ctrl.state.repeatMode, AuraRepeatMode.all);
        expect(
          handler.playbackState.value.controls[4].androidIcon,
          'drawable/ic_repeat_all',
        );

        await handler.customAction(AuraAudioHandler.kActionCycleRepeat);
        expect(ctrl.state.repeatMode, AuraRepeatMode.one);
        expect(
          handler.playbackState.value.controls[4].androidIcon,
          'drawable/ic_repeat_one',
        );

        await handler.customAction(AuraAudioHandler.kActionCycleRepeat);
        expect(ctrl.state.repeatMode, AuraRepeatMode.off);
        expect(
          handler.playbackState.value.controls[4].androidIcon,
          'drawable/ic_repeat_off',
        );

        // Verify required Android vector drawables & notification icon exist
        for (final name in [
          'ic_shuffle_off.xml',
          'ic_shuffle_on.xml',
          'ic_repeat_off.xml',
          'ic_repeat_all.xml',
          'ic_repeat_one.xml',
          'ic_notification.png',
        ]) {
          expect(
            File('android/app/src/main/res/drawable/$name').existsSync(),
            isTrue,
            reason: 'Missing Android drawable $name',
          );
        }
      },
    );

    test(
      'Audio Focus interruptions duck without pausing, auto-resume transient pause, and stay paused on permanent loss',
      () async {
        sqfliteFfiInit();
        final db = AppDatabase();
        await db.open(
          overridePath: inMemoryDatabasePath,
          customFactory: databaseFactoryFfiNoIsolate,
        );
        addTearDown(db.close);

        final tempDir =
            await Directory.systemTemp.createTemp('aura_focus_test_');
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final trackFile = File('${tempDir.path}/focus_test.flac')
          ..writeAsBytesSync([0x66, 0x4C, 0x61, 0x43]);
        final t1 = Track(
          path: trackFile.path,
          title: 'Focus Track',
          artists: const ['Artist'],
          album: 'Album',
        );
        await db.upsertTracks([t1]);

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(playbackControllerProvider);
        await ctrl.playAll([t1.path], startTrackPath: t1.path);
        expect(ctrl.state.isPlaying, isTrue);

        // 1. Incoming notification (duck) -> NEVER pauses, sets isDucked true then false
        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        expect(ctrl.state.isPlaying, isTrue);
        expect(ctrl.isDucked, isTrue);

        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        expect(ctrl.state.isPlaying, isTrue);
        expect(ctrl.isDucked, isFalse);

        // 2. Transient interruption (pause, e.g. phone call) -> pauses & auto-resumes
        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        expect(ctrl.state.isPlaying, isFalse);

        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        expect(ctrl.state.isPlaying, isTrue);

        // 3. Permanent focus loss (unknown, e.g. another media app) -> pauses & does NOT auto-resume
        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        expect(ctrl.state.isPlaying, isFalse);

        await ctrl.handleAudioInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.unknown),
        );
        expect(ctrl.state.isPlaying, isFalse);
      },
    );
  });
}
