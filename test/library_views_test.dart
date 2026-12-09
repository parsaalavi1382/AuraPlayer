import 'dart:io';

import 'package:auraplayer/core/providers/app_providers.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/widgets/navigation/sliding_pill_nav_bar.dart';
import 'package:auraplayer/ui/widgets/player_bars.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Library Views & AlbumDetailView', () {
    testWidgets(
        'opens AlbumDetailView from AlbumsView with multi-disc grouping, Play/Edit actions, and Back navigation',
        (tester) async {
      setTestViewport(tester, const Size(1200, 800));
      final db = await openTestDatabase(
        tracks: const [
          Track(
            path: '/music/single_1.mp3',
            title: 'Solo Track',
            artists: ['Artist A'],
            album: 'Single Disc Album',
            albumArtists: ['Artist A'],
            year: '2022',
            genre: 'Indie',
            duration: 200,
            discNumber: 1,
            trackNumber: 1,
          ),
          Track(
            path: '/music/multi_d2_t1.mp3',
            title: 'Disc Two Opener',
            artists: ['Artist B'],
            album: 'Double Album',
            albumArtists: ['Artist B'],
            year: '2024',
            genre: 'Electronic',
            duration: 210,
            discNumber: 2,
            trackNumber: 1,
          ),
          Track(
            path: '/music/multi_d1_t2.mp3',
            title: 'Disc One Second',
            artists: ['Artist B'],
            album: 'Double Album',
            albumArtists: ['Artist B'],
            year: '2024',
            genre: 'Electronic',
            duration: 180,
            discNumber: 1,
            trackNumber: 2,
          ),
          Track(
            path: '/music/multi_d1_t1.mp3',
            title: 'Disc One First',
            artists: ['Artist B'],
            album: 'Double Album',
            albumArtists: ['Artist B'],
            year: '2024',
            genre: 'Electronic',
            duration: 190,
            discNumber: 1,
            trackNumber: 1,
          ),
        ],
      );
      await pumpAuraPlayerApp(tester, db);

      // Record centered search bar X center before opening album
      final searchCenterBefore =
          tester.getCenter(find.byKey(const Key('desktop_top_search_field'))).dx;

      // Switch to Albums tab
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();

      // Open single-disc album -> Disc 1 header is always shown
      await tester.tap(find.text('Single Disc Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('album_detail_play_button')), findsOneWidget);
      expect(find.text('Disc 1'), findsOneWidget);
      expect(find.text('Solo Track'), findsOneWidget);

      // Search bar remains strictly centered on the same X coordinate
      final searchCenterAfter =
          tester.getCenter(find.byKey(const Key('desktop_top_search_field'))).dx;
      expect(searchCenterAfter, closeTo(searchCenterBefore, 1.0));

      // Tap Edit Album -> shows placeholder snackbar
      await tester.tap(find.byKey(const Key('album_detail_edit_button')));
      await tester.pumpAndSettle();
      expect(find.text('Album metadata editor coming soon'), findsOneWidget);

      // Navigate back to AlbumsView
      await tester.tap(find.byKey(const Key('album_detail_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('Double Album'), findsOneWidget);

      // Open multi-disc album -> Disc 1 & Disc 2 headers shown in natural order
      await tester.tap(find.text('Double Album'));
      await tester.pumpAndSettle();
      expect(find.text('Disc 1'), findsOneWidget);
      expect(find.text('Disc 2'), findsOneWidget);
      final d1t1Y = tester.getTopLeft(find.text('Disc One First')).dy;
      final d1t2Y = tester.getTopLeft(find.text('Disc One Second')).dy;
      final d2t1Y = tester.getTopLeft(find.text('Disc Two Opener')).dy;
      expect(d1t1Y, lessThan(d1t2Y));
      expect(d1t2Y, lessThan(d2t1Y));

      // Desktop sidebar & side panel stay intact while inside AlbumDetailView
      expect(find.byType(DesktopSlidingPillSidebar), findsOneWidget);
      expect(
        find.byKey(const Key('desktop_side_panel_container')),
        findsOneWidget,
      );

      // Clicking the matching origin tab ("Albums") in the left sidebar returns
      // to AlbumsView via pop (preserving Hero return flight).
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSlidingPillSidebar),
          matching: find.text('Albums'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('album_detail_play_button')), findsNothing);
      expect(find.text('Double Album'), findsOneWidget);

      // Open Double Album again, then click an unrelated sidebar tab ("Tracks")
      // -> immediately removes detail route with zero Hero cover flight.
      await tester.tap(find.text('Double Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('album_detail_play_button')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSlidingPillSidebar),
          matching: find.text('Tracks'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('album_detail_play_button')), findsNothing);
      expect(find.text('Solo Track'), findsOneWidget);
    });

    testWidgets(
        'Mobile keeps MiniPlayer visible in AlbumDetailView, highlights multi-select without checkboxes, and never restores FullScreenPlayer on Back',
        (tester) async {
      setTestViewport(tester, const Size(420, 840));
      final db = await openTestDatabase(
        tracks: const [
          Track(
            path: '/music/m1.mp3',
            title: 'Mobile Song',
            artists: ['Mobile Artist'],
            album: 'Album B',
            albumArtists: ['Mobile Artist'],
            duration: 231,
            discNumber: 1,
            trackNumber: 1,
          ),
          Track(
            path: '/music/m2.mp3',
            title: 'Other Song',
            artists: ['Other Artist'],
            album: 'Album A',
            albumArtists: ['Other Artist'],
            duration: 185,
            discNumber: 1,
            trackNumber: 1,
          ),
        ],
      );
      await pumpAuraPlayerApp(tester, db);

      // Mobile TracksView subtitle shows Artist • Duration
      expect(find.text('Mobile Artist • 3:51'), findsOneWidget);

      // Start playing Mobile Song (Album B) so MiniPlayer appears
      await tester.tap(find.text('Mobile Song'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MobileMiniPlayerBar), findsOneWidget);

      // Switch to Albums and open Album A first
      expect(find.byType(MobileSlidingPillNavBar), findsOneWidget);
      await tester.tap(find.text('Albums'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.byType(MobileSlidingPillNavBar), findsOneWidget);
      await tester.tap(find.text('Album A'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Other Song'), findsOneWidget);
      // Bottom tab bar is hidden whenever a detail page is active, while MiniPlayer stays flush
      expect(find.byType(MobileSlidingPillNavBar), findsNothing);
      expect(find.byType(MobileMiniPlayerBar), findsOneWidget);

      // Open FullScreenPlayerSheet (playing Mobile Song / Album B) from Album A
      await tester.tap(
        find.descendant(
          of: find.byType(MobileMiniPlayerBar),
          matching: find.text('Mobile Song'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const Key('fs_track_title_link')), findsOneWidget);

      // Tap Track Title inside FullScreenPlayer -> dismisses player to Album B
      await tester.tap(find.byKey(const Key('fs_track_title_link')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const Key('fs_track_title_link')), findsNothing);
      expect(find.byKey(const Key('album_detail_play_button')), findsOneWidget);
      expect(
        find.byKey(const Key('mobile_album_sticky_title_opacity')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const Key('mobile_album_sticky_title_opacity')),
            )
            .opacity,
        0.0,
      );
      expect(find.text('Disc 1'), findsOneWidget);
      expect(find.text('Mobile Artist • 3:51'), findsOneWidget);
      // Persistent MobileMiniPlayerBar stays visible inside AlbumDetailView
      expect(find.byType(MobileMiniPlayerBar), findsOneWidget);

      // Long-pressing a track inside Mobile AlbumDetailView swaps top bar with TrackSelectionBar
      // and shows NO leading/trailing checkboxes or checkmark circles
      await tester.longPress(find.text('Mobile Artist • 3:51'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('track_selection_bar')), findsOneWidget);
      expect(find.byKey(const Key('album_detail_back_button')), findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsNothing);
      // Cancel multi-select restores top back bar before testing Back navigation
      await tester.tap(find.byKey(const Key('selection_close_button')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('track_selection_bar')), findsNothing);
      expect(find.byKey(const Key('album_detail_back_button')), findsOneWidget);

      // Pressing Back from Album B pops directly to Album A (never re-opens FullScreenPlayer)
      await tester.tap(find.byKey(const Key('album_detail_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const Key('fs_track_title_link')), findsNothing);
      expect(find.text('Other Song'), findsOneWidget);
      expect(find.byType(MobileSlidingPillNavBar), findsNothing);

      // Pressing Back from Album A returns to root Albums tab and restores BottomNavBar
      await tester.tap(find.byKey(const Key('album_detail_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(MobileSlidingPillNavBar), findsOneWidget);
      expect(find.byType(MobileMiniPlayerBar), findsOneWidget);
    });

    testWidgets(
        'scans folder, extracts ID3 metadata + embedded artwork, and renders track list',
        (tester) async {
      setTestViewport(tester, const Size(1200, 800));

      late final Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('auraplayer_test_');
        final mp3File = File('${tempDir.path}/get_lucky.mp3');
        await mp3File.writeAsBytes(
          buildMinimalTaggedMp3(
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

      final db = await openTestDatabase();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enableNativeAudioProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      await pumpAuraPlayerApp(tester, db, container: container);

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

    testWidgets(
        'opens ArtistDetailView (Desktop) with Albums, Appears on, Title-Case sortable Tracks, nested Album navigation, and sidebar Hero rules',
        (tester) async {
      setTestViewport(tester, const Size(1200, 800));
      final db = await openTestDatabase(
        tracks: const [
          Track(
            path: '/music/art_p1.mp3',
            title: 'Solo Hit',
            artists: ['Main Star'],
            album: 'Star LP',
            albumArtists: ['Main Star'],
            year: '2023',
            genre: 'Pop',
            duration: 210,
          ),
          Track(
            path: '/music/art_f1.mp3',
            title: 'Guest Verse',
            artists: ['Other Headliner', 'Main Star'],
            album: 'Collab Tape',
            albumArtists: ['Other Headliner'],
            year: '2024',
            genre: 'Hip-Hop',
            duration: 195,
          ),
          Track(
            path: '/music/art_standalone.mp3',
            title: 'Loose Single',
            artists: ['Solo Indie'],
            album: 'Unknown Album',
            albumArtists: ['Solo Indie'],
            genre: 'Indie',
            duration: 160,
          ),
        ],
      );
      await pumpAuraPlayerApp(tester, db);

      // Navigate to Artists tab and open Main Star
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSlidingPillSidebar),
          matching: find.text('Artists'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main Star'));
      await tester.pumpAndSettle();

      // Header compact pills + Albums + Appears on + Title-Case track headers
      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);
      expect(
        find.byKey(const Key('artist_detail_shuffle_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('artist_detail_edit_photo_button')),
        findsOneWidget,
      );
      expect(find.text('Appears on'), findsOneWidget);
      expect(find.text('Star LP'), findsAtLeastNWidgets(1));
      expect(find.text('Collab Tape'), findsAtLeastNWidgets(1));
      // Album cards display album artist name(s) underneath each album title
      expect(find.text('Other Headliner'), findsAtLeastNWidgets(1));
      expect(
        find.byKey(const Key('artist_desktop_tracks_header')),
        findsOneWidget,
      );

      // Open nested AlbumDetailView from ArtistDetailView -> Back returns to ArtistDetailView
      await tester.tap(find.text('Star LP').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('album_detail_play_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('album_detail_back_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);

      // Clicking matching origin tab ("Artists") returns to ArtistsView
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSlidingPillSidebar),
          matching: find.text('Artists'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('artist_detail_play_button')), findsNothing);
      expect(find.text('Solo Indie'), findsOneWidget);

      // Artist with 0 albums hides both Albums and Appears on sections
      await tester.tap(find.text('Solo Indie'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);
      expect(find.text('Appears on'), findsNothing);
      expect(find.text('Loose Single'), findsOneWidget);

      // Return to Tracks and tap an individual artist inside a multi-artist track row
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSlidingPillSidebar),
          matching: find.text('Tracks'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other Headliner').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);
      expect(find.text('Collab Tape'), findsAtLeastNWidgets(1));

      // Search for "Star" on Desktop, tap artist link in Search -> closes Search & opens ArtistDetailView
      await tester.enterText(
        find.byKey(const Key('desktop_top_search_field')),
        'Star',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main Star').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);
      expect(find.text('Star LP'), findsAtLeastNWidgets(1));
    });

    testWidgets(
        'opens ArtistDetailView (Mobile) hiding BottomNavBar and showing Mobile Sort sheet',
        (tester) async {
      setTestViewport(tester, const Size(420, 840));
      final db = await openTestDatabase(
        tracks: const [
          Track(
            path: '/music/ma1.mp3',
            title: 'B Track',
            artists: ['Mobile Star'],
            album: 'Mobile LP',
            albumArtists: ['Mobile Star'],
            duration: 180,
          ),
          Track(
            path: '/music/ma2.mp3',
            title: 'A Track',
            artists: ['Mobile Star'],
            album: 'Mobile LP',
            albumArtists: ['Mobile Star'],
            duration: 200,
          ),
        ],
      );
      await pumpAuraPlayerApp(tester, db);

      await tester.tap(find.text('Artists'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await tester.tap(find.text('Mobile Star'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.byKey(const Key('artist_detail_play_button')), findsOneWidget);
      expect(find.byType(MobileSlidingPillNavBar), findsNothing);
      expect(find.byKey(const Key('artist_mobile_sort_button')), findsOneWidget);

      // Open Mobile Sort sheet inside ArtistDetailView
      await tester.tap(find.byKey(const Key('artist_mobile_sort_button')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Sort by'), findsOneWidget);
    });
  });
}
