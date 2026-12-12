import 'package:auraplayer/models/player_state_model.dart';
import 'package:auraplayer/models/playlist.dart';
import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/widgets/navigation/sliding_pill_nav_bar.dart';
import 'package:auraplayer/ui/widgets/playlist/playlist_cover_artwork.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_app_wrapper.dart';

void main() {
  group('PlaylistsView (Desktop & Mobile)', () {
    testWidgets(
      'Desktop renders 1x4 Smart Playlists in exact order, empty state, custom playlist creation grid, and sort menu',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/p1.mp3',
              title: 'Alpha Song',
              artists: ['Artist A'],
              album: 'Album A',
              genre: 'Pop',
              duration: 180,
              fileMtimeMs: 2000,
              playCount: 5,
            ),
            Track(
              path: '/music/p2.mp3',
              title: 'Beta Song',
              artists: ['Artist B'],
              album: 'Album B',
              genre: 'Rock',
              duration: 200,
              fileMtimeMs: 3000,
            ),
          ],
        );
        await pumpAuraPlayerApp(tester, db);

        // Navigate to Playlists tab
        await tester.tap(
          find.descendant(
            of: find.byType(DesktopSlidingPillSidebar),
            matching: find.text('Playlists'),
          ),
        );
        await tester.pumpAndSettle();

        // 1x4 Smart Playlists row in exact order
        expect(find.byKey(const Key('smart_playlists_desktop_row')), findsOneWidget);
        expect(find.byKey(const Key('smart_playlists_mobile_grid')), findsNothing);
        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('Recently Added'), findsOneWidget);
        expect(find.text('Recently Played'), findsOneWidget);
        expect(find.text('Most Played'), findsOneWidget);

        final favX = tester.getTopLeft(find.byKey(const Key('smart_playlist_favorites'))).dx;
        final addedX = tester.getTopLeft(find.byKey(const Key('smart_playlist_recently_added'))).dx;
        final playedX = tester.getTopLeft(find.byKey(const Key('smart_playlist_recently_played'))).dx;
        final mostX = tester.getTopLeft(find.byKey(const Key('smart_playlist_most_played'))).dx;
        expect(favX < addedX && addedX < playedX && playedX < mostX, isTrue);

        // Empty state for Custom Playlists
        expect(find.text('0 playlists'), findsOneWidget);
        expect(find.byKey(const Key('custom_playlists_empty_state')), findsOneWidget);
        expect(find.text('No custom playlists yet'), findsOneWidget);

        // Create a custom playlist via empty-state CTA
        await tester.tap(find.byKey(const Key('empty_create_playlist_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Road Trip',
        );
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('custom_playlists_empty_state')), findsNothing);
        expect(find.text('1 playlist'), findsOneWidget);
        expect(find.text('Road Trip'), findsOneWidget);
        expect(find.text('R'), findsOneWidget);
        expect(find.text('0 tracks'), findsAtLeastNWidgets(1));

        // Open Custom Playlists sort popover
        await tester.tap(find.text('Name'));
        await tester.pumpAndSettle();
        expect(find.text('Recently Created'), findsOneWidget);
        expect(find.text('Track Count'), findsOneWidget);
        expect(find.text('Apply'), findsOneWidget);
      },
    );

    testWidgets(
      'Mobile renders Smart Playlists in a 2x2 grid with all 4 cards',
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/mp1.mp3',
              title: 'Mobile Track',
              artists: ['Artist M'],
              album: 'Album M',
              genre: 'Indie',
              duration: 190,
            ),
          ],
        );
        await pumpAuraPlayerApp(tester, db);

        await tester.tap(
          find.descendant(
            of: find.byType(MobileSlidingPillNavBar),
            matching: find.text('Playlists'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('smart_playlists_mobile_grid')), findsOneWidget);
        expect(find.byKey(const Key('smart_playlists_desktop_row')), findsNothing);
        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('Recently Added'), findsOneWidget);
        expect(find.text('Recently Played'), findsOneWidget);
        expect(find.text('Most Played'), findsOneWidget);

        // Verify 2x2 layout: Row 1 has Favorites & Recently Added; Row 2 has Recently Played & Most Played
        final favPos = tester.getTopLeft(find.byKey(const Key('smart_playlist_favorites')));
        final addedPos = tester.getTopLeft(find.byKey(const Key('smart_playlist_recently_added')));
        final playedPos = tester.getTopLeft(find.byKey(const Key('smart_playlist_recently_played')));
        final mostPos = tester.getTopLeft(find.byKey(const Key('smart_playlist_most_played')));
        expect(favPos.dy, closeTo(addedPos.dy, 1.0));
        expect(playedPos.dy, closeTo(mostPos.dy, 1.0));
        expect(playedPos.dy > favPos.dy, isTrue);
      },
    );

    testWidgets(
      'PlaylistDetailView separates Smart, Favorites, and Custom categories and locks header interactions during multi-select',
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/cat_1.mp3',
              title: 'Older Track',
              artists: ['Artist A'],
              album: 'Album A',
              genre: 'Pop',
              duration: 120,
              fileMtimeMs: 1000,
            ),
            Track(
              path: '/music/cat_2.mp3',
              title: 'Newer Track',
              artists: ['Artist B'],
              album: 'Album B',
              genre: 'Rock',
              duration: 180,
              fileMtimeMs: 5000,
            ),
          ],
        );
        await db.toggleFavorite('/music/cat_1.mp3');
        await pumpAuraPlayerApp(tester, db);

        // Go to Playlists tab
        await tester.tap(
          find.descendant(
            of: find.byType(MobileSlidingPillNavBar),
            matching: find.text('Playlists'),
          ),
        );
        await tester.pumpAndSettle();

        // Category 1: Smart Playlist (Recently Added) -> flat header, no gradient, badge artwork
        await tester.tap(find.byKey(const Key('smart_playlist_recently_added')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('playlist_badge_smart')), findsOneWidget);
        final smartHeader = tester.widget<Container>(
          find.byKey(const Key('playlist_detail_header_container')),
        );
        final smartDecor = smartHeader.decoration as BoxDecoration;
        expect(smartDecor.gradient, isNull);
        expect(smartDecor.color, isNotNull);
        expect(find.text('2 Tracks • Total: 05:00'), findsOneWidget);

        // Long-press track -> multi-select locks header (Play/Shuffle blocked)
        await tester.longPress(find.text('Newer Track'));
        await tester.pumpAndSettle();
        final lockIgnore = tester.widget<IgnorePointer>(
          find
              .descendant(
                of: find.byKey(const Key('detail_header_multiselect_lock')),
                matching: find.byType(IgnorePointer),
              )
              .first,
        );
        expect(lockIgnore.ignoring, isTrue);

        // Exit multi-select and navigate back
        await tester.tap(find.byIcon(Icons.close_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pumpAndSettle();

        // Category 2: Favorites -> flat header, no gradient, Favorites badge
        await tester.tap(find.byKey(const Key('smart_playlist_favorites')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('playlist_badge_favorites')),
          findsOneWidget,
        );
        final favHeader = tester.widget<Container>(
          find.byKey(const Key('playlist_detail_header_container')),
        );
        expect((favHeader.decoration as BoxDecoration).gradient, isNull);
        expect(find.text('1 Track • Total: 02:00'), findsOneWidget);
        expect(find.text('Older Track'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pumpAndSettle();

        // Category 3: Custom Playlist -> create & open -> Hero artwork, flat fallback when empty
        await tester.tap(find.byKey(const Key('empty_create_playlist_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Chill Mix',
        );
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Chill Mix'));
        await tester.pumpAndSettle();
        expect(find.text('0 Tracks • Total: 00:00'), findsOneWidget);
        expect(find.text('C'), findsOneWidget);
        final customHeader = tester.widget<Container>(
          find.byKey(const Key('playlist_detail_header_container')),
        );
        expect((customHeader.decoration as BoxDecoration).gradient, isNull);
      },
    );

    testWidgets(
      'Step 2 Desktop: Smart playlist hides drag/remove; Custom playlist supports persisted column sort & track removal',
      (tester) async {
        setTestViewport(tester, const Size(1200, 800));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/z.mp3',
              title: 'Zulu Track',
              artists: ['Artist Z'],
              album: 'Album Z',
              genre: 'Pop',
              duration: 180,
              fileMtimeMs: 1000,
            ),
            Track(
              path: '/music/a.mp3',
              title: 'Alpha Track',
              artists: ['Artist A'],
              album: 'Album A',
              genre: 'Rock',
              duration: 140,
              fileMtimeMs: 2000,
            ),
          ],
        );
        await db.upsertPlaylist(
          const Playlist(
            id: 'pl_step2',
            name: 'Road Mix',
            trackPaths: ['/music/z.mp3', '/music/a.mp3'],
            addedTrackPaths: ['/music/z.mp3', '/music/a.mp3'],
          ),
        );
        await pumpAuraPlayerApp(tester, db);

        // Open Playlists tab
        await tester.tap(
          find.descendant(
            of: find.byType(DesktopSlidingPillSidebar),
            matching: find.text('Playlists'),
          ),
        );
        await tester.pumpAndSettle();

        // Category 1 (Smart): Recently Added -> no drag handles, no Remove from playlist
        await tester.tap(find.byKey(const Key('smart_playlist_recently_added')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
        await tester.tap(find.byKey(const Key('playlist_row_more_/music/a.mp3')));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('Remove from playlist'), findsNothing);
        expect(find.text('Remove from Favorites'), findsNothing);
        // Dismiss context menu & go back
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pumpAndSettle();

        // Category 3 (Custom): Road Mix -> drag handles visible, insertion order first
        await tester.tap(find.text('Road Mix'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('playlist_drag_handle_/music/z.mp3')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('playlist_drag_handle_/music/a.mp3')),
          findsOneWidget,
        );
        final zuluYBefore = tester.getTopLeft(find.text('Zulu Track')).dy;
        final alphaYBefore = tester.getTopLeft(find.text('Alpha Track')).dy;
        expect(zuluYBefore < alphaYBefore, isTrue);

        // Sort by Title column -> Alpha Track moves above Zulu Track & persists
        await tester.tap(find.text('Title'));
        await tester.pumpAndSettle();
        final zuluYAfter = tester.getTopLeft(find.text('Zulu Track')).dy;
        final alphaYAfter = tester.getTopLeft(find.text('Alpha Track')).dy;
        expect(alphaYAfter < zuluYAfter, isTrue);

        final savedSettings = await db.loadSettings();
        expect(
          savedSettings.playlistDetailSorts['pl_step2']?.field,
          PlaylistDetailSortField.title,
        );

        // Remove Alpha Track via row three-dot menu
        await tester.tap(find.byKey(const Key('playlist_row_more_/music/a.mp3')));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('Remove from playlist'), findsOneWidget);
        await tester.tap(find.text('Remove from playlist'));
        await tester.pumpAndSettle();

        expect(find.text('Alpha Track'), findsNothing);
        expect(find.text('Zulu Track'), findsOneWidget);
        expect(find.text('1 Track • Total: 03:00'), findsOneWidget);
      },
    );

    testWidgets(
      'Step 2 Mobile: Favorites Custom sort enters Manual Reorder Mode (blocking multi-select), Done exits, and Remove from Favorites works',
      (tester) async {
        setTestViewport(tester, const Size(430, 860));
        final db = await openTestDatabase(
          tracks: const [
            Track(
              path: '/music/f1.mp3',
              title: 'First Fav',
              artists: ['Artist 1'],
              album: 'Album 1',
              genre: 'Pop',
              duration: 120,
            ),
            Track(
              path: '/music/f2.mp3',
              title: 'Second Fav',
              artists: ['Artist 2'],
              album: 'Album 2',
              genre: 'Pop',
              duration: 150,
            ),
          ],
        );
        await db.toggleFavorite('/music/f1.mp3');
        await db.toggleFavorite('/music/f2.mp3');
        await pumpAuraPlayerApp(tester, db);

        // Open Playlists tab -> Favorites
        await tester.tap(
          find.descendant(
            of: find.byType(MobileSlidingPillNavBar),
            matching: find.text('Playlists'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('smart_playlist_favorites')));
        await tester.pumpAndSettle();

        // Sort button shows Custom with NO arrow icon
        final sortBtn = find.byKey(const Key('playlist_mobile_sort_button'));
        expect(sortBtn, findsOneWidget);
        expect(
          find.descendant(of: sortBtn, matching: find.text('Custom')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: sortBtn,
            matching: find.byIcon(Icons.arrow_upward_rounded),
          ),
          findsNothing,
        );

        // Tap Sort -> select Custom (even though already Custom) -> enters Manual Reorder Mode
        await tester.tap(sortBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom').last);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('playlist_reorder_done_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('playlist_mobile_drag_handle_/music/f1.mp3')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('playlist_mobile_heart_/music/f1.mp3')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('playlist_mobile_more_/music/f1.mp3')),
          findsNothing,
        );

        // Long-press in reorder mode MUST NOT trigger multi-select
        await tester.longPress(find.text('First Fav'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('track_selection_bar')), findsNothing);

        // Tap Done -> exits reorder mode
        await tester.tap(find.byKey(const Key('playlist_reorder_done_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('playlist_mobile_heart_/music/f1.mp3')),
          findsOneWidget,
        );

        // Remove from Favorites via three-dot menu
        await tester.tap(
          find.byKey(const Key('playlist_mobile_more_/music/f1.mp3')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Remove from Favorites'), findsOneWidget);
        await tester.tap(find.text('Remove from Favorites'));
        await tester.pumpAndSettle();
        expect(find.text('First Fav'), findsNothing);
        expect(find.text('Second Fav'), findsOneWidget);
      },
    );

    test(
      'resolvePlaylistCoverTracksFromList reflects live track order changes',
      () {
        const t1 = Track(
          path: '/m/1.mp3',
          title: 'One',
          album: 'Alb1',
          hasEmbeddedArt: true,
        );
        const t2 = Track(
          path: '/m/2.mp3',
          title: 'Two',
          album: 'Alb2',
          hasEmbeddedArt: true,
        );
        const t3 = Track(
          path: '/m/3.mp3',
          title: 'Three',
          album: 'Alb1',
          hasEmbeddedArt: true,
        );

        final initial = resolvePlaylistCoverTracksFromList([t1, t3, t2]);
        expect(initial.map((t) => t.path).toList(), ['/m/1.mp3', '/m/2.mp3']);

        final reordered = resolvePlaylistCoverTracksFromList([t2, t1, t3]);
        expect(reordered.map((t) => t.path).toList(), ['/m/2.mp3', '/m/1.mp3']);
      },
    );
  });
}
