import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/library_groups.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../../views/genres_view.dart';
import '../detail/entity_hero_artwork.dart';

/// Handles Mobile "Go to genre" navigation for [track]:
/// - Parses `track.genre` via the shared `splitGenres` helper.
/// - If the track has 0 or 1 genre, navigates directly to `GenreDetailView`.
/// - If the track has 2+ genres, opens a `Choose genre` modal bottom sheet
///   showing each genre's circular `EntityHeroArtwork` collage + name.
Future<void> handleMobileGoToGenre({
  required BuildContext context,
  required WidgetRef ref,
  required Track track,
  VoidCallback? beforeNavigate,
  bool skipEntranceAnimation = false,
}) async {
  final settings = ref.read(libraryProvider).settings;
  final parsedGenres = splitGenres(
    track.genre,
    normalizeTitleCase: true,
    userEdited: track.isMetadataUserEdited,
    multiGenreEnabled: settings.multiGenreEnabled,
    activeSeparators: settings.activeGenreSeparators,
  );

  void openGenre(String genreName) {
    beforeNavigate?.call();
    ref.read(detailNavigationProvider.notifier).openGenre(
          genreName,
          enableHeroTransition: false,
          skipEntranceAnimation: skipEntranceAnimation,
        );
  }

  if (parsedGenres.isEmpty) {
    openGenre('Unknown Genre');
    return;
  }

  if (parsedGenres.length == 1) {
    openGenre(parsedGenres.first);
    return;
  }

  final allGenreGroups = ref.read(genreGroupsProvider);
  GenreGroup resolveGroup(String name) {
    final norm = name.trim().toLowerCase();
    for (final g in allGenreGroups) {
      if (g.name.trim().toLowerCase() == norm) return g;
    }
    return GenreGroup(name: name, tracks: [track]);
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
                'Choose genre',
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
                itemCount: parsedGenres.length,
                itemBuilder: (ctx, index) {
                  final genreName = parsedGenres[index];
                  final group = resolveGroup(genreName);
                  return ListTile(
                    leading: EntityHeroArtwork(
                      entityType: EntityHeroType.genre,
                      entityId: group.name,
                      size: 42,
                      shape: BoxShape.circle,
                      enableHero: false,
                      child: GenreAvatarCollage(genre: group, size: 42),
                    ),
                    title: Text(
                      group.name,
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
                      openGenre(group.name);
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
