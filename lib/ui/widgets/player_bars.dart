import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artwork_widget.dart';
import 'side_panel.dart';

/// Persistent 90px bottom transport bar for Desktop (`>= 700px`),
/// matching `BottomBar` in `python/ui/widgets/bottom_bar.py`.
class DesktopBottomTransportBar extends ConsumerWidget {
  final bool isSidePanelOpen;
  final SidePanelTab activeSideTab;
  final ValueChanged<SidePanelTab> onToggleSideTab;

  const DesktopBottomTransportBar({
    super.key,
    required this.isSidePanelOpen,
    required this.activeSideTab,
    required this.onToggleSideTab,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final playback = ref.watch(playbackStateProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final isFav =
        currentTrack != null && favorites.contains(currentTrack.path);
    final ctrl = ref.read(playbackControllerProvider);

    final maxDuration = playback.durationSeconds > 0
        ? playback.durationSeconds
        : (currentTrack?.duration ?? 0.0);
    final currentPos = playback.positionSeconds.clamp(
      0.0,
      maxDuration > 0 ? maxDuration : 0.0,
    );

    return LayoutBuilder(
      builder: (context, barConstraints) {
        final showVolumeSlider = barConstraints.maxWidth >= 900;
        return Container(
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border(top: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              // Left: Artwork + Track info + Favorite
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: currentTrack != null
                          ? () => openFullScreenPlayerModal(context)
                          : null,
                      child: ArtworkWidget(
                        track: currentTrack,
                        size: 56,
                        borderRadius: 8,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentTrack?.title ?? 'No track playing',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            currentTrack?.artistsDisplay ??
                                'Select a folder and pick a track',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (currentTrack != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isFav
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 20,
                          color: isFav ? palette.danger : palette.textSecondary,
                        ),
                        tooltip: 'Toggle Favorite',
                        onPressed: () => ref
                            .read(libraryProvider.notifier)
                            .toggleFavorite(currentTrack.path),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              // Center: Transport buttons + Seek bar
              Expanded(
                flex: 4,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 38,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 34,
                            ),
                            icon: Icon(
                              Icons.shuffle_rounded,
                              size: 18,
                              color: playback.shuffle
                                  ? palette.accent
                                  : palette.textSecondary,
                            ),
                            tooltip: 'Shuffle',
                            onPressed: ctrl.toggleShuffle,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 24,
                              color: palette.textPrimary,
                            ),
                            tooltip: 'Previous',
                            onPressed: ctrl.previousTrack,
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: palette.accent,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(36, 36),
                              maximumSize: const Size(36, 36),
                              padding: EdgeInsets.zero,
                              shape: const CircleBorder(),
                            ),
                            onPressed: ctrl.togglePlayPause,
                            child: Icon(
                              playback.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 24,
                              color: palette.textPrimary,
                            ),
                            tooltip: 'Next',
                            onPressed: ctrl.nextTrack,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 34,
                            ),
                            icon: Icon(
                              playback.repeatMode == AuraRepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              size: 18,
                              color: playback.repeatMode != AuraRepeatMode.off
                                  ? palette.accent
                                  : palette.textSecondary,
                            ),
                            tooltip: 'Repeat: ${playback.repeatMode.storageKey}',
                            onPressed: ctrl.cycleRepeatMode,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 24,
                      child: Row(
                        children: [
                          Text(
                            formatTrackDuration(currentPos),
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: currentPos,
                              min: 0.0,
                              max: maxDuration > 0 ? maxDuration : 1.0,
                              onChanged: maxDuration > 0
                                  ? (val) => ctrl.seek(val)
                                  : null,
                            ),
                          ),
                          Text(
                            formatTrackDuration(maxDuration),
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              // Right: Lyrics/Queue toggles + Volume slider
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.lyrics_outlined,
                        size: 20,
                        color: isSidePanelOpen &&
                                activeSideTab == SidePanelTab.lyrics
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                      tooltip: 'Lyrics Panel',
                      onPressed: () => onToggleSideTab(SidePanelTab.lyrics),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 20,
                        color: isSidePanelOpen &&
                                activeSideTab == SidePanelTab.queue
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                      tooltip: 'Queue Panel',
                      onPressed: () => onToggleSideTab(SidePanelTab.queue),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        playback.isMuted || playback.volume == 0
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 20,
                        color: palette.textSecondary,
                      ),
                      tooltip: 'Mute / Unmute',
                      onPressed: ctrl.toggleMute,
                    ),
                    if (showVolumeSlider)
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: Slider(
                            value: playback.volume.clamp(0.0, 1.0),
                            min: 0.0,
                            max: 1.0,
                            onChanged: ctrl.setVolume,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Compact docked mini-player bar shown above bottom navigation on Mobile (`< 700px`).
class MobileMiniPlayerBar extends ConsumerWidget {
  const MobileMiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final playback = ref.watch(playbackStateProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    if (currentTrack == null) return const SizedBox.shrink();

    final ctrl = ref.read(playbackControllerProvider);
    final dur = playback.durationSeconds > 0
        ? playback.durationSeconds
        : currentTrack.duration;
    final progress =
        dur > 0 ? (playback.positionSeconds / dur).clamp(0.0, 1.0) : 0.0;

    return GestureDetector(
      onTap: () => openFullScreenPlayerModal(context),
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
              child: Row(
                children: [
                  ArtworkWidget(
                    track: currentTrack,
                    size: 44,
                    borderRadius: 8,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currentTrack.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          currentTrack.artistsDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      playback.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: palette.textPrimary,
                    ),
                    onPressed: ctrl.togglePlayPause,
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.skip_next_rounded,
                      color: palette.textPrimary,
                    ),
                    onPressed: ctrl.nextTrack,
                  ),
                ],
              ),
            ),
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(12),
              ),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2.5,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the full-screen AuraPlayer modal overlay (with blurred album-art
/// backdrop, large cover art, transport controls, synced lyrics, and queue).
void openFullScreenPlayerModal(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const FullScreenPlayerSheet(),
  );
}

enum _PlayerCenterMode { artwork, lyrics, queue }

class FullScreenPlayerSheet extends ConsumerStatefulWidget {
  const FullScreenPlayerSheet({super.key});

  @override
  ConsumerState<FullScreenPlayerSheet> createState() =>
      _FullScreenPlayerSheetState();
}

class _FullScreenPlayerSheetState extends ConsumerState<FullScreenPlayerSheet> {
  _PlayerCenterMode _mode = _PlayerCenterMode.artwork;

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final playback = ref.watch(playbackStateProvider);
    final track = ref.watch(currentTrackProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final isFav = track != null && favorites.contains(track.path);
    final ctrl = ref.read(playbackControllerProvider);

    final maxDuration = playback.durationSeconds > 0
        ? playback.durationSeconds
        : (track?.duration ?? 0.0);
    final pos = playback.positionSeconds.clamp(
      0.0,
      maxDuration > 0 ? maxDuration : 0.0,
    );

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: Scaffold(
        backgroundColor: palette.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Dynamic blurred album-art backdrop matching `player_screen.py`.
            if (track?.artworkPath != null && track!.artworkPath!.isNotEmpty)
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: Image.file(
                    File(track.artworkPath!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            Positioned.fill(
              child: ColoredBox(
                color: palette.bg.withValues(alpha: 0.72),
              ),
            ),

            // Foreground player layout
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 28,
                            color: palette.textPrimary,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        SegmentedButton<_PlayerCenterMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: _PlayerCenterMode.artwork,
                              label: Text('Art'),
                            ),
                            ButtonSegment(
                              value: _PlayerCenterMode.lyrics,
                              label: Text('Lyrics'),
                            ),
                            ButtonSegment(
                              value: _PlayerCenterMode.queue,
                              label: Text('Queue'),
                            ),
                          ],
                          selected: {_mode},
                          onSelectionChanged: (sel) {
                            setState(() => _mode = sel.first);
                          },
                        ),
                        const Spacer(),
                        if (track != null)
                          IconButton(
                            icon: Icon(
                              isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFav
                                  ? palette.danger
                                  : palette.textSecondary,
                            ),
                            onPressed: () => ref
                                .read(libraryProvider.notifier)
                                .toggleFavorite(track.path),
                          ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: switch (_mode) {
                      _PlayerCenterMode.artwork => Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final artDim = box.biggest.shortestSide.clamp(
                                  160.0,
                                  340.0,
                                );
                                return ArtworkWidget(
                                  track: track,
                                  size: artDim,
                                  borderRadius: 16,
                                );
                              },
                            ),
                          ),
                        ),
                      _PlayerCenterMode.lyrics => const QueueAndLyricsPanel(
                          initialTab: SidePanelTab.lyrics,
                          transparentBackground: true,
                          showHeader: false,
                        ),
                      _PlayerCenterMode.queue => const QueueAndLyricsPanel(
                          initialTab: SidePanelTab.queue,
                          transparentBackground: true,
                          showHeader: false,
                        ),
                    },
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        Text(
                          track?.title ?? 'No track playing',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          track?.artistsDisplay ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Slider(
                          value: pos,
                          min: 0.0,
                          max: maxDuration > 0 ? maxDuration : 1.0,
                          onChanged: maxDuration > 0
                              ? (v) => ctrl.seek(v)
                              : null,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                formatTrackDuration(pos),
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                formatTrackDuration(maxDuration),
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: playback.shuffle
                                    ? palette.accent
                                    : palette.textSecondary,
                              ),
                              onPressed: ctrl.toggleShuffle,
                            ),
                            IconButton(
                              iconSize: 32,
                              icon: Icon(
                                Icons.skip_previous_rounded,
                                color: palette.textPrimary,
                              ),
                              onPressed: ctrl.previousTrack,
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: palette.accent,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(60, 60),
                                shape: const CircleBorder(),
                              ),
                              onPressed: ctrl.togglePlayPause,
                              child: Icon(
                                playback.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 32,
                              ),
                            ),
                            IconButton(
                              iconSize: 32,
                              icon: Icon(
                                Icons.skip_next_rounded,
                                color: palette.textPrimary,
                              ),
                              onPressed: ctrl.nextTrack,
                            ),
                            IconButton(
                              icon: Icon(
                                playback.repeatMode == AuraRepeatMode.one
                                    ? Icons.repeat_one_rounded
                                    : Icons.repeat_rounded,
                                color:
                                    playback.repeatMode != AuraRepeatMode.off
                                        ? palette.accent
                                        : palette.textSecondary,
                              ),
                              onPressed: ctrl.cycleRepeatMode,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
