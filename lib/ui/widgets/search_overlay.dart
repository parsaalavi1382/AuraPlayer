import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../views/album_detail_view.dart';
import '../views/artist_detail_view.dart';
import '../views/artists_view.dart';
import '../views/genre_detail_view.dart';
import 'artwork_widget.dart';
import 'common/artist_links_text.dart';
import 'search/search_track_tile.dart';
import 'selection_action_bar.dart';

/// Ranks [items] matching `python/ui/views/search_view.py` `rank_items`:
/// 1. Case-insensitive prefix match (`startsWith`)
/// 2. Case-insensitive substring match (`contains`)
/// 3. Alphabetical fallback
List<T> rankSearchItems<T>(
  List<T> items,
  String query,
  String Function(T item) nameFn,
) {
  final qLower = query.trim().toLowerCase();
  if (qLower.isEmpty) return const [];

  final prefix = <T>[];
  final contains = <T>[];
  for (final item in items) {
    final name = nameFn(item);
    if (name.isEmpty) continue;
    final lower = name.toLowerCase();
    if (lower.startsWith(qLower)) {
      prefix.add(item);
    } else if (lower.contains(qLower)) {
      contains.add(item);
    }
  }
  prefix.sort(
    (a, b) => nameFn(a).toLowerCase().compareTo(nameFn(b).toLowerCase()),
  );
  contains.sort(
    (a, b) => nameFn(a).toLowerCase().compareTo(nameFn(b).toLowerCase()),
  );
  return [...prefix, ...contains];
}

/// Floating modal search overlay for Desktop, modeled 1:1 after
/// `SearchOverlay` in `python/ui/views/search_view.py`.
class DesktopSearchOverlay extends ConsumerWidget {
  final String query;
  final VoidCallback onClose;

  const DesktopSearchOverlay({
    super.key,
    required this.query,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onClose,
      child: Container(
        color: Colors.black.withValues(alpha: 0.45),
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
        child: GestureDetector(
          // Consume clicks inside the modal box so backdrop doesn't dismiss.
          onTap: () {},
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 460,
              maxWidth: 680,
              maxHeight: 540,
            ),
            child: Material(
              color: palette.surface,
              elevation: 16,
              shadowColor: Colors.black.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: palette.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: _CategorizedSearchResults(
                query: query,
                isDesktop: true,
                onItemSelected: onClose,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen dedicated search page for Mobile (`Android` / `iOS`), with
/// an auto-focused top search bar and categorized results matching `python/`.
class MobileSearchPage extends ConsumerStatefulWidget {
  const MobileSearchPage({super.key});

  @override
  ConsumerState<MobileSearchPage> createState() => _MobileSearchPageState();
}

class _MobileSearchPageState extends ConsumerState<MobileSearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
    final matchedTrackPaths = rankSearchItems<Track>(
      tracks,
      _query,
      (t) => t.title,
    ).map((t) => t.path).toList(growable: false);

    return PopScope(
      canPop: !isMultiSelect,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isMultiSelect) {
          ref.read(trackSelectionProvider.notifier).clear();
        }
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        appBar: isMultiSelect
            ? TrackSelectionBar(availablePaths: matchedTrackPaths)
            : AppBar(
                backgroundColor: palette.surface,
                titleSpacing: 0,
                title: TextField(
                  key: const Key('mobile_search_text_field'),
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: true,
                  style: TextStyle(color: palette.textPrimary, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Search tracks, artists, albums, genres...',
                    hintStyle:
                        TextStyle(color: palette.textSecondary, fontSize: 14),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onChanged: (val) => setState(() => _query = val),
                ),
                actions: [
                  if (_query.isNotEmpty)
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: palette.textSecondary,
                      ),
                      onPressed: () {
                        _controller.clear();
                        setState(() => _query = '');
                        _focusNode.requestFocus();
                      },
                    ),
                ],
              ),
        body: _CategorizedSearchResults(
          query: _query,
          isDesktop: false,
          onItemSelected: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

class _CategorizedSearchResults extends ConsumerStatefulWidget {
  final String query;
  final bool isDesktop;
  final VoidCallback onItemSelected;

  const _CategorizedSearchResults({
    required this.query,
    required this.isDesktop,
    required this.onItemSelected,
  });

  @override
  ConsumerState<_CategorizedSearchResults> createState() =>
      _CategorizedSearchResultsState();
}

class _CategorizedSearchResultsState
    extends ConsumerState<_CategorizedSearchResults> {
  final Set<String> _expandedSections = <String>{};

  @override
  void didUpdateWidget(covariant _CategorizedSearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _expandedSections.clear();
    }
  }

  void _openDetailFromSearch(BuildContext context, AlbumGroup album) {
    if (widget.isDesktop) {
      widget.onItemSelected();
      ref.read(detailNavigationProvider.notifier).openAlbum(
            album.albumKey,
            enableHeroTransition: false,
          );
    } else {
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (routeCtx, _, _) => Scaffold(
            backgroundColor: routeCtx.auraColors.bg,
            body: AlbumDetailView(
              albumKey: album.albumKey,
              enableHeroTransition: false,
              skipEntranceAnimation: false,
              onBack: () => Navigator.of(routeCtx).pop(),
              onNavigateToAlbums: () {
                Navigator.of(routeCtx).popUntil((route) => route.isFirst);
                ref.read(detailNavigationProvider.notifier).openAlbum(
                      album.albumKey,
                      enableHeroTransition: false,
                      skipEntranceAnimation: true,
                    );
              },
            ),
          ),
          transitionsBuilder: (_, animation, _, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(-0.08, 0.0),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final albums = ref.watch(albumGroupsProvider);
    final artists = ref.watch(artistGroupsProvider);
    final genres = ref.watch(genreGroupsProvider);
    final (currentTrackPath, isPlaying) = ref.watch(
      playbackStateProvider.select((s) => (s.currentTrackPath, s.isPlaying)),
    );
    final q = widget.query.trim();

    if (q.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(
            'Type to search your library...',
            style: TextStyle(color: palette.textSecondary, fontSize: 14),
          ),
        ),
      );
    }

    final matchedTracks = rankSearchItems<Track>(
      lib.tracks,
      q,
      (t) => '${t.title} ${t.artistsDisplay}',
    );
    final matchedArtists =
        rankSearchItems<ArtistGroup>(artists, q, (a) => a.name);
    final matchedAlbums =
        rankSearchItems<AlbumGroup>(albums, q, (a) => a.albumName);
    final matchedGenres =
        rankSearchItems<GenreGroup>(genres, q, (g) => g.name);
    final matchedPlaylists =
        rankSearchItems<Playlist>(lib.playlists, q, (p) => p.name);

    final hasAny = matchedTracks.isNotEmpty ||
        matchedArtists.isNotEmpty ||
        matchedAlbums.isNotEmpty ||
        matchedGenres.isNotEmpty ||
        matchedPlaylists.isNotEmpty;

    if (!hasAny) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(
            'No results found',
            style: TextStyle(color: palette.textSecondary, fontSize: 15),
          ),
        ),
      );
    }

    final matchedTrackPaths =
        matchedTracks.map((t) => t.path).toList(growable: false);
    final selection = ref.watch(trackSelectionProvider);

    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        widget.isDesktop ? 16 : 92.0 + bottomSafe,
      ),
      shrinkWrap: widget.isDesktop,
      children: [
        if (matchedTracks.isNotEmpty)
          _buildSection<Track>(
            title: 'Tracks',
            items: matchedTracks,
            itemBuilder: (track) {
              final isCurrent = currentTrackPath == track.path;
              return SearchTrackTile(
                track: track,
                query: q,
                isDesktop: widget.isDesktop,
                isCurrent: isCurrent,
                isPlaying: isCurrent && isPlaying,
                isFavorited: lib.favoritePaths.contains(track.path),
                isMultiSelectMode: selection.isActive,
                isMultiSelected: selection.isSelected(track.path),
                visibleTrackPaths: matchedTrackPaths,
                onPlay: () {
                  ref.read(playbackControllerProvider).playAll(
                        matchedTrackPaths,
                        shuffle: ref.read(playbackStateProvider).shuffle,
                        startTrackPath: track.path,
                      );
                },
                onOpenAlbum: () {
                  final album = albums.cast<AlbumGroup?>().firstWhere(
                        (a) => a?.albumKey == track.albumKey,
                        orElse: () => null,
                      );
                  if (album != null) {
                    _openDetailFromSearch(context, album);
                  } else {
                    if (widget.isDesktop) {
                      widget.onItemSelected();
                    }
                    ref.read(detailNavigationProvider.notifier).openAlbum(
                          track.albumKey,
                          enableHeroTransition: false,
                        );
                  }
                },
                onOpenArtist: (artistName) {
                  if (widget.isDesktop) {
                    widget.onItemSelected();
                  }
                  ref.read(detailNavigationProvider.notifier).openArtist(
                        artistName,
                        enableHeroTransition: false,
                      );
                },
              );
            },
          ),
        if (matchedArtists.isNotEmpty)
          _buildSection<ArtistGroup>(
            title: 'Artists',
            items: matchedArtists,
            itemBuilder: (artist) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: ArtistAvatarCollage(artist: artist, size: 40),
              title: SearchHighlightedText(
                text: artist.name,
                query: q,
                baseStyle: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                accentColor: palette.accent,
              ),
              subtitle: Text(
                '${artist.trackCount} track${artist.trackCount == 1 ? '' : 's'}',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              onTap: () {
                if (widget.isDesktop) {
                  widget.onItemSelected();
                  ref.read(detailNavigationProvider.notifier).openArtist(
                        artist.name,
                        enableHeroTransition: false,
                      );
                } else {
                  Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      transitionDuration: const Duration(milliseconds: 320),
                      reverseTransitionDuration:
                          const Duration(milliseconds: 260),
                      pageBuilder: (routeCtx, _, _) => Scaffold(
                        backgroundColor: routeCtx.auraColors.bg,
                        body: ArtistDetailView(
                          artistName: artist.name,
                          enableHeroTransition: false,
                          onBack: () => Navigator.of(routeCtx).pop(),
                        ),
                      ),
                      transitionsBuilder: (_, animation, _, child) {
                        final curved = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        );
                        return FadeTransition(
                          opacity: curved,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(-0.08, 0.0),
                              end: Offset.zero,
                            ).animate(curved),
                            child: child,
                          ),
                        );
                      },
                    ),
                  );
                }
              },
            ),
          ),
        if (matchedAlbums.isNotEmpty)
          _buildSection<AlbumGroup>(
            title: 'Albums',
            items: matchedAlbums,
            itemBuilder: (album) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: ArtworkWidget(
                track: album.representativeArtworkTrack,
                size: 40,
                borderRadius: 6,
              ),
              title: SearchHighlightedText(
                text: album.albumName,
                query: q,
                baseStyle: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                accentColor: palette.accent,
              ),
              subtitle: ArtistLinksText(
                artists: album.albumArtists,
                userEdited: album.hasUserEditedMetadata,
                interactive: widget.isDesktop,
                onArtistTap: (artistName) {
                  widget.onItemSelected();
                  ref.read(detailNavigationProvider.notifier).openArtist(
                        artistName,
                        enableHeroTransition: false,
                      );
                },
                trailingSuffix: ' • ${album.tracks.length} tracks',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              onTap: () => _openDetailFromSearch(context, album),
            ),
          ),
        if (matchedGenres.isNotEmpty)
          _buildSection<GenreGroup>(
            title: 'Genres',
            items: matchedGenres,
            itemBuilder: (genre) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: palette.surfaceSelected,
                child: Icon(
                  Icons.category_rounded,
                  size: 18,
                  color: palette.accent,
                ),
              ),
              title: SearchHighlightedText(
                text: genre.name,
                query: q,
                baseStyle: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                accentColor: palette.accent,
              ),
              subtitle: Text(
                '${genre.trackCount} track${genre.trackCount == 1 ? '' : 's'}',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              onTap: () {
                if (widget.isDesktop) {
                  widget.onItemSelected();
                  ref.read(detailNavigationProvider.notifier).openGenre(
                        genre.name,
                        enableHeroTransition: false,
                      );
                } else {
                  Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      transitionDuration: const Duration(milliseconds: 320),
                      reverseTransitionDuration:
                          const Duration(milliseconds: 260),
                      pageBuilder: (routeCtx, _, _) => Scaffold(
                        backgroundColor: routeCtx.auraColors.bg,
                        body: GenreDetailView(
                          genreName: genre.name,
                          enableHeroTransition: false,
                          onBack: () => Navigator.of(routeCtx).pop(),
                        ),
                      ),
                      transitionsBuilder: (_, animation, _, child) {
                        final curved = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        );
                        return FadeTransition(
                          opacity: curved,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(-0.08, 0.0),
                              end: Offset.zero,
                            ).animate(curved),
                            child: child,
                          ),
                        );
                      },
                    ),
                  );
                }
              },
            ),
          ),
        if (matchedPlaylists.isNotEmpty)
          _buildSection<Playlist>(
            title: 'Playlists',
            items: matchedPlaylists,
            itemBuilder: (pl) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: palette.surfaceSelected,
                child: Icon(
                  Icons.queue_music_rounded,
                  size: 18,
                  color: palette.accent,
                ),
              ),
              title: SearchHighlightedText(
                text: pl.name,
                query: q,
                baseStyle: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                accentColor: palette.accent,
              ),
              subtitle: Text(
                '${pl.trackPaths.length} tracks',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              onTap: pl.trackPaths.isNotEmpty
                  ? () {
                      ref
                          .read(playbackControllerProvider)
                          .playAll(pl.trackPaths);
                      widget.onItemSelected();
                    }
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _buildSection<T>({
    required String title,
    required List<T> items,
    required Widget Function(T item) itemBuilder,
  }) {
    final palette = context.auraColors;
    final expanded = _expandedSections.contains(title);
    final visible = expanded ? items : items.take(5).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(
              title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final item in visible) itemBuilder(item),
          if (items.length > 5)
            TextButton(
              onPressed: () {
                setState(() {
                  if (expanded) {
                    _expandedSections.remove(title);
                  } else {
                    _expandedSections.add(title);
                  }
                });
              },
              child: Text(
                expanded ? 'Show less' : 'View more (${items.length - 5})',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
