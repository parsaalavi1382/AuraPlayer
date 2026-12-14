import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/views/tracks_view.dart';
import 'package:auraplayer/ui/widgets/navigation/sliding_pill_nav_bar.dart';
import 'package:auraplayer/ui/widgets/synced_lyrics_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('Responsive MainShell UI (< 700px Mobile vs >= 700px Desktop)', () {
    testWidgets(
        'renders Desktop layout with sidebar (Genres above Playlists), top search, & empty-state Select Folder only',
        (tester) async {
      setTestViewport(tester, const Size(1200, 800));
      final db = await openTestDatabase();
      await pumpAuraPlayerApp(tester, db);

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
      setTestViewport(tester, const Size(420, 840));
      final db = await openTestDatabase(
        tracks: const [
          Track(
            path: '/music/a.mp3',
            title: 'Alpha',
            artists: ['Zeta'],
            album: 'First',
            genre: 'Pop',
            duration: 180,
          ),
        ],
      );
      await pumpAuraPlayerApp(tester, db);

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
      setTestViewport(tester, const Size(1200, 800));
      final db = await openTestDatabase(
        tracks: List<Track>.generate(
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
      await pumpAuraPlayerApp(tester, db);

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
      setTestViewport(tester, const Size(1200, 800));
      final db = await openTestDatabase();
      await pumpAuraPlayerApp(tester, db);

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
      'Mobile Search -> Artist -> Album pops one step at a time back to Search before Home',
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: 'C:/music/ms_1.mp3',
              title: 'Search Song',
              artists: ['Search Artist'],
              album: 'Search Album',
              genre: 'Pop',
              duration: 180,
            ),
          ],
        );
        await pumpAuraPlayerApp(tester, db);

        // 1. Open Mobile Search
        await tester.tap(find.byKey(const Key('mobile_appbar_search_button')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Search');
        await tester.pumpAndSettle();

        // 2. Tap Artist result -> opens ArtistDetailView
        await tester.tap(find.text('Search Artist').last);
        await tester.pumpAndSettle();
        expect(find.text('Search Album'), findsOneWidget);

        // 3. Tap Album card inside ArtistDetailView -> pushes AlbumDetailView onto detailStack
        await tester.tap(find.text('Search Album'));
        await tester.pumpAndSettle();
        expect(find.text('Play Album'), findsOneWidget);

        // 4. First Back -> pops AlbumDetailView back to ArtistDetailView (NOT Home!)
        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('Play Artist'), findsOneWidget);

        // 5. Second Back -> pops ArtistDetailView back to MobileSearchPage with query intact!
        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('Search Song'), findsOneWidget);

        // 6. Third Back -> pops MobileSearchPage back to Home
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        expect(find.byType(MobileSlidingPillNavBar), findsOneWidget);
      },
    );
  });
}
