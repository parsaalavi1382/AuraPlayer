part of '../player_bars.dart';

/// Fixed height of the docked Desktop bottom transport bar.
const double kDesktopMiniPlayerHeight = 94.0;

/// Persistent 94px bottom transport bar for Desktop (`>= 700px`),
/// matching `BottomBar` in `python/ui/widgets/bottom_bar.py`.
class DesktopBottomTransportBar extends ConsumerWidget {
  final bool isSidePanelOpen;
  final SidePanelTab activeSideTab;
  final ValueChanged<SidePanelTab> onToggleSideTab;
  final VoidCallback? onExpand;
  final bool hideCoverArtwork;
  final bool transparentBackground;

  const DesktopBottomTransportBar({
    super.key,
    required this.isSidePanelOpen,
    required this.activeSideTab,
    required this.onToggleSideTab,
    this.onExpand,
    this.hideCoverArtwork = false,
    this.transparentBackground = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final (isPlaying, shuffle, repeatMode, volume, isMuted) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.isPlaying, s.shuffle, s.repeatMode, s.volume, s.isMuted),
      ),
    );
    final currentTrack = ref.watch(currentTrackProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final isFav = currentTrack != null && favorites.contains(currentTrack.path);
    final ctrl = ref.read(playbackControllerProvider);

    return LayoutBuilder(
      builder: (context, barConstraints) {
        final showVolumeSlider = barConstraints.maxWidth >= 820;
        return GestureDetector(
          key: const Key('desktop_bottom_bar_background'),
          behavior: HitTestBehavior.opaque,
          onTap: currentTrack != null
              ? (onExpand ?? () => openFullScreenPlayerModal(context))
              : null,
          child: Container(
            height: kDesktopMiniPlayerHeight,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color:
                  transparentBackground ? Colors.transparent : palette.surface,
              border: Border(
                top: BorderSide(
                  color: transparentBackground
                      ? Colors.transparent
                      : palette.border,
                ),
              ),
            ),
            child: Row(
              children: [
                // Left: Rounded square album art + Track Title & Artist Name
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Visibility(
                        visible: !hideCoverArtwork,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: _buildActiveCoverHero(
                          track: currentTrack,
                          size: 60,
                          borderRadius: 8,
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          HoverableLinkText(
                            text: currentTrack?.title ?? 'No track playing',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                            onTap: currentTrack != null
                                ? () => ref
                                    .read(detailNavigationProvider.notifier)
                                    .openAlbum(currentTrack.albumKey)
                                : null,
                          ),
                          const SizedBox(height: 2),
                          if (currentTrack != null)
                            ArtistLinksText(
                              artists: currentTrack.artists,
                              userEdited: currentTrack.isMetadataUserEdited,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                              ),
                            )
                          else
                            Text(
                              'Select a track to play',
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
                  ],
                ),
              ),

                const SizedBox(width: 12),

                // Center: Transport controls (prominent circular Play/Pause + Lottie) + Seek bar
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        height: 46,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _DesktopHoverScale(
                              child: AuraLottieIconButton(
                                key: const Key('desktop_bar_shuffle_button'),
                                assetPath: 'assets/lottie/shuffle.json',
                                fallbackIcon: Icons.shuffle_rounded,
                                tooltip: 'Shuffle',
                                size: 18,
                                buttonSize: 36,
                                speed: 2.5,
                                startFraction: 1.0,
                                endFraction: 0.0,
                                isActive: shuffle,
                                color: shuffle
                                    ? palette.accent
                                    : palette.textSecondary,
                                onPressed: ctrl.toggleShuffle,
                              ),
                            ),
                            _DesktopHoverScale(
                              child: IconButton(
                                key: const Key('desktop_bar_prev_button'),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                  maxWidth: 36,
                                  maxHeight: 36,
                                ),
                                style: IconButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
                                ),
                                icon: Icon(
                                  Icons.skip_previous_rounded,
                                  size: 22,
                                  color: palette.textPrimary,
                                ),
                                tooltip: 'Previous',
                                onPressed: ctrl.previousTrack,
                              ),
                            ),
                            const SizedBox(width: 6),
                            _DesktopHoverScale(
                              child: Container(
                                key: const Key('desktop_bar_play_pause_circle'),
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: palette.accent,
                                  shape: BoxShape.circle,
                                ),
                                child: AuraLottieIconButton(
                                  key: const Key(
                                    'desktop_bar_play_pause_button',
                                  ),
                                  assetPath: 'assets/lottie/play_pause.json',
                                  fallbackIcon: isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  tooltip: isPlaying ? 'Pause' : 'Play',
                                  size: 30,
                                  buttonSize: 32,
                                  speed: 2.5,
                                  isActive: isPlaying,
                                  color: Colors.white,
                                  onPressed: ctrl.togglePlayPause,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _DesktopHoverScale(
                              child: IconButton(
                                key: const Key('desktop_bar_next_button'),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                  maxWidth: 36,
                                  maxHeight: 36,
                                ),
                                style: IconButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
                                ),
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  size: 22,
                                  color: palette.textPrimary,
                                ),
                                tooltip: 'Next',
                                onPressed: ctrl.nextTrack,
                              ),
                            ),
                            _DesktopHoverScale(
                              child: AuraRepeatLottieButton(
                                key: const Key('desktop_bar_repeat_button'),
                                mode: repeatMode,
                                activeColor: palette.accent,
                                inactiveColor: palette.textSecondary,
                                size: 19,
                                buttonSize: 36,
                                onPressed: ctrl.cycleRepeatMode,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _DesktopBottomSeekBar(currentTrack: currentTrack),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // Right (Two-Row Stacked Layout):
                // Top row: Heart (Favorite), Lyrics, Queue, Headphones/Full-Screen
                // Bottom row: Volume slider + Mute Lottie on far right
                Expanded(
                  flex: 3,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SizedBox(
                        height: 36,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _DesktopHoverScale(
                              child: AuraFavoriteHeartButton(
                                key: const Key('desktop_bar_heart_button'),
                                isFavorited: isFav,
                                identityKey: currentTrack?.path,
                                tooltip: 'Toggle Favorite',
                                size: 30,
                                buttonSize: 34,
                                onPressed: currentTrack != null
                                    ? () => ref
                                          .read(libraryProvider.notifier)
                                          .toggleFavorite(currentTrack.path)
                                    : null,
                              ),
                            ),
                            _DesktopHoverScale(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                decoration: BoxDecoration(
                                  color: isSidePanelOpen &&
                                          activeSideTab == SidePanelTab.lyrics
                                      ? palette.surfaceSelected
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: IconButton(
                                  key: const Key('desktop_bar_lyrics_button'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                    maxWidth: 34,
                                    maxHeight: 34,
                                  ),
                                  style: IconButton.styleFrom(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    enabledMouseCursor:
                                        SystemMouseCursors.click,
                                  ),
                                  icon: Icon(
                                    Icons.lyrics_outlined,
                                    size: 20,
                                    color:
                                        isSidePanelOpen &&
                                            activeSideTab == SidePanelTab.lyrics
                                        ? palette.accent
                                        : palette.textSecondary,
                                  ),
                                  tooltip: 'Lyrics Panel',
                                  onPressed: () =>
                                      onToggleSideTab(SidePanelTab.lyrics),
                                ),
                              ),
                            ),
                            _DesktopHoverScale(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                decoration: BoxDecoration(
                                  color: isSidePanelOpen &&
                                          activeSideTab == SidePanelTab.queue
                                      ? palette.surfaceSelected
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: IconButton(
                                  key: const Key('desktop_bar_queue_button'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                    maxWidth: 34,
                                    maxHeight: 34,
                                  ),
                                  style: IconButton.styleFrom(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    enabledMouseCursor:
                                        SystemMouseCursors.click,
                                  ),
                                  icon: Icon(
                                    Icons.queue_music_rounded,
                                    size: 20,
                                    color:
                                        isSidePanelOpen &&
                                            activeSideTab == SidePanelTab.queue
                                        ? palette.accent
                                        : palette.textSecondary,
                                  ),
                                  tooltip: 'Queue Panel',
                                  onPressed: () =>
                                      onToggleSideTab(SidePanelTab.queue),
                                ),
                              ),
                            ),
                            _DesktopHoverScale(
                              child: Builder(
                                builder: (btnCtx) => IconButton(
                                  key: const Key(
                                    'desktop_bar_fullscreen_button',
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                    maxWidth: 34,
                                    maxHeight: 34,
                                  ),
                                  style: IconButton.styleFrom(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    enabledMouseCursor:
                                        SystemMouseCursors.click,
                                  ),
                                  icon: Icon(
                                    Icons.headphones_rounded,
                                    size: 20,
                                    color: palette.textSecondary,
                                  ),
                                  tooltip: 'Audio Output Device',
                                  onPressed: () => showAudioOutputDeviceMenu(
                                    btnCtx,
                                    palette,
                                    ref,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 34,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showVolumeSlider)
                              SizedBox(
                                width: 108,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 3,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 10,
                                    ),
                                  ),
                                  child: Slider(
                                    value: volume.clamp(0.0, 1.0),
                                    min: 0.0,
                                    max: 1.0,
                                    mouseCursor: SystemMouseCursors.click,
                                    onChanged: ctrl.setVolume,
                                  ),
                                ),
                              ),
                            _DesktopHoverScale(
                              child: AuraMuteLottieButton(
                                key: const Key('desktop_bar_mute_button'),
                                isMuted: isMuted || volume == 0.0,
                                color: palette.textPrimary,
                                size: 20,
                                buttonSize: 34,
                                onPressed: ctrl.toggleMute,
                              ),
                            ),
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
      },
    );
  }
}

