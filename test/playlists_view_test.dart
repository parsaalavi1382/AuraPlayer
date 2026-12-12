import 'package:auraplayer/models/track.dart';
import 'package:auraplayer/ui/widgets/navigation/sliding_pill_nav_bar.dart';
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
  });
}
