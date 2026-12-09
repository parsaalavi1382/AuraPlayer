import 'dart:convert';
import 'dart:typed_data';

import 'package:auraplayer/core/database/app_database.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/main.dart';
import 'package:auraplayer/models/track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Configures the test viewport size with `devicePixelRatio = 1.0` and
/// registers automatic teardown.
void setTestViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Opens an isolated in-memory [AppDatabase], seeds optional [tracks], and
/// registers `db.close` on teardown.
Future<AppDatabase> openTestDatabase({
  List<Track> tracks = const [],
  bool registerTearDown = true,
}) async {
  sqfliteFfiInit();
  final db = AppDatabase();
  await db.open(
    overridePath: inMemoryDatabasePath,
    customFactory: databaseFactoryFfiNoIsolate,
  );
  if (registerTearDown) {
    addTearDown(db.close);
  }
  if (tracks.isNotEmpty) {
    await db.upsertTracks(tracks);
  }
  return db;
}

/// Pumps [AuraPlayerApp] backed by [db] with native audio disabled.
Future<void> pumpAuraPlayerApp(
  WidgetTester tester,
  AppDatabase db, {
  ProviderContainer? container,
}) async {
  if (container != null) {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AuraPlayerApp(),
      ),
    );
  } else {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
        child: const AuraPlayerApp(),
      ),
    );
  }
  await tester.pumpAndSettle();
}

/// Creates a seeded in-memory DB + initialized [ProviderContainer] with an
/// active playback queue positioned at `68.0s` (`1:08`).
Future<(AppDatabase, ProviderContainer)> createPlayingHarness() async {
  final db = await openTestDatabase(
    registerTearDown: false,
    tracks: const [
      Track(
        path: 'C:/music/fs_track_1.mp3',
        title: 'Midnight Echo',
        artists: ['Aura Artist'],
        album: 'Nightfall',
        duration: 202.0,
      ),
      Track(
        path: 'C:/music/fs_track_2.mp3',
        title: 'Dawn Horizon',
        artists: ['Aura Artist'],
        album: 'Nightfall',
        duration: 185.0,
      ),
    ],
  );

  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      enableNativeAudioProvider.overrideWithValue(false),
    ],
  );
  container.read(libraryProvider);
  for (var i = 0; i < 20; i++) {
    if (container.read(libraryProvider).isInitialized) break;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final ctrl = container.read(playbackControllerProvider);
  await ctrl.playAll(
    const ['C:/music/fs_track_1.mp3', 'C:/music/fs_track_2.mp3'],
    startTrackPath: 'C:/music/fs_track_1.mp3',
  );
  await ctrl.seek(68.0);
  return (db, container);
}

/// Builds a minimal valid ID3v2.3 tagged MP3 with an embedded 1x1 PNG cover.
Uint8List buildMinimalTaggedMp3({
  required String title,
  required String artist,
  required String album,
}) {
  final pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
  );

  List<int> textFrame(String id, String value) {
    final encoded = utf8.encode(value);
    final payload = <int>[0x03, ...encoded];
    return _id3v23Frame(id, payload);
  }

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
