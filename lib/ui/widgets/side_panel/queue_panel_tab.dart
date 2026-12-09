import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../synced_lyrics_view.dart';
import 'queue_track_tile.dart';

/// Queue tab body inside `QueueAndLyricsPanel` with drag-to-reorder and
/// auto-scroll to the active queue item when shown.
class QueuePanelTab extends ConsumerStatefulWidget {
  final bool isVisible;
  final ValueChanged<Track>? onNavigateToAlbum;
  final ValueChanged<String>? onNavigateToArtist;

  const QueuePanelTab({
    super.key,
    this.isVisible = true,
    this.onNavigateToAlbum,
    this.onNavigateToArtist,
  });

  @override
  ConsumerState<QueuePanelTab> createState() => _QueuePanelTabState();
}

class _QueuePanelTabState extends ConsumerState<QueuePanelTab> {
  static const double _kQueueItemExtent = 56.0;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void didUpdateWidget(covariant QueuePanelTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isVisible && widget.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent() {
    if (!mounted || !_scrollController.hasClients) return;
    final idx = ref.read(playbackStateProvider).queueIndex;
    if (idx < 0) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final target = (idx * _kQueueItemExtent - 8.0).clamp(0.0, maxExtent);
    _scrollController.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final (queue, queueIndex, isPlaying) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.queue, s.queueIndex, s.isPlaying),
      ),
    );
    final library = ref.watch(libraryProvider);

    if (queue.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.queue_music_rounded,
                size: 40,
                color: palette.textSecondary.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                'Queue is empty',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select a song or click Play All to start listening.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: ReorderableListView.builder(
        scrollController: _scrollController,
        itemExtent: _kQueueItemExtent,
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: queue.length,
        onReorderItem: (oldIndex, newIndex) {
          ref.read(playbackControllerProvider).reorderQueue(oldIndex, newIndex);
        },
        itemBuilder: (context, index) {
          final path = queue[index];
          final track = library.trackByPath(path) ??
              Track(path: path, title: path.split(RegExp(r'[\\/]')).last);
          final isCurrent = index == queueIndex;

          return QueueTrackTile(
            key: ValueKey('queue_$path'),
            index: index,
            track: track,
            isCurrent: isCurrent,
            isPlaying: isPlaying,
            onPlay: () =>
                ref.read(playbackControllerProvider).playQueueIndex(index),
            onRemove: () =>
                ref.read(playbackControllerProvider).removeFromQueue(path),
            onNavigateToAlbum: widget.onNavigateToAlbum ??
                (t) => ref
                    .read(detailNavigationProvider.notifier)
                    .openAlbum(t.albumKey),
            onNavigateToArtist: widget.onNavigateToArtist,
            showMobileAlbumMenu: widget.onNavigateToAlbum != null,
          );
        },
      ),
    );
  }
}

/// Lyrics tab wrapper inside `QueueAndLyricsPanel`.
class LyricsPanelTab extends StatelessWidget {
  final bool compact;

  const LyricsPanelTab({
    super.key,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    return SyncedLyricsView(compact: compact);
  }
}
