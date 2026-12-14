import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/theme/aura_theme.dart';
import 'package:auraplayer/ui/views/artists_view.dart';
import 'package:auraplayer/ui/widgets/metadata/artist_cover_editor_modal.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Edit Artist Cover (Persistence, 3-Step Priority & Modal)', () {
    late Directory tempRoot;

    final pngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('aura_artist_cover_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        try {
          await tempRoot.delete(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets(
      'applyCustomArtistCover persists across restarts without touching audio files, takes Priority 1, and removeCustomArtistCover reverts cleanly',
      (tester) async {
        final mp3Path = p.join(tempRoot.path, 'guest_track.mp3');
        final origBytes = buildMinimalTaggedMp3(
          title: 'Guest Song',
          artist: 'Solo Vocalist',
          album: 'Other Album',
        );
        await tester.runAsync(() => File(mp3Path).writeAsBytes(origBytes));

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: mp3Path,
              title: 'Guest Song',
              artists: const ['Other Lead', 'Solo Vocalist'],
              album: 'Other Album',
              albumArtists: const ['Other Lead'],
              hasEmbeddedArt: false,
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

        // Initially no custom cover and no own album cover -> Priority 3
        final initialArtist =
            container.read(artistGroupByKeyProvider('solo vocalist'))!;
        expect(initialArtist.hasCustomCover, isFalse);
        expect(initialArtist.collageArtworkTracks, isEmpty);

        // Apply custom artist cover via bytes pipeline
        late final String savedPath;
        await tester.runAsync(() async {
          savedPath = await container
              .read(libraryProvider.notifier)
              .applyCustomArtistCover('Solo Vocalist', pngBytes);
        });

        expect(File(savedPath).existsSync(), isTrue);
        expect(p.basename(p.dirname(savedPath)), 'artist_covers');

        // Audio file on disk is completely untouched
        expect(File(mp3Path).readAsBytesSync(), origBytes);

        // ArtistGroup immediately reflects Priority 1 custom cover
        final updatedArtist =
            container.read(artistGroupByKeyProvider('solo vocalist'))!;
        expect(updatedArtist.customCoverPath, savedPath);

        // Simulate app restart with a fresh ProviderContainer on the same DB
        final restarted = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableNativeAudioProvider.overrideWithValue(false),
          ],
        );
        addTearDown(restarted.dispose);
        await tester.runAsync(() async {
          restarted.read(libraryProvider);
          for (var i = 0; i < 20; i++) {
            if (restarted.read(libraryProvider).isInitialized) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        expect(
          restarted
              .read(artistGroupByKeyProvider('solo vocalist'))
              ?.customCoverPath,
          savedPath,
        );

        // Remove custom artist cover -> deletes file & reverts to Priority 3
        await tester.runAsync(() async {
          await restarted
              .read(libraryProvider.notifier)
              .removeCustomArtistCover('Solo Vocalist');
        });
        expect(File(savedPath).existsSync(), isFalse);
        expect(
          restarted
              .read(artistGroupByKeyProvider('solo vocalist'))
              ?.customCoverPath,
          isNull,
        );
      },
    );

    testWidgets(
      'showArtistCoverEditorModal disables Remove when automatic, enables Remove when custom cover exists, and persists removal on Save',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
        final mp3Path = p.join(tempRoot.path, 'artist_track.mp3');
        await tester.runAsync(
          () => File(mp3Path).writeAsBytes(
            buildMinimalTaggedMp3(
              title: 'Song',
              artist: 'Aurora',
              album: 'Dawn',
            ),
          ),
        );

        final db = await openTestDatabase(
          tracks: [
            Track(
              path: mp3Path,
              title: 'Song',
              artists: const ['Aurora'],
              album: 'Dawn',
              albumArtists: const ['Aurora'],
              hasEmbeddedArt: false,
            ),
          ],
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enableNativeAudioProvider.overrideWithValue(false),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                final artist = ref.watch(artistGroupByKeyProvider('aurora'));
                return MaterialApp(
                  theme: ThemeData.dark().copyWith(
                    extensions: const [AuraPalette.dark],
                  ),
                  home: Scaffold(
                    body: artist == null
                        ? const SizedBox.shrink()
                        : Column(
                            children: [
                              ArtistAvatarCollage(artist: artist, size: 80),
                              Builder(
                                builder: (ctx) => ElevatedButton(
                                  onPressed: () => showArtistCoverEditorModal(
                                    ctx,
                                    artist: artist,
                                  ),
                                  child: const Text('Edit Cover'),
                                ),
                              ),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
        );

        await tester.runAsync(() async {
          for (var i = 0; i < 20; i++) {
            if (container.read(libraryProvider).isInitialized) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await tester.pump();

        // 1. Open modal with no custom cover -> Automatic (default monogram), Remove disabled
        await tester.tap(find.text('Edit Cover'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Artist Cover'), findsOneWidget);
        expect(find.text('Automatic (default monogram)'), findsOneWidget);
        expect(find.text('Cover Size: None'), findsOneWidget);
        final removeDisabled = tester.widget<OutlinedButton>(
          find.byKey(const Key('artist_cover_remove_button')),
        );
        expect(removeDisabled.onPressed, isNull);

        await tester.tap(
          find.byKey(const Key('artist_cover_editor_close_button')),
        );
        await tester.pumpAndSettle();

        // 2. Apply custom cover -> reopen modal -> Custom Artist Cover, Remove enabled
        await tester.runAsync(
          () => container
              .read(libraryProvider.notifier)
              .applyCustomArtistCover('Aurora', pngBytes),
        );
        await tester.pump();

        await tester.tap(find.text('Edit Cover'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();

        expect(find.text('Custom Artist Cover'), findsOneWidget);
        final removeEnabled = tester.widget<OutlinedButton>(
          find.byKey(const Key('artist_cover_remove_button')),
        );
        expect(removeEnabled.onPressed, isNotNull);

        // 3. Tap Remove -> reverts preview to automatic, then Save deletes custom cover
        await tester.tap(find.byKey(const Key('artist_cover_remove_button')));
        await tester.pump();
        expect(find.text('Automatic (default monogram)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('artist_cover_save_button')));
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (container
                  .read(artistGroupByKeyProvider('aurora'))
                  ?.customCoverPath ==
              null) {
            break;
          }
        }

        expect(
          container.read(artistGroupByKeyProvider('aurora'))?.customCoverPath,
          isNull,
        );
      },
    );
  });
}
