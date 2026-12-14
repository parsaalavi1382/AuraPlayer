import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/artist_splitter.dart';
import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../../views/artists_view.dart';
import '../detail/entity_hero_artwork.dart';

/// Handles Mobile "Go to artist" navigation for [track]:
/// - If [track] has a single artist, immediately navigates to `ArtistDetailView`.
/// - If [track] has 2+ artists, opens a `Choose artist` modal bottom sheet
///   showing each artist's circular `EntityHeroArtwork` avatar + name.
Future<void> handleMobileGoToArtist({
  required BuildContext context,
  required WidgetRef ref,
  required Track track,
  VoidCallback? beforeNavigate,
  bool skipEntranceAnimation = false,
}) {
  return handleMobileGoToArtistsList(
    context: context,
    ref: ref,
    rawArtists: track.artists,
    fallbackTracks: [track],
    beforeNavigate: beforeNavigate,
    skipEntranceAnimation: skipEntranceAnimation,
    userEdited: track.isMetadataUserEdited,
  );
}

/// Shared Mobile artist navigation helper for any entity (Track or Album):
/// parses [rawArtists] with `artist_splitter.dart`, navigates directly to
/// `ArtistDetailView` when 1 artist, or opens the `Choose artist` bottom sheet
/// with circular `EntityHeroArtwork` avatars when 2+ artists.
Future<void> handleMobileGoToArtistsList({
  required BuildContext context,
  required WidgetRef ref,
  required List<String> rawArtists,
  List<Track> fallbackTracks = const [],
  VoidCallback? beforeNavigate,
  bool skipEntranceAnimation = false,
  bool userEdited = false,
}) async {
  final activeSeparators = ref.read(appSettingsProvider).activeSeparators;
  final artists = splitArtists(
    rawArtists,
    activeSeparators,
    userEdited: userEdited,
  );
  if (artists.isEmpty) return;

  void openArtist(String artistName) {
    beforeNavigate?.call();
    ref.read(detailNavigationProvider.notifier).openArtist(
          artistName,
          enableHeroTransition: false,
          skipEntranceAnimation: skipEntranceAnimation,
        );
  }

  if (artists.length == 1) {
    openArtist(artists.first);
    return;
  }

  final allArtistGroups = ref.read(artistGroupsProvider);
  ArtistGroup resolveGroup(String name) {
    final norm = name.trim().toLowerCase();
    for (final g in allArtistGroups) {
      if (g.name.trim().toLowerCase() == norm) return g;
    }
    return ArtistGroup(name: name, tracks: fallbackTracks);
  }

  final palette = context.auraColors;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'Choose artist',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: artists.length,
                itemBuilder: (ctx, index) {
                  final artistName = artists[index];
                  final group = resolveGroup(artistName);
                  return ListTile(
                    leading: EntityHeroArtwork(
                      entityType: EntityHeroType.artist,
                      entityId: artistName,
                      size: 42,
                      shape: BoxShape.circle,
                      enableHero: false,
                      child: ArtistAvatarCollage(artist: group, size: 42),
                    ),
                    title: Text(
                      artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      openArtist(artistName);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
