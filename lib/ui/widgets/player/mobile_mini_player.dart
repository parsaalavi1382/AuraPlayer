part of '../player_bars.dart';

/// Compact docked mini-player bar shown above bottom navigation on Mobile (`< 700px`).
class MobileMiniPlayerBar extends ConsumerWidget {
  const MobileMiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final isPlaying = ref.watch(
      playbackStateProvider.select((s) => s.isPlaying),
    );
    final currentTrack = ref.watch(currentTrackProvider);
    if (currentTrack == null) return const SizedBox.shrink();

    final ctrl = ref.read(playbackControllerProvider);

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
                  _buildActiveCoverHero(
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
                    key: const Key('mobile_mini_prev_button'),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 38,
                      maxWidth: 38,
                      maxHeight: 38,
                    ),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
                    ),
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      size: 24,
                      color: palette.textPrimary,
                    ),
                    tooltip: 'Previous',
                    onPressed: ctrl.previousTrack,
                  ),
                  AuraLottieIconButton(
                    key: const Key('mobile_mini_play_pause_button'),
                    assetPath: 'assets/lottie/play_pause.json',
                    fallbackIcon: isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    tooltip: isPlaying ? 'Pause' : 'Play',
                    size: 40,
                    buttonSize: 38,
                    speed: 2,
                    isActive: isPlaying,
                    color: palette.textPrimary,
                    onPressed: ctrl.togglePlayPause,
                  ),
                  IconButton(
                    key: const Key('mobile_mini_next_button'),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 38,
                      maxWidth: 38,
                      maxHeight: 38,
                    ),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
                    ),
                    icon: Icon(
                      Icons.skip_next_rounded,
                      size: 24,
                      color: palette.textPrimary,
                    ),
                    tooltip: 'Next',
                    onPressed: ctrl.nextTrack,
                  ),
                ],
              ),
            ),
            _MobileMiniProgressBar(currentTrack: currentTrack),
          ],
        ),
      ),
    );
  }
}


