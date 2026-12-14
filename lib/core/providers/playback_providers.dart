import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/lyric_line.dart';
import '../../models/track.dart';
import '../audio/playback_controller.dart';
import '../lyrics/lrc_parser.dart';
import '../metadata/pending_tag_write_service.dart';
import 'library_providers.dart';

/// Singleton [PlaybackController] wired to [AppDatabase] and [LibraryNotifier].
final playbackControllerProvider = Provider<PlaybackController>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final audioHandler = ref.watch(auraAudioHandlerProvider);
  final enableNative = ref.watch(enableNativeAudioProvider);

  final controller = PlaybackController(
    database: db,
    trackLookup: (path) => ref.read(libraryProvider).trackByPath(path),
    onTrackStatsUpdated: (updated) {
      ref.read(libraryProvider.notifier).applyUpdatedTrack(updated);
    },
    onMissingTrack: (path) {
      ref.read(libraryProvider.notifier).removeTrackFromLibrary(path);
    },
    audioHandler: audioHandler,
    enableNativeAudio: enableNative,
  );

  unawaited(controller.initialize());
  ref.onDispose(controller.dispose);
  return controller;
});

/// Reactive [PlaybackSnapshot] stream exposed to UI widgets.
/// Also triggers deferred tag-write flushes (Trigger A) whenever the active
/// track changes or playback stops and releases the previous file handle.
class PlaybackStateNotifier extends Notifier<PlaybackSnapshot> {
  String? _lastActivePath;
  Timer? _flushTimer;

  @override
  PlaybackSnapshot build() {
    final controller = ref.watch(playbackControllerProvider);
    _lastActivePath = controller.state.currentTrackPath;
    final sub = controller.stream.listen((next) {
      final prevPath = _lastActivePath;
      final nextPath = next.currentTrackPath;
      _lastActivePath = nextPath;
      state = next;

      if (prevPath != null && prevPath != nextPath) {
        final db = ref.read(appDatabaseProvider);
        final libNotifier = ref.read(libraryProvider.notifier);
        _flushTimer?.cancel();
        _flushTimer = Timer(const Duration(milliseconds: 150), () {
          if (controller.state.currentTrackPath == prevPath) return;
          unawaited(
            PendingTagWriteService.flushPath(
              db,
              prevPath,
              markPathUpdating: libNotifier.markPathUpdating,
              unmarkPathUpdating: libNotifier.unmarkPathUpdating,
            ),
          );
        });
      }
    });
    ref.onDispose(() {
      _flushTimer?.cancel();
      _flushTimer = null;
      sub.cancel();
    });
    return controller.state;
  }
}

final playbackStateProvider =
    NotifierProvider<PlaybackStateNotifier, PlaybackSnapshot>(
  PlaybackStateNotifier.new,
);

/// Currently active [Track] resolved from `playbackStateProvider` + `libraryProvider`.
final currentTrackProvider = Provider<Track?>((ref) {
  final currentPath =
      ref.watch(playbackStateProvider.select((s) => s.currentTrackPath));
  if (currentPath == null) return null;
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  for (final t in tracks) {
    if (t.path == currentPath) return t;
  }
  return null;
});

/// Per-track persisted lyrics display source (`'auto'` or `'ttml'`/`'json'`/
/// `'lrc'`/`'txt'`/`'embedded'`).
final trackLyricsSourcePrefProvider =
    FutureProvider.family<String, String>((ref, trackPath) async {
  if (trackPath.isEmpty) return 'auto';
  return ref
      .read(appDatabaseProvider)
      .getTrackLyricsSourcePreference(trackPath);
});

/// Automatically loads `.ttml` / `.json` / `.lrc` / `.txt` / embedded lyrics
/// for the active track, respecting any per-track preferred display source.
final currentLyricsProvider = FutureProvider<ParsedLyrics>((ref) async {
  final path =
      ref.watch(playbackStateProvider.select((s) => s.currentTrackPath));
  if (path == null || path.isEmpty) {
    return const ParsedLyrics();
  }
  final preferredSource =
      await ref.watch(trackLyricsSourcePrefProvider(path).future);
  return loadLyricsForTrack(path, preferredSource: preferredSource);
});
