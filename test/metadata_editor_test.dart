import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/artist_splitter.dart';
import 'package:auraplayer/core/lyrics/lyrics_storage_service.dart';
import 'package:auraplayer/core/metadata/embedded_metadata_writer.dart';
import 'package:auraplayer/core/metadata/pending_tag_write_service.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/library_groups.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/metadata/metadata_editor_modal.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Multi-Artist / Genre Semicolon Standard & EmbeddedMetadataWriter', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_meta_test_');
      PendingTagWriteService.clearMemoryCache();
    });

    tearDown(() async {
      PendingTagWriteService.clearMemoryCache();
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    test(
      'preserves &, /, and , inside semicolon-delimited or user-edited artist and genre tags',
      () {
        const defaultSeps = [';', ',', '&', '/', 'feat.', 'ft.'];

        // Semicolon present -> ONLY split on ';', never on '&' or '/'
        expect(
          splitArtists('Simon & Garfunkel; AC/DC', defaultSeps),
          ['Simon & Garfunkel', 'AC/DC'],
        );

        // userEdited == true -> ONLY split on ';', preserving comma in name
        expect(
          splitArtists('Tyler, The Creator', defaultSeps, userEdited: true),
          ['Tyler, The Creator'],
        );

        // Genre semicolon / user-edited standard
        expect(
          splitGenres('Rap/Hip Hop; R&B, Soul', userEdited: true),
          ['Rap/Hip Hop', 'R&B, Soul'],
        );
      },
    );

    test(
      'EmbeddedMetadataWriter preserves existing embedded lyrics on MP3 & FLAC and merges deferred PendingTagWriteService edits',
      () async {
        // 1. Real MP3 with existing embedded lyrics
        final mp3Path = p.join(tempRoot.path, 'preserve.mp3');
        await File(mp3Path).writeAsBytes(
          buildMinimalTaggedMp3(
            title: 'Old Title',
            artist: 'Old Artist',
            album: 'Old Album',
          ),
        );
        final lyrRes = await LyricsStorageService.writeEmbeddedLyrics(
          mp3Path,
          '[00:01.00] Keep these lyrics',
        );
        expect(lyrRes.success, isTrue);

        // Apply metadata-only patch -> embedded lyrics MUST remain intact
        EmbeddedMetadataWriter.write(
          File(mp3Path),
          const MetadataPatch(
            title: 'New Title',
            artists: ['Simon & Garfunkel', 'AC/DC'],
            album: 'New Album',
            genres: ['Rock', 'Folk/Acoustic'],
            year: '2026',
            updateTrackNumber: true,
            trackNumber: 3,
            updateDiscNumber: true,
            discNumber: 1,
          ),
        );

        final mp3Meta = readMetadata(File(mp3Path), getImage: false);
        expect(mp3Meta.title, 'New Title');
        expect(mp3Meta.artist, 'Simon & Garfunkel; AC/DC');
        expect(mp3Meta.album, 'New Album');
        expect(mp3Meta.trackNumber, 3);
        expect(mp3Meta.lyrics?.trim(), '[00:01.00] Keep these lyrics');

        // 2. Real FLAC deferred queue: enqueue metadata + embedded lyrics,
        // verify immediate memory lyrics, then flush to disk cleanly.
        final flacPath = p.join(tempRoot.path, 'deferred.flac');
        await File(flacPath).writeAsBytes(_buildMinimalFlac());
        final db = await openTestDatabase(
          tracks: [
            Track(
              path: flacPath,
              title: 'Before',
              artists: const ['Before Artist'],
              album: 'Before Album',
            ),
          ],
        );

        await PendingTagWriteService.enqueue(
          db,
          flacPath,
          const MetadataPatch(
            title: 'Deferred FLAC',
            artists: ['Tyler, The Creator', 'Frank Ocean'],
          ),
        );
        await PendingTagWriteService.enqueue(
          db,
          flacPath,
          const MetadataPatch(
            updateEmbeddedLyrics: true,
            embeddedLyrics: '[00:02.00] Deferred lyrics line',
          ),
        );

        // In-memory embedded lyrics visible immediately before flush
        expect(
          await LyricsStorageService.readEmbeddedRaw(flacPath),
          '[00:02.00] Deferred lyrics line',
        );

        // Flush to disk -> both merged edits persist and pending row clears
        final flushed = await PendingTagWriteService.flushPath(db, flacPath);
        expect(flushed, isTrue);
        expect(await db.getPendingTagWrite(flacPath), isNull);

        final flacMeta = readMetadata(File(flacPath), getImage: false);
        expect(flacMeta.title, 'Deferred FLAC');
        expect(flacMeta.artist, 'Tyler, The Creator; Frank Ocean');
        expect(flacMeta.lyrics?.trim(), '[00:02.00] Deferred lyrics line');
      },
    );
  });

  group('Edit Metadata Modal (Desktop & Mobile)', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_meta_ui_');
      PendingTagWriteService.clearMemoryCache();
    });

    tearDown(() async {
      PendingTagWriteService.clearMemoryCache();
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets(
      'Chip input preserves comma/ampersand, supports manual Split, and saving active track updates UI immediately while enqueueing deferred write',
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final mp3Path = p.join(tempRoot.path, 'active_meta.mp3');
        File(mp3Path).writeAsBytesSync(
          buildMinimalTaggedMp3(
            title: 'Original Song',
            artist: 'Artist A & Artist B',
            album: 'Original Album',
          ),
        );

        final track = Track(
          path: mp3Path,
          title: 'Original Song',
          artists: const ['Artist A & Artist B'],
          album: 'Original Album',
          albumArtists: const ['Artist A & Artist B'],
          genre: 'Pop',
          duration: 180,
        );
        final db = await openTestDatabase(tracks: [track]);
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
              .playAll([mp3Path], shuffle: false);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildAuraTheme('dark'),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: FilledButton(
                      key: const Key('open_meta_btn'),
                      onPressed: () =>
                          showMetadataEditorModal(ctx, track: track),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open on Mobile -> opaque full-screen route
        await tester.tap(find.byKey(const Key('open_meta_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('metadata_editor_mobile_scaffold')),
          findsOneWidget,
        );

        // Existing chip "Artist A & Artist B" shows optional Split button
        final artistSplitBtn = find.descendant(
          of: find.byKey(const Key('metadata_artists_chip_0')),
          matching: find.text('Split'),
        );
        expect(artistSplitBtn, findsOneWidget);
        await tester.tap(artistSplitBtn);
        await tester.pumpAndSettle();
        expect(find.text('Artist A'), findsOneWidget);
        expect(find.text('Artist B'), findsOneWidget);

        // Typing "Tyler, The Creator" + tapping '+' keeps it as ONE chip
        await tester.enterText(
          find.byKey(const Key('metadata_artists_input')),
          'Tyler, The Creator',
        );
        await tester.tap(find.byKey(const Key('metadata_artists_add_button')));
        await tester.pumpAndSettle();
        expect(find.text('Tyler, The Creator'), findsOneWidget);

        // Edit Title and Save -> updates provider immediately & queues deferred write
        await tester.enterText(
          find.byKey(const Key('metadata_title_field')),
          'Edited Active Title',
        );
        await tester.tap(find.byKey(const Key('metadata_editor_save_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        final updated = container.read(libraryProvider).trackByPath(mp3Path);
        expect(updated?.title, 'Edited Active Title');
        expect(updated?.isMetadataUserEdited, isTrue);
        expect(
          updated?.artists,
          containsAll(['Artist A', 'Artist B', 'Tyler, The Creator']),
        );

        // Pending write queued because track was actively playing!
        final pending = await tester.runAsync(
          () => db.getPendingTagWrite(mp3Path),
        );
        expect(pending, isNotNull);
        expect(pending?['title'], 'Edited Active Title');
      },
    );
  });
}

Uint8List _buildMinimalFlac() {
  final out = BytesBuilder();
  out.add(const [0x66, 0x4C, 0x61, 0x43]);
  final streamInfo = Uint8List(34);
  streamInfo[10] = 0x0A;
  streamInfo[11] = 0xC4;
  streamInfo[12] = 0x42;
  streamInfo[13] = 0xF0;
  out.add([0x00, 0x00, 0x00, 34]);
  out.add(streamInfo);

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
  final comments = [utf8.encode('TITLE=Before')];
  addLE32(comments.length);
  for (final c in comments) {
    addLE32(c.length);
    vc.add(c);
  }
  final vcBytes = vc.takeBytes();
  out.add([
    0x84,
    (vcBytes.length >> 16) & 0xFF,
    (vcBytes.length >> 8) & 0xFF,
    vcBytes.length & 0xFF,
  ]);
  out.add(vcBytes);
  out.add(Uint8List(128));
  return out.takeBytes();
}
