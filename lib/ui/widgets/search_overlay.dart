import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artwork_widget.dart';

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
    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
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
            hintStyle: TextStyle(color: palette.textSecondary, fontSize: 14),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onChanged: (val) => setState(() => _query = val),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              icon: Icon(Icons.close_rounded, color: palette.textSecondary),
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

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final lib = ref.watch(libraryProvider);
    final albums = ref.watch(albumGroupsProvider);
    final artists = ref.watch(artistGroupsProvider);
    final genres = ref.watch(genreGroupsProvider);
    final playback = ref.watch(playbackStateProvider);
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

    return ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: widget.isDesktop,
      children: [
        if (matchedTracks.isNotEmpty)
          _buildSection<Track>(
            title: 'Tracks',
            items: matchedTracks,
            itemBuilder: (track) => _SearchTrackRow(
              track: track,
              query: q,
              isDesktop: widget.isDesktop,
              isPlaying:
                  playback.currentTrackPath == track.path && playback.isPlaying,
              onPlay: () {
                final paths = matchedTracks.map((t) => t.path).toList();
                ref.read(playbackControllerProvider).playAll(
                      paths,
                      shuffle: playback.shuffle,
                      startTrackPath: track.path,
                    );
                widget.onItemSelected();
              },
            ),
          ),
        if (matchedArtists.isNotEmpty)
          _buildSection<ArtistGroup>(
            title: 'Artists',
            items: matchedArtists,
            itemBuilder: (artist) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: palette.surfaceSelected,
                child: Text(
                  artist.name.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              title: _HighlightedText(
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
                ref.read(playbackControllerProvider).playAll(
                      artist.tracks.map((t) => t.path).toList(),
                    );
                widget.onItemSelected();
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
              title: _HighlightedText(
                text: album.albumName,
                query: q,
                baseStyle: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                accentColor: palette.accent,
              ),
              subtitle: Text(
                '${album.albumArtists.join(', ')} • ${album.tracks.length} tracks',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              onTap: () {
                ref.read(playbackControllerProvider).playAll(
                      album.tracks.map((t) => t.path).toList(),
                    );
                widget.onItemSelected();
              },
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
              title: _HighlightedText(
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
                ref.read(playbackControllerProvider).playAll(
                      genre.tracks.map((t) => t.path).toList(),
                    );
                widget.onItemSelected();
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
              title: _HighlightedText(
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

class _SearchTrackRow extends StatefulWidget {
  final Track track;
  final String query;
  final bool isDesktop;
  final bool isPlaying;
  final VoidCallback onPlay;

  const _SearchTrackRow({
    required this.track,
    required this.query,
    required this.isDesktop,
    required this.isPlaying,
    required this.onPlay,
  });

  @override
  State<_SearchTrackRow> createState() => _SearchTrackRowState();
}

class _SearchTrackRowState extends State<_SearchTrackRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.isDesktop ? null : widget.onPlay,
        onDoubleTap: widget.isDesktop ? widget.onPlay : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _hovered ? palette.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.onPlay,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ArtworkWidget(
                            track: widget.track,
                            size: 42,
                            borderRadius: 6,
                          ),
                          if (widget.isPlaying || _hovered)
                            BackdropFilter(
                              filter: ui.ImageFilter.blur(
                                sigmaX: 1.5,
                                sigmaY: 1.5,
                              ),
                              child: Container(
                                color: Colors.black.withValues(alpha: 0.48),
                                alignment: Alignment.center,
                                child: Icon(
                                  widget.isPlaying
                                      ? Icons.graphic_eq_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HighlightedText(
                      text: widget.track.title,
                      query: widget.query,
                      baseStyle: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                      accentColor: palette.accent,
                    ),
                    const SizedBox(height: 2),
                    _HighlightedText(
                      text: widget.track.artistsDisplay,
                      query: widget.query,
                      baseStyle: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                      accentColor: palette.accent,
                    ),
                  ],
                ),
              ),
              Text(
                formatTrackDuration(widget.track.duration),
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HighlightedText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle baseStyle;
  final Color accentColor;

  const _HighlightedText({
    required this.text,
    required this.query,
    required this.baseStyle,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final lowerText = text.toLowerCase();
    final lowerQ = q.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;

    while (true) {
      final idx = lowerText.indexOf(lowerQ, start);
      if (idx < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: baseStyle));
        }
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx), style: baseStyle));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: baseStyle.copyWith(
            color: accentColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = idx + q.length;
    }

    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(children: spans),
    );
  }
}
