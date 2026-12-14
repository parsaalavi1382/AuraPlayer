import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Color, VoidCallback, Widget;

/// Root library tab that originated a detail route (used to determine whether
/// clicking a sidebar tab should perform a `Hero` return flight back to that
/// tab or immediately clear the detail stack without `Hero` flight).
enum DetailOriginTab {
  tracks,
  albums,
  artists,
  genres,
  playlists,
  settings,
}

/// Base class for entries in AuraPlayer's stateful detail navigation stack
/// (extensible to future Artist, Genre, and Playlist detail views).
sealed class DetailRouteEntry {
  final int id;
  final DetailOriginTab? originTab;
  final bool enableHeroTransition;
  final bool skipEntranceAnimation;

  const DetailRouteEntry({
    required this.id,
    this.originTab,
    this.enableHeroTransition = false,
    this.skipEntranceAnimation = false,
  });
}

/// Route entry representing an open `AlbumDetailView`.
class AlbumDetailRouteEntry extends DetailRouteEntry {
  final String albumKey;

  const AlbumDetailRouteEntry({
    required super.id,
    required this.albumKey,
    super.originTab,
    super.enableHeroTransition = false,
    super.skipEntranceAnimation = false,
  });
}

/// Route entry representing an open `ArtistDetailView`.
class ArtistDetailRouteEntry extends DetailRouteEntry {
  final String artistName;

  const ArtistDetailRouteEntry({
    required super.id,
    required this.artistName,
    super.originTab,
    super.enableHeroTransition = false,
    super.skipEntranceAnimation = false,
  });
}

/// Route entry representing an open `GenreDetailView`.
class GenreDetailRouteEntry extends DetailRouteEntry {
  final String genreName;

  const GenreDetailRouteEntry({
    required super.id,
    required this.genreName,
    super.originTab,
    super.enableHeroTransition = false,
    super.skipEntranceAnimation = false,
  });
}

/// Route entry representing an open `PlaylistDetailView`.
class PlaylistDetailRouteEntry extends DetailRouteEntry {
  final String playlistId;

  const PlaylistDetailRouteEntry({
    required super.id,
    required this.playlistId,
    super.originTab,
    super.enableHeroTransition = false,
    super.skipEntranceAnimation = false,
  });
}

/// Stateful multi-level detail navigation stack (`List<DetailRouteEntry>`).
///
/// Supports pushing multiple detail levels (`Artist -> Album`, `Album A -> B`,
/// `Search -> Album`), popping one level at a time, and resetting cleanly when
/// switching Desktop sidebar tabs. The Full-Screen Player is a transient modal
/// overlay and is never stored in this stack.
class DetailNavigationNotifier extends Notifier<List<DetailRouteEntry>> {
  int _nextId = 1;
  bool _skipNextExitAnimation = false;

  /// Consumes the one-shot flag indicating that the next stack clear should
  /// remove detail routes immediately with zero Hero flight or exit animation.
  bool consumeSkipExitAnimation() {
    final value = _skipNextExitAnimation;
    _skipNextExitAnimation = false;
    return value;
  }

  @override
  List<DetailRouteEntry> build() => const [];

  void openAlbum(
    String albumKey, {
    DetailOriginTab? originTab,
    bool enableHeroTransition = false,
    bool skipEntranceAnimation = false,
  }) {
    if (albumKey.isEmpty) return;
    if (state.isNotEmpty) {
      final top = state.last;
      if (top is AlbumDetailRouteEntry && top.albumKey == albumKey) {
        return;
      }
    }
    state = [
      ...state,
      AlbumDetailRouteEntry(
        id: _nextId++,
        albumKey: albumKey,
        originTab: originTab,
        enableHeroTransition: enableHeroTransition,
        skipEntranceAnimation: skipEntranceAnimation,
      ),
    ];
  }

  /// Replaces [oldAlbumKey] with [newAlbumKey] in-place on any open
  /// [AlbumDetailRouteEntry] (preserving route `id`, `originTab`, and Hero
  /// settings) so renaming an album or changing its album artist keeps the open
  /// `AlbumDetailView` synchronized without popping or showing an empty state.
  void updateAlbumKey(String oldAlbumKey, String newAlbumKey) {
    if (oldAlbumKey == newAlbumKey || newAlbumKey.isEmpty) return;
    var changed = false;
    final next = state.map((entry) {
      if (entry is AlbumDetailRouteEntry && entry.albumKey == oldAlbumKey) {
        changed = true;
        return AlbumDetailRouteEntry(
          id: entry.id,
          albumKey: newAlbumKey,
          originTab: entry.originTab,
          enableHeroTransition: entry.enableHeroTransition,
          skipEntranceAnimation: entry.skipEntranceAnimation,
        );
      }
      return entry;
    }).toList(growable: false);
    if (changed) {
      state = next;
    }
  }

  void openArtist(
    String artistName, {
    DetailOriginTab? originTab,
    bool enableHeroTransition = false,
    bool skipEntranceAnimation = false,
  }) {
    final trimmed = artistName.trim();
    if (trimmed.isEmpty) return;
    if (state.isNotEmpty) {
      final top = state.last;
      if (top is ArtistDetailRouteEntry &&
          top.artistName.trim().toLowerCase() == trimmed.toLowerCase()) {
        return;
      }
    }
    state = [
      ...state,
      ArtistDetailRouteEntry(
        id: _nextId++,
        artistName: trimmed,
        originTab: originTab,
        enableHeroTransition: enableHeroTransition,
        skipEntranceAnimation: skipEntranceAnimation,
      ),
    ];
  }

  void openGenre(
    String genreName, {
    DetailOriginTab? originTab,
    bool enableHeroTransition = false,
    bool skipEntranceAnimation = false,
  }) {
    final trimmed = genreName.trim();
    if (trimmed.isEmpty) return;
    if (state.isNotEmpty) {
      final top = state.last;
      if (top is GenreDetailRouteEntry &&
          top.genreName.trim().toLowerCase() == trimmed.toLowerCase()) {
        return;
      }
    }
    state = [
      ...state,
      GenreDetailRouteEntry(
        id: _nextId++,
        genreName: trimmed,
        originTab: originTab,
        enableHeroTransition: enableHeroTransition,
        skipEntranceAnimation: skipEntranceAnimation,
      ),
    ];
  }

  void openPlaylist(
    String playlistId, {
    DetailOriginTab? originTab,
    bool enableHeroTransition = false,
    bool skipEntranceAnimation = false,
  }) {
    final trimmed = playlistId.trim();
    if (trimmed.isEmpty) return;
    if (state.isNotEmpty) {
      final top = state.last;
      if (top is PlaylistDetailRouteEntry && top.playlistId == trimmed) {
        return;
      }
    }
    state = [
      ...state,
      PlaylistDetailRouteEntry(
        id: _nextId++,
        playlistId: trimmed,
        originTab: originTab,
        enableHeroTransition: enableHeroTransition,
        skipEntranceAnimation: skipEntranceAnimation,
      ),
    ];
  }

  DetailRouteEntry? popDetail() {
    if (state.isEmpty) return null;
    _skipNextExitAnimation = false;
    final popped = state.last;
    state = state.sublist(0, state.length - 1);
    return popped;
  }

  void clearDetails({bool skipExitAnimation = false}) {
    if (state.isEmpty) return;
    _skipNextExitAnimation = skipExitAnimation;
    state = const [];
  }

  /// Removes all detail history entries matching [playlistId] so deleting a
  /// playlist pops the active detail view and prevents Back from returning to it.
  void removePlaylistRoutes(
    String playlistId, {
    bool skipExitAnimation = true,
  }) {
    final trimmed = playlistId.trim();
    if (trimmed.isEmpty || state.isEmpty) return;
    final filtered = state
        .where(
          (entry) =>
              entry is! PlaylistDetailRouteEntry || entry.playlistId != trimmed,
        )
        .toList(growable: false);
    if (filtered.length == state.length) return;
    _skipNextExitAnimation = skipExitAnimation;
    state = filtered;
  }
}

final detailNavigationProvider =
    NotifierProvider<DetailNavigationNotifier, List<DetailRouteEntry>>(
  DetailNavigationNotifier.new,
);

/// Active [DetailRouteEntry] at the top of the stack, or `null`.
final activeDetailEntryProvider = Provider<DetailRouteEntry?>((ref) {
  final stack = ref.watch(detailNavigationProvider);
  return stack.isEmpty ? null : stack.last;
});

/// Active [AlbumDetailRouteEntry] at the top of the stack, or `null`.
final activeAlbumTargetProvider = Provider<AlbumDetailRouteEntry?>((ref) {
  final top = ref.watch(activeDetailEntryProvider);
  return top is AlbumDetailRouteEntry ? top : null;
});

/// Convenience provider exposing just the active `albumKey` (or `null`).
final activeAlbumKeyProvider = Provider<String?>((ref) {
  return ref.watch(activeAlbumTargetProvider)?.albumKey;
});

/// Live sticky-scroll state published by any detail view using
/// `DetailPageScaffold` so `MainShell`'s Desktop top bar can crossfade between
/// `[←] + centered Search` (unscrolled) and `[←] + Title + Actions` (scrolled),
/// or swap to the detail page's `selectionActionBar` during multi-select.
class DetailStickyHeaderState {
  final String routeId;
  final String title;
  final bool isCollapsed;
  final Color? tintColor;
  final List<Widget> desktopStickyActions;
  final VoidCallback onBack;
  final bool isMultiSelectActive;
  final Widget? selectionActionBar;

  const DetailStickyHeaderState({
    required this.routeId,
    required this.title,
    required this.isCollapsed,
    required this.tintColor,
    required this.desktopStickyActions,
    required this.onBack,
    this.isMultiSelectActive = false,
    this.selectionActionBar,
  });
}

class DetailStickyHeaderNotifier extends Notifier<DetailStickyHeaderState?> {
  @override
  DetailStickyHeaderState? build() => null;

  void update(DetailStickyHeaderState next) {
    if (!ref.mounted) return;
    state = next;
  }

  void clearFor(String routeId) {
    if (!ref.mounted) return;
    if (state?.routeId == routeId) {
      state = null;
    }
  }
}

final detailStickyHeaderProvider =
    NotifierProvider<DetailStickyHeaderNotifier, DetailStickyHeaderState?>(
  DetailStickyHeaderNotifier.new,
);
