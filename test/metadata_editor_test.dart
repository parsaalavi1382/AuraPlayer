import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/artist_splitter.dart';
import 'package:auraplayer/core/lyrics/lyrics_storage_service.dart';
import 'package:auraplayer/core/metadata/embedded_metadata_writer.dart';
import 'package:auraplayer/core/metadata/metadata_scanner.dart';
import 'package:auraplayer/core/metadata/pending_tag_write_service.dart';
import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/library_groups.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/widgets/artwork_widget.dart';
import 'package:auraplayer/ui/widgets/metadata/metadata_chip_input.dart';
import 'package:auraplayer/ui/widgets/metadata/metadata_cover_panel.dart';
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
        expect(find.byKey(const Key('metadata_file_metrics_wrap')), findsOneWidget);
        // Mobile cover action buttons are positioned BELOW the cover preview
        final coverBottom =
            tester.getBottomLeft(find.byKey(const Key('metadata_cover_preview'))).dy;
        final btnTop = tester
            .getTopLeft(find.byKey(const Key('metadata_change_cover_button')))
            .dy;
        expect(btnTop >= coverBottom, isTrue);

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

    testWidgets(
      'Settings Multi-Genre toggle and Genre Separators immediately refresh genreGroupsProvider and preserve userEdited tracks',
      (tester) async {
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: 'C:/music/g1.mp3',
              title: 'Slash Genre Track',
              artists: ['Artist G'],
              album: 'Album G',
              genre: 'Rock/Indie',
            ),
            Track(
              path: 'C:/music/g2.mp3',
              title: 'User Edited Slash Genre',
              artists: ['Artist H'],
              album: 'Album H',
              genre: 'Rap/Hip Hop',
              isMetadataUserEdited: true,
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
        });

        // Default: '/' is disabled for genres -> 'Rock/Indie' and 'Rap/Hip Hop' stay whole
        expect(
          container.read(genreGroupsProvider).map((g) => g.name).toList(),
          ['Rap/hip Hop', 'Rock/indie'],
        );

        // Enable '/' genre separator -> untouched 'Rock/Indie' splits, userEdited 'Rap/Hip Hop' stays intact!
        await tester.runAsync(() async {
          await container.read(libraryProvider.notifier).applyGenreSeparators(
                separators: [';', ',', '/', '&'],
                disabled: ['&'],
              );
        });
        expect(
          container.read(genreGroupsProvider).map((g) => g.name).toList(),
          ['Indie', 'Rap/hip Hop', 'Rock'],
        );

        // Disable Multi-Genre Splitting -> all genres treated as single strings
        await tester.runAsync(() async {
          await container
              .read(libraryProvider.notifier)
              .setMultiGenreEnabled(false);
        });
        expect(
          container.read(genreGroupsProvider).map((g) => g.name).toList(),
          ['Rap/hip Hop', 'Rock/indie'],
        );
      },
    );

    testWidgets(
      'MetadataChipInput supports inline edit (Enter commits, Escape cancels, empty removes) and drag-and-drop reordering',
      (tester) async {
        var chips = <String>['Alpha', 'Beta', 'Gamma'];

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAuraTheme('dark'),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setState) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: MetadataChipInput(
                    label: 'Artist(s)',
                    hintText: 'Add artist',
                    chips: chips,
                    fieldKeyPrefix: 'test_artists',
                    onChanged: (next) => setState(() => chips = next),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Inline edit chip 0: tap label -> edit -> Enter commits in-place
        await tester.tap(find.text('Alpha'));
        await tester.pumpAndSettle();
        final editField0 =
            find.byKey(const Key('test_artists_chip_edit_field_0'));
        expect(editField0, findsOneWidget);
        await tester.enterText(editField0, 'Alpha Prime');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(chips, ['Alpha Prime', 'Beta', 'Gamma']);

        // 2. Inline edit chip 1 + Escape cancels and restores 'Beta'
        await tester.tap(find.text('Beta'));
        await tester.pumpAndSettle();
        final editField1 =
            find.byKey(const Key('test_artists_chip_edit_field_1'));
        await tester.enterText(editField1, 'Should Discard');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(chips, ['Alpha Prime', 'Beta', 'Gamma']);

        // 3. Inline edit chip 2 to empty -> removes chip
        await tester.tap(find.text('Gamma'));
        await tester.pumpAndSettle();
        final editField2 =
            find.byKey(const Key('test_artists_chip_edit_field_2'));
        await tester.enterText(editField2, '   ');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(chips, ['Alpha Prime', 'Beta']);

        // 4. Drag chip 0 ('Alpha Prime') onto chip 1 ('Beta') -> reorders to ['Beta', 'Alpha Prime']
        final fromCenter =
            tester.getCenter(find.byKey(const Key('test_artists_chip_0')));
        final toCenter =
            tester.getCenter(find.byKey(const Key('test_artists_chip_1')));
        final gesture = await tester.startGesture(fromCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(toCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(chips, ['Beta', 'Alpha Prime']);
      },
    );

    testWidgets(
      'Unified Artists, ArtistDetail, Genres, and GenreDetail grouping preserves user-edited & / , names and removes stale split entries',
      (tester) async {
        final mp3Path = p.join(tempRoot.path, 'sg_test.mp3');
        File(mp3Path).writeAsBytesSync(
          buildMinimalTaggedMp3(
            title: 'The Sound of Silence',
            artist: 'Simon & Garfunkel',
            album: 'Sounds of Silence',
          ),
        );

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: mp3Path,
              title: 'The Sound of Silence',
              artists: const ['Simon', 'Garfunkel'],
              album: 'Sounds of Silence',
              albumArtists: const ['Simon', 'Garfunkel'],
              genre: 'Folk/Rock',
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
          // Enable '/' genre separator to ensure user-edited genre still stays intact
          await container.read(libraryProvider.notifier).applyGenreSeparators(
                separators: [';', ',', '/', '&'],
                disabled: ['&'],
              );
        });

        // Initially split into separate Simon & Garfunkel entries
        expect(
          container.read(artistGroupsProvider).map((a) => a.name).toList(),
          ['Garfunkel', 'Simon'],
        );

        // Save user-edited metadata merging into 'Simon & Garfunkel' + 'Rap/Hip Hop'
        await tester.runAsync(() async {
          await container.read(libraryProvider.notifier).saveTrackMetadata(
                track: container.read(libraryProvider).trackByPath(mp3Path)!,
                patch: const MetadataPatch(
                  artists: ['Simon & Garfunkel'],
                  albumArtists: ['Simon & Garfunkel'],
                  genres: ['Rap/Hip Hop'],
                ),
              );
        });

        // Stale 'Simon' & 'Garfunkel' entries disappear; single 'Simon & Garfunkel' appears
        expect(
          container.read(artistGroupsProvider).map((a) => a.name).toList(),
          ['Simon & Garfunkel'],
        );
        final sgGroup =
            container.read(artistGroupByKeyProvider('simon & garfunkel'));
        expect(sgGroup?.tracks.length, 1);
        final sgAlbums =
            container.read(artistDetailAlbumsProvider('simon & garfunkel'));
        expect(sgAlbums.primary.length, 1);

        // Genre stays intact as single 'Rap/hip Hop' entry despite '/' separator enabled
        expect(
          container.read(genreGroupsProvider).map((g) => g.name).toList(),
          ['Rap/hip Hop'],
        );
        expect(
          container.read(genreGroupByKeyProvider('rap/hip hop'))?.tracks.length,
          1,
        );
      },
    );
  });

  group('Metadata Cover Removal & Default Disc Placeholder', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_cover_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    test(
      'EmbeddedMetadataWriter strips embedded cover art from MP3 and FLAC on removeCover',
      () async {
        // 1x1 valid PNG bytes
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        final coverFile = File(p.join(tempRoot.path, 'cover.png'));
        await coverFile.writeAsBytes(pngBytes);

        // MP3: write cover, verify present, then remove cover, verify stripped
        final mp3File = File(p.join(tempRoot.path, 'cover_test.mp3'));
        await mp3File.writeAsBytes(
          buildMinimalTaggedMp3(
            title: 'Cover Song',
            artist: 'Artist',
            album: 'Album',
          ),
        );
        EmbeddedMetadataWriter.write(
          mp3File,
          MetadataPatch(
            updateCover: true,
            removeCover: false,
            coverFilePath: coverFile.path,
            coverMime: 'image/png',
          ),
        );
        expect(readMetadata(mp3File, getImage: true).pictures, isNotEmpty);

        EmbeddedMetadataWriter.write(
          mp3File,
          const MetadataPatch(updateCover: true, removeCover: true),
        );
        expect(readMetadata(mp3File, getImage: true).pictures, isEmpty);

        // FLAC: write cover, verify present, then remove cover, verify stripped
        final flacFile = File(p.join(tempRoot.path, 'cover_test.flac'));
        await flacFile.writeAsBytes(_buildMinimalFlac());
        EmbeddedMetadataWriter.write(
          flacFile,
          MetadataPatch(
            updateCover: true,
            removeCover: false,
            coverFilePath: coverFile.path,
            coverMime: 'image/png',
          ),
        );
        expect(readMetadata(flacFile, getImage: true).pictures, isNotEmpty);

        EmbeddedMetadataWriter.write(
          flacFile,
          const MetadataPatch(updateCover: true, removeCover: true),
        );
        expect(readMetadata(flacFile, getImage: true).pictures, isEmpty);
      },
    );

    testWidgets(
      'MetadataCoverPanel shows DefaultDiscPlaceholder, Cover Size: None, and disabled Remove when cover is absent or removed',
      (tester) async {
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        final coverFile = File(p.join(tempRoot.path, 'cover.png'));
        await tester.runAsync(() => coverFile.writeAsBytes(pngBytes));

        var pickedCount = 0;
        var coverRemoved = false;

        final trackWithArt = Track(
          path: p.join(tempRoot.path, 'song.mp3'),
          title: 'Song',
          artists: const ['Artist'],
          album: 'Album',
          hasEmbeddedArt: true,
          artworkPath: coverFile.path,
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData.dark().copyWith(
                extensions: const [AuraPalette.dark],
              ),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    return MetadataCoverPanel(
                      track: trackWithArt,
                      pickedCoverPath: null,
                      coverRemoved: coverRemoved,
                      isMobile: false,
                      onPickCover: () => pickedCount++,
                      onRemoveCover: () => setState(() => coverRemoved = true),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();

        // Initially has cover: Remove button is enabled and Cover Size label exists
        expect(
          find.byKey(const Key('metadata_cover_size_label')),
          findsOneWidget,
        );
        final removeBtnBefore = tester.widget<OutlinedButton>(
          find.byKey(const Key('metadata_remove_cover_button')),
        );
        expect(removeBtnBefore.onPressed, isNotNull);

        // Tap Remove -> switches to DefaultDiscPlaceholder, Cover Size: None, Remove disabled
        await tester.tap(find.byKey(const Key('metadata_remove_cover_button')));
        await tester.pump();

        expect(find.byType(DefaultDiscPlaceholder), findsOneWidget);
        expect(find.text('Cover Size: None'), findsOneWidget);
        final removeBtnAfter = tester.widget<OutlinedButton>(
          find.byKey(const Key('metadata_remove_cover_button')),
        );
        expect(removeBtnAfter.onPressed, isNull);

        // Tapping the placeholder still opens the image picker
        await tester.tap(find.byKey(const Key('metadata_cover_preview')));
        expect(pickedCount, 1);
      },
    );

    testWidgets(
      'Artist representative artwork & gradient pick first album with cover (any position), never fall back to standalone Unknown Album art, and recompute live',
      (tester) async {
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        final coverFile = File(p.join(tempRoot.path, 'album_cover.png'));
        await tester.runAsync(() => coverFile.writeAsBytes(pngBytes));

        final standaloneMp3 = p.join(tempRoot.path, 'standalone.mp3');
        final coverlessAlbumMp3 = p.join(tempRoot.path, 'coverless.mp3');
        final guestOnlyAlbumMp3 = p.join(tempRoot.path, 'guest_only.mp3');
        final secondAlbumMp3 = p.join(tempRoot.path, 'second_album.mp3');

        await tester.runAsync(() async {
          for (final path in [
            standaloneMp3,
            coverlessAlbumMp3,
            guestOnlyAlbumMp3,
            secondAlbumMp3,
          ]) {
            await File(path).writeAsBytes(
              buildMinimalTaggedMp3(
                title: p.basenameWithoutExtension(path),
                artist: 'Featured Artist',
                album: 'Album',
              ),
            );
          }
        });

        final db = await openTestDatabase(
          tracks: [
            // Standalone Unknown Album track WITH artwork (must NOT be used)
            Track(
              path: standaloneMp3,
              title: 'Standalone Single',
              artists: const ['Primary Artist', 'Featured Artist'],
              album: 'Unknown Album',
              albumArtists: const ['Featured Artist'],
              hasEmbeddedArt: true,
              artworkPath: coverFile.path,
              fileMtimeMs: 1000,
            ),
            // Earlier real album WITHOUT artwork
            Track(
              path: coverlessAlbumMp3,
              title: 'Coverless Track',
              artists: const ['Lead', 'Featured Artist'],
              album: 'Coverless Album',
              albumArtists: const ['Lead', 'Featured Artist'],
              hasEmbeddedArt: false,
              fileMtimeMs: 2000,
            ),
            // Another artist's album WITH artwork where Featured Artist is ONLY
            // in track.artists (NOT albumArtists) — must NOT count!
            Track(
              path: guestOnlyAlbumMp3,
              title: 'Guest Feature',
              artists: const ['Other Lead', 'Featured Artist'],
              album: 'Other Lead Album',
              albumArtists: const ['Other Lead'],
              hasEmbeddedArt: true,
              artworkPath: coverFile.path,
              fileMtimeMs: 2500,
            ),
            // Second real album initially WITHOUT artwork
            Track(
              path: secondAlbumMp3,
              title: 'Album Track',
              artists: const ['Lead', 'Featured Artist'],
              album: 'Real Album With Cover',
              albumArtists: const ['Lead', 'Featured Artist'],
              hasEmbeddedArt: false,
              fileMtimeMs: 3000,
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
        });

        // No real album has cover art -> must return null (no standalone fallback)
        expect(
          container.read(artistRepresentativeAlbumProvider('featured artist')),
          isNull,
        );
        expect(
          container
              .read(artistGroupByKeyProvider('featured artist'))
              ?.collageArtworkTracks,
          isEmpty,
        );

        // Edit Metadata adds cover art to secondAlbumMp3 -> live recompute!
        await tester.runAsync(() async {
          await container.read(libraryProvider.notifier).saveTrackMetadata(
                track: container
                    .read(libraryProvider)
                    .trackByPath(secondAlbumMp3)!,
                patch: MetadataPatch(
                  updateCover: true,
                  removeCover: false,
                  coverFilePath: coverFile.path,
                ),
              );
        });

        final repAlbum = container
            .read(artistRepresentativeAlbumProvider('featured artist'));
        expect(repAlbum?.albumName, 'Real Album With Cover');
        expect(
          container
              .read(artistGroupByKeyProvider('featured artist'))
              ?.collageArtworkTracks
              .length,
          1,
        );
      },
    );

    test(
      'EmbeddedMetadataWriter.write persists all M4A/MP4 tags including albumArtists (aART) and shifts stco without corrupting mdat',
      () async {
        final dir = await Directory.systemTemp.createTemp('aura_m4a_test_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final mdatPayload = Uint8List.fromList(
          List<int>.generate(64, (i) => (i * 7 + 13) & 0xFF),
        );
        final m4aFile = File(p.join(dir.path, 'track.m4a'));
        await m4aFile.writeAsBytes(_buildMinimalM4a(mdatPayload));

        await EmbeddedMetadataWriter.writeAsync(
          m4aFile,
          const MetadataPatch(
            title: 'M4A Title',
            artists: ['Lead Artist', 'Guest Artist'],
            album: 'M4A Album',
            albumArtists: ['Album Artist One', 'Album Artist Two'],
            genres: ['Electronic'],
            year: '2025',
            updateTrackNumber: true,
            trackNumber: 4,
            updateDiscNumber: true,
            discNumber: 2,
            updateEmbeddedLyrics: true,
            embeddedLyrics: '[00:01.00] M4A lyric line',
          ),
        );

        final scanned = await MetadataScanner.readTrackMetadata(
          m4aFile.path,
          sourceFolder: dir.path,
          artistSeparators: const [';', ','],
        );

        expect(scanned.title, 'M4A Title');
        expect(scanned.artists, ['Lead Artist', 'Guest Artist']);
        expect(scanned.album, 'M4A Album');
        expect(scanned.albumArtists, ['Album Artist One', 'Album Artist Two']);
        expect(scanned.genre, 'Electronic');
        expect(scanned.year, '2025');
        expect(scanned.trackNumber, 4);
        expect(scanned.discNumber, 2);
        expect(scanned.lyricsSource, 'embedded');

        // Verify `mdat` payload and shifted `stco` chunk offset point to exact audio bytes.
        final written = await m4aFile.readAsBytes();
        int readU32(int o) =>
            (written[o] << 24) |
            (written[o + 1] << 16) |
            (written[o + 2] << 8) |
            written[o + 3];
        int? stcoOffset;
        int? mdatDataStart;
        var pos = 0;
        while (pos + 8 <= written.length) {
          final size = readU32(pos);
          final name = String.fromCharCodes(written, pos + 4, pos + 8);
          if (name == 'mdat') {
            mdatDataStart = pos + 8;
            expect(
              written.sublist(mdatDataStart, pos + size),
              equals(mdatPayload),
            );
          } else if (name == 'moov') {
            void findStco(int from, int to) {
              var p2 = from;
              while (p2 + 8 <= to) {
                final s2 = readU32(p2);
                final n2 = String.fromCharCodes(written, p2 + 4, p2 + 8);
                if (n2 == 'stco' && p2 + 20 <= p2 + s2) {
                  stcoOffset = readU32(p2 + 16);
                } else if (const {'trak', 'mdia', 'minf', 'stbl'}
                    .contains(n2)) {
                  findStco(p2 + 8, p2 + s2);
                }
                p2 += s2;
              }
            }
            findStco(pos + 8, pos + size);
          }
          pos += size;
        }
        expect(mdatDataStart, isNotNull);
        expect(stcoOffset, equals(mdatDataStart));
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

Uint8List _buildMinimalM4a(Uint8List mdatPayload) {
  Uint8List be32(int v) => Uint8List.fromList([
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ]);

  Uint8List box(String type, List<int> payload) {
    final b = BytesBuilder(copy: false);
    b.add(be32(8 + payload.length));
    b.add(ascii.encode(type));
    b.add(payload);
    return b.takeBytes();
  }

  final ftyp = box('ftyp', [
    ...ascii.encode('M4A '),
    ...be32(0),
    ...ascii.encode('M4A '),
    ...ascii.encode('mp42'),
  ]);

  // Empty ilst inside meta (FullBox: 4 zero bytes) inside udta
  final ilst = box('ilst', const []);
  final meta = box('meta', [...be32(0), ...ilst]);
  final udta = box('udta', meta);

  // Build mvhd (version 0: 1 byte version + 3 bytes flags + 96 bytes body = 100 bytes)
  final mvhdBody = Uint8List(100);
  // timescale = 1000, duration = 5000 (5.0s)
  mvhdBody.setRange(12, 16, be32(1000));
  mvhdBody.setRange(16, 20, be32(5000));
  final mvhd = box('mvhd', mvhdBody);

  // Build minimal trak -> mdia -> minf -> stbl -> stco pointing to mdat data
  // Placeholder stco with 1 entry; we'll fill the exact offset once moov size is known.
  Uint8List buildMoov(int chunkOffset) {
    final stco = box('stco', [...be32(0), ...be32(1), ...be32(chunkOffset)]);
    final stbl = box('stbl', stco);
    final minf = box('minf', stbl);
    final mdia = box('mdia', minf);
    final trak = box('trak', mdia);
    return box('moov', [...mvhd, ...trak, ...udta]);
  }

  final draftMoov = buildMoov(0);
  final mdatDataStart = ftyp.length + draftMoov.length + 8;
  final moov = buildMoov(mdatDataStart);
  final mdat = box('mdat', mdatPayload);

  final out = BytesBuilder(copy: false);
  out.add(ftyp);
  out.add(moov);
  out.add(mdat);
  return out.takeBytes();
}
