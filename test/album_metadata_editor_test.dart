import 'dart:convert';
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/metadata/album_cover_collector.dart';
import 'package:auraplayer/core/metadata/embedded_metadata_writer.dart';
import 'package:auraplayer/core/metadata/pending_tag_write_service.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/library_groups.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/artwork_widget.dart';
import 'package:auraplayer/ui/widgets/metadata/album_metadata_editor_modal.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Edit Album Metadata (Desktop & Mobile)', () {
    late Directory tempRoot;

    // Two distinct valid 1x1 PNGs (different colors -> different SHA-1 hashes)
    final pngA = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final pngB = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_album_meta_');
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
      'collectUniqueAlbumCovers deduplicates identical covers and tracks coverless tracks',
      () async {
        final coverA = File(p.join(tempRoot.path, 'coverA.png'))
          ..writeAsBytesSync(pngA);
        final coverB = File(p.join(tempRoot.path, 'coverB.png'))
          ..writeAsBytesSync(pngB);

        final album = AlbumGroup(
          albumKey: 'mixed::artist',
          albumName: 'Mixed Album',
          albumArtists: const ['Artist'],
          year: '2024',
          tracks: [
            Track(
              path: p.join(tempRoot.path, 't1.mp3'),
              title: 'T1',
              artists: const ['Artist'],
              album: 'Mixed Album',
              hasEmbeddedArt: true,
              artworkPath: coverA.path,
            ),
            Track(
              path: p.join(tempRoot.path, 't2.mp3'),
              title: 'T2',
              artists: const ['Artist'],
              album: 'Mixed Album',
              hasEmbeddedArt: true,
              artworkPath: coverA.path,
            ),
            Track(
              path: p.join(tempRoot.path, 't3.mp3'),
              title: 'T3',
              artists: const ['Artist'],
              album: 'Mixed Album',
              hasEmbeddedArt: true,
              artworkPath: coverB.path,
            ),
            Track(
              path: p.join(tempRoot.path, 't4.mp3'),
              title: 'T4',
              artists: const ['Artist'],
              album: 'Mixed Album',
              hasEmbeddedArt: false,
            ),
          ],
        );

        final scan = await collectUniqueAlbumCovers(album);
        expect(scan.covers.length, 2);
        expect(scan.hasCoverlessTracks, isTrue);
        expect(scan.shouldShowExistingStrip, isTrue);
      },
    );

    testWidgets(
      'Desktop modal shows strictly track count & duration, keeps Existing Covers strip after Remove, shows multi-cover warning, and Save is always enabled',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
        final coverA = File(p.join(tempRoot.path, 'coverA.png'));
        final coverB = File(p.join(tempRoot.path, 'coverB.png'));
        await tester.runAsync(() async {
          await coverA.writeAsBytes(pngA);
          await coverB.writeAsBytes(pngB);
        });

        final album = AlbumGroup(
          albumKey: 'multi::artist',
          albumName: 'Multi Cover LP',
          albumArtists: const ['Artist One'],
          year: '2025',
          tracks: [
            Track(
              path: p.join(tempRoot.path, 't1.flac'),
              title: 'Track 1',
              artists: const ['Artist One'],
              album: 'Multi Cover LP',
              duration: 185,
              fileSize: 25 * 1024 * 1024,
              hasEmbeddedArt: true,
              artworkPath: coverA.path,
            ),
            Track(
              path: p.join(tempRoot.path, 't2.flac'),
              title: 'Track 2',
              artists: const ['Artist One'],
              album: 'Multi Cover LP',
              duration: 215,
              fileSize: 30 * 1024 * 1024,
              hasEmbeddedArt: true,
              artworkPath: coverB.path,
            ),
          ],
        );

        final db = await openTestDatabase(tracks: album.tracks);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enableNativeAudioProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: ThemeData.dark().copyWith(
                extensions: const [AuraPalette.dark],
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () =>
                        showAlbumMetadataEditorModal(ctx, album: album),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (find
              .byKey(const Key('album_metadata_existing_covers_section'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }

        // Header & strict FILE INFO (no format/size/path; Genre omitted)
        expect(find.text('Edit Album Metadata'), findsOneWidget);
        expect(find.text('Multi Cover LP — 2 tracks'), findsOneWidget);
        expect(find.text('2 tracks'), findsOneWidget);
        expect(find.text('6:40'), findsOneWidget);
        expect(find.textContaining('FLAC'), findsNothing);
        expect(find.textContaining('MB'), findsNothing);
        expect(find.text('Genre(s)'), findsNothing);

        // Save button is always enabled even with no edits
        final saveBtn = tester.widget<FilledButton>(
          find.byKey(const Key('album_metadata_editor_save_button')),
        );
        expect(saveBtn.onPressed, isNotNull);

        // Existing Covers strip & multi-cover warning visible
        expect(
          find.byKey(const Key('album_metadata_existing_covers_section')),
          findsOneWidget,
        );
        expect(
          find.textContaining('discard the other existing track covers'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('album_existing_cover_check_0')),
          findsOneWidget,
        );

        // Tap Remove -> shows DefaultDiscPlaceholder & Cover Size: None,
        // unchecks thumbnails, BUT Existing Covers strip stays visible!
        await tester.tap(
          find.byKey(const Key('album_metadata_remove_cover_button')),
        );
        await tester.pump();

        expect(find.byType(DefaultDiscPlaceholder), findsOneWidget);
        expect(find.text('Cover Size: None'), findsOneWidget);
        expect(
          find.byKey(const Key('album_metadata_existing_covers_section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('album_existing_cover_check_0')),
          findsNothing,
        );
        expect(
          find.textContaining('remove all existing track covers'),
          findsOneWidget,
        );

        // User can change their mind and re-select the second existing cover
        await tester.tap(find.byKey(const Key('album_existing_cover_1')));
        await tester.pump();
        expect(
          find.byKey(const Key('album_existing_cover_check_1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'saveAlbumMetadata unifies Album/AlbumArtists/Year/Cover across all tracks, preserves per-track tags, and defers playing track',
      (tester) async {
        final mp3Playing = p.join(tempRoot.path, 't1_playing.mp3');
        final mp3Idle = p.join(tempRoot.path, 't2_idle.mp3');
        final coverFile = File(p.join(tempRoot.path, 'unified.png'));

        await tester.runAsync(() async {
          await coverFile.writeAsBytes(pngA);
          await File(mp3Playing).writeAsBytes(
            buildMinimalTaggedMp3(
              title: 'Track One',
              artist: 'Guest A',
              album: 'Old Album',
            ),
          );
          await File(mp3Idle).writeAsBytes(
            buildMinimalTaggedMp3(
              title: 'Track Two',
              artist: 'Guest B',
              album: 'Old Album',
            ),
          );
          // Write individual genre/trackNumber to idle track to ensure preservation
          EmbeddedMetadataWriter.write(
            File(mp3Idle),
            const MetadataPatch(
              genres: ['Jazz'],
              updateTrackNumber: true,
              trackNumber: 2,
              updateEmbeddedLyrics: true,
              embeddedLyrics: '[00:01.00] Keep me',
            ),
          );
        });

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: mp3Playing,
              title: 'Track One',
              artists: const ['Guest A'],
              album: 'Old Album',
              albumArtists: const ['Old Artist'],
              genre: 'Rock',
              trackNumber: 1,
              fileMtimeMs: 1000,
            ),
            Track(
              path: mp3Idle,
              title: 'Track Two',
              artists: const ['Guest B'],
              album: 'Old Album',
              albumArtists: const ['Old Artist'],
              genre: 'Jazz',
              trackNumber: 2,
              fileMtimeMs: 2000,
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
          // Mark t1_playing.mp3 as currently active/playing
          await container
              .read(playbackControllerProvider)
              .playAll([mp3Playing, mp3Idle], startTrackPath: mp3Playing);
        });

        final album = container.read(albumGroupsProvider).first;
        late final ({
          bool success,
          int updatedCount,
          int deferredCount,
          int failedCount,
          String? newAlbumKey,
          String? error,
        }) result;

        await tester.runAsync(() async {
          result = await container
              .read(libraryProvider.notifier)
              .saveAlbumMetadata(
                album: album,
                albumName: 'Unified Album',
                albumArtists: const ['Simon & Garfunkel', 'Co-Producer'],
                year: '2026-05-01',
                removeCover: false,
                coverFilePath: coverFile.path,
              );
        });

        expect(result.success, isTrue);
        expect(result.updatedCount, 2);
        expect(result.deferredCount, 1);

        // Idle track written directly to disk with individual tags preserved
        final idleMeta = readMetadata(File(mp3Idle), getImage: true);
        expect(idleMeta.album, 'Unified Album');
        expect(idleMeta.title, 'Track Two');
        expect(idleMeta.trackNumber, 2);
        expect(idleMeta.lyrics?.trim(), '[00:01.00] Keep me');
        expect(idleMeta.pictures, isNotEmpty);

        // Verify raw MP3 bytes preserved TPE1 ('Guest B') and wrote TPE2
        // (ID3v2.3 text frames use UTF-16LE, so strip null bytes for substring check)
        final rawIdle = utf8
            .decode(File(mp3Idle).readAsBytesSync(), allowMalformed: true)
            .replaceAll('\x00', '');
        expect(rawIdle.contains('Guest B'), isTrue);
        expect(rawIdle.contains('Simon & Garfunkel; Co-Producer'), isTrue);

        // Verify library state preserved individual track artist & genre
        final updatedIdle =
            container.read(libraryProvider).trackByPath(mp3Idle)!;
        expect(updatedIdle.artists, ['Guest B']);
        expect(updatedIdle.genre, 'Jazz');

        // Playing track queued for deferred disk write, UI updated immediately
        final pending =
            await tester.runAsync(() => db.getPendingTagWrite(mp3Playing));
        expect(pending, isNotNull);

        // Artists strictly matched on albumArtists get the unified album cover
        final sgRep = container
            .read(artistRepresentativeAlbumProvider('simon & garfunkel'));
        expect(sgRep?.albumName, 'Unified Album');
        final guestRep =
            container.read(artistRepresentativeAlbumProvider('guest b'));
        expect(guestRep, isNull);

        // Safeguard 1: Clearing Year Released explicitly removes year on disk & in DB
        final updatedAlbum = container.read(albumGroupsProvider).first;
        expect(updatedAlbum.year, '2026-05-01');
        await tester.runAsync(() async {
          await container.read(libraryProvider.notifier).saveAlbumMetadata(
                album: updatedAlbum,
                albumName: 'Unified Album',
                albumArtists: const ['Simon & Garfunkel', 'Co-Producer'],
                year: '',
                removeCover: false,
              );
        });
        expect(container.read(albumGroupsProvider).first.year, '');
        final clearedMeta = readMetadata(File(mp3Idle), getImage: false);
        expect(
          clearedMeta.year == null || clearedMeta.year!.year == 0,
          isTrue,
        );
        final rawCleared = utf8
            .decode(File(mp3Idle).readAsBytesSync(), allowMalformed: true)
            .replaceAll('\x00', '');
        expect(rawCleared.contains('2026-05-01'), isFalse);

        // Safeguard 3: detailNavigationProvider.updateAlbumKey redirects open AlbumDetailRouteEntry
        final oldKey = updatedAlbum.albumKey;
        container
            .read(detailNavigationProvider.notifier)
            .openAlbum(oldKey, originTab: DetailOriginTab.albums);
        container
            .read(detailNavigationProvider.notifier)
            .updateAlbumKey(oldKey, 'renamed album::new artist');
        final stack = container.read(detailNavigationProvider);
        expect(stack.length, 1);
        final top = stack.first as AlbumDetailRouteEntry;
        expect(top.albumKey, 'renamed album::new artist');
        expect(top.originTab, DetailOriginTab.albums);
      },
    );
  });
}
