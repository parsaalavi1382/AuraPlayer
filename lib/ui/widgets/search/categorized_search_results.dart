part of '../search_overlay.dart';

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

  PageRouteBuilder<void> _buildMobileSearchDetailRoute(
    Widget Function(BuildContext routeCtx) bodyBuilder,
  ) {
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (routeCtx, _, _) => Scaffold(
        backgroundColor: routeCtx.auraColors.bg,
        body: bodyBuilder(routeCtx),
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
    );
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
        _buildMobileSearchDetailRoute(
          (routeCtx) => AlbumDetailView(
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
                    _buildMobileSearchDetailRoute(
                      (routeCtx) => ArtistDetailView(
                        artistName: artist.name,
                        enableHeroTransition: false,
                        onBack: () => Navigator.of(routeCtx).pop(),
                      ),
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
                    _buildMobileSearchDetailRoute(
                      (routeCtx) => GenreDetailView(
                        genreName: genre.name,
                        enableHeroTransition: false,
                        onBack: () => Navigator.of(routeCtx).pop(),
                      ),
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
