part of '../player_bars.dart';

class FullScreenPlayerSheet extends ConsumerStatefulWidget {
  const FullScreenPlayerSheet({super.key});

  @override
  ConsumerState<FullScreenPlayerSheet> createState() =>
      _FullScreenPlayerSheetState();
}

class _FullScreenPlayerSheetState extends ConsumerState<FullScreenPlayerSheet> {
  SidePanelTab? _activePanel;
  SidePanelTab _lastPanel = SidePanelTab.lyrics;

  void _togglePanel(SidePanelTab tab) {
    setState(() {
      if (_activePanel == tab) {
        _activePanel = null;
      } else {
        _activePanel = tab;
        _lastPanel = tab;
      }
    });
  }

  Widget _buildTitleAndArtist(AuraPalette palette, Track? track) {
    return Column(
      mainAxisSize: MainAxisSize.min,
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
        InkWell(
          borderRadius: BorderRadius.circular(6),
          mouseCursor: SystemMouseCursors.click,
          onTap: track != null && track.artistsDisplay.isNotEmpty
              ? () => Navigator.of(context).pop()
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              track?.artistsDisplay ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTransportRow(
    AuraPalette palette,
    bool isPlaying,
    bool shuffle,
    AuraRepeatMode repeatMode,
    PlaybackController ctrl,
  ) {
    return Row(
      key: const Key('fs_transport_row'),
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _DesktopHoverScale(
          child: AuraLottieIconButton(
            key: const Key('fs_shuffle_button'),
            assetPath: 'assets/lottie/shuffle.json',
            fallbackIcon: Icons.shuffle_rounded,
            tooltip: 'Shuffle',
            size: 22,
            buttonSize: 42,
            speed: 2.5,
            startFraction: 1.0,
            endFraction: 0.0,
            isActive: shuffle,
            color: shuffle ? palette.accent : palette.textSecondary,
            onPressed: ctrl.toggleShuffle,
          ),
        ),
        _DesktopHoverScale(
          child: IconButton(
            key: const Key('fs_previous_button'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: 42,
              minHeight: 42,
              maxWidth: 42,
              maxHeight: 42,
            ),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              enabledMouseCursor: SystemMouseCursors.click,
            ),
            iconSize: 30,
            icon: Icon(Icons.skip_previous_rounded, color: palette.textPrimary),
            tooltip: 'Previous',
            onPressed: ctrl.previousTrack,
          ),
        ),
        _DesktopHoverScale(
          child: Container(
            key: const Key('fs_play_pause_circle'),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: palette.accent,
              shape: BoxShape.circle,
            ),
            child: AuraLottieIconButton(
              assetPath: 'assets/lottie/play_pause.json',
              fallbackIcon: isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              tooltip: isPlaying ? 'Pause' : 'Play',
              size: 40,
              buttonSize: 52,
              speed: 2.5,
              isActive: isPlaying,
              color: Colors.white,
              onPressed: ctrl.togglePlayPause,
            ),
          ),
        ),
        _DesktopHoverScale(
          child: IconButton(
            key: const Key('fs_next_button'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: 42,
              minHeight: 42,
              maxWidth: 42,
              maxHeight: 42,
            ),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              enabledMouseCursor: SystemMouseCursors.click,
            ),
            iconSize: 30,
            icon: Icon(Icons.skip_next_rounded, color: palette.textPrimary),
            tooltip: 'Next',
            onPressed: ctrl.nextTrack,
          ),
        ),
        _DesktopHoverScale(
          child: AuraRepeatLottieButton(
            key: const Key('fs_repeat_button'),
            mode: repeatMode,
            activeColor: palette.accent,
            inactiveColor: palette.textSecondary,
            size: 22,
            buttonSize: 42,
            onPressed: ctrl.cycleRepeatMode,
          ),
        ),
      ],
    );
  }

  Widget _buildUtilityActionRow({
    required BuildContext context,
    required AuraPalette palette,
    required double volume,
    required bool isMuted,
    required PlaybackController ctrl,
    required Track? track,
    required bool isFav,
    required bool isDesktop,
  }) {
    final isLyricsActive = _activePanel == SidePanelTab.lyrics;
    final isQueueActive = _activePanel == SidePanelTab.queue;

    final heartBtn = _DesktopHoverScale(
      child: AuraLottieIconButton(
        key: const Key('fs_heart_button'),
        assetPath: 'assets/lottie/heart.json',
        fallbackIcon: isFav
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        tooltip: 'Toggle Favorite',
        size: 30,
        buttonSize: 36,
        speed: 1.5,
        isActive: isFav,
        color: isFav ? palette.danger : palette.textSecondary,
        onPressed: track != null
            ? () => ref.read(libraryProvider.notifier).toggleFavorite(track.path)
            : () {},
      ),
    );

    final lyricsBtn = _DesktopHoverScale(
      child: IconButton(
        key: const Key('fs_lyrics_button'),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
          maxWidth: 36,
          maxHeight: 36,
        ),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
        ),
        icon: Icon(
          Icons.lyrics_outlined,
          size: 21,
          color: isLyricsActive ? palette.accent : palette.textSecondary,
        ),
        tooltip: 'Lyrics',
        onPressed: () => _togglePanel(SidePanelTab.lyrics),
      ),
    );

    final queueBtn = _DesktopHoverScale(
      child: IconButton(
        key: const Key('fs_queue_button'),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
          maxWidth: 36,
          maxHeight: 36,
        ),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
        ),
        icon: Icon(
          Icons.queue_music_rounded,
          size: 22,
          color: isQueueActive ? palette.accent : palette.textSecondary,
        ),
        tooltip: 'Queue',
        onPressed: () => _togglePanel(SidePanelTab.queue),
      ),
    );

    final deviceBtn = _DesktopHoverScale(
      child: Builder(
        builder: (btnCtx) => IconButton(
          key: const Key('fs_device_button'),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 36,
            maxWidth: 36,
            maxHeight: 36,
          ),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  enabledMouseCursor: SystemMouseCursors.click,
          ),
          icon: Icon(
            Icons.headphones_rounded,
            size: 21,
            color: palette.textSecondary,
          ),
          tooltip: 'Audio Output Device',
          onPressed: () => showAudioOutputDeviceMenu(btnCtx, palette, ref),
        ),
      ),
    );

    if (!isDesktop) {
      return Row(
        key: const Key('fs_mobile_action_row'),
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [heartBtn, lyricsBtn, queueBtn, deviceBtn],
      );
    }

    return Row(
      key: const Key('fs_desktop_action_row'),
      children: [
        heartBtn,
        const SizedBox(width: 6),
        lyricsBtn,
        const SizedBox(width: 6),
        queueBtn,
        const SizedBox(width: 6),
        deviceBtn,
        const SizedBox(width: 8),
        _DesktopHoverScale(
          child: AuraMuteLottieButton(
            key: const Key('fs_mute_button'),
            isMuted: isMuted || volume == 0.0,
            color: palette.textSecondary,
            size: 20,
            buttonSize: 36,
            onPressed: ctrl.toggleMute,
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              key: const Key('fs_volume_slider'),
              value: volume.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              mouseCursor: SystemMouseCursors.click,
              onChanged: ctrl.setVolume,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final (isPlaying, shuffle, repeatMode, volume, isMuted) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.isPlaying, s.shuffle, s.repeatMode, s.volume, s.isMuted),
      ),
    );
    final track = ref.watch(currentTrackProvider);
    final favorites = ref.watch(libraryProvider.select((s) => s.favoritePaths));
    final isFav = track != null && favorites.contains(track.path);
    final ctrl = ref.read(playbackControllerProvider);

    final isDesktopWindow = MediaQuery.sizeOf(context).width >= 700.0;

    return ClipRRect(
      borderRadius: isDesktopWindow
          ? BorderRadius.zero
          : const BorderRadius.vertical(top: Radius.circular(20)),
      child: Scaffold(
        backgroundColor: palette.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Dynamic blurred album-art backdrop with content-hash cross-fade
            // and rapid-skip debounce, isolated in a single RepaintBoundary.
            _BlurredCoverBackdrop(
              artworkPath: track?.artworkPath,
              bgColor: palette.bg,
            ),

            // Foreground player layout
            SafeArea(
              child: Column(
                children: [
                  // Top-left collapse button only (no top switcher tabs).
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        _DesktopHoverScale(
                          child: IconButton(
                            key: const Key('fs_collapse_button'),
                            style: IconButton.styleFrom(
                              enabledMouseCursor: SystemMouseCursors.click,
                            ),
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 28,
                              color: palette.textPrimary,
                            ),
                            tooltip: 'Collapse',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isDesktop = constraints.maxWidth >= 700.0;

                        if (isDesktop) {
                          final isPanelOpen = _activePanel != null;
                          final maxContentWidth = math.min(
                            constraints.maxWidth - 48.0,
                            1120.0,
                          );
                          final gap = (maxContentWidth * 0.045).clamp(
                            24.0,
                            56.0,
                          );
                          final playerColWidth =
                              ((maxContentWidth - gap) * 0.44).clamp(
                                280.0,
                                380.0,
                              );
                          final rightPanelWidth =
                              (maxContentWidth - gap - playerColWidth).clamp(
                                280.0,
                                560.0,
                              );
                          final artDim = math
                              .min(
                                playerColWidth,
                                constraints.maxHeight - 270.0,
                              )
                              .clamp(150.0, 340.0);

                          return Center(
                            child: SizedBox(
                              width: maxContentWidth,
                              height: constraints.maxHeight,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // Right-side Lyrics / Queue panel (fades & slides in/out).
                                  Positioned(
                                    right: 0,
                                    top: 0,
                                    bottom: 16,
                                    width: rightPanelWidth,
                                    child: IgnorePointer(
                                      ignoring: !isPanelOpen,
                                      child: AnimatedOpacity(
                                        key: const Key(
                                          'fs_desktop_panel_opacity',
                                        ),
                                        opacity: isPanelOpen ? 1.0 : 0.0,
                                        duration: const Duration(
                                          milliseconds: 260,
                                        ),
                                        curve: Curves.easeOut,
                                        child: AnimatedSlide(
                                          offset: isPanelOpen
                                              ? Offset.zero
                                              : const Offset(0.06, 0),
                                          duration: const Duration(
                                            milliseconds: 320,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          child: AnimatedSwitcher(
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            child: QueueAndLyricsPanel(
                                              key: ValueKey(
                                                'fs_desktop_panel_${_lastPanel.name}',
                                              ),
                                              initialTab: _lastPanel,
                                              transparentBackground: true,
                                              showHeader: false,
                                              isVisible:
                                                  _activePanel ==
                                                  SidePanelTab.queue,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Core Player Column: slides smoothly between centered and left half.
                                  AnimatedAlign(
                                    key: const Key('fs_desktop_player_align'),
                                    alignment: isPanelOpen
                                        ? Alignment.centerLeft
                                        : Alignment.center,
                                    duration: const Duration(milliseconds: 360),
                                    curve: Curves.easeOutCubic,
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 16,
                                      ),
                                      child: SizedBox(
                                        width: artDim,
                                        child: SingleChildScrollView(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _AnimatedCoverCarousel(
                                                artworkKey: const Key(
                                                  'fs_desktop_artwork',
                                                ),
                                                track: track,
                                                size: artDim,
                                                borderRadius: 16,
                                              ),
                                              const SizedBox(height: 18),
                                              _buildTitleAndArtist(
                                                palette,
                                                track,
                                              ),
                                              const SizedBox(height: 12),
                                              _FullScreenSeekBar(track: track),
                                              const SizedBox(height: 10),
                                              _buildTransportRow(
                                                palette,
                                                isPlaying,
                                                shuffle,
                                                repeatMode,
                                                ctrl,
                                              ),
                                              const SizedBox(height: 12),
                                              _buildUtilityActionRow(
                                                context: context,
                                                palette: palette,
                                                volume: volume,
                                                isMuted: isMuted,
                                                ctrl: ctrl,
                                                track: track,
                                                isFav: isFav,
                                                isDesktop: true,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        // Mobile (< 700px): ONLY album artwork fades out to show Lyrics / Queue
                        // using a fixed Stack + AnimatedOpacity so fades always animate smoothly.
                        return Column(
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  IgnorePointer(
                                    ignoring: _activePanel != null,
                                    child: AnimatedOpacity(
                                      key: const Key(
                                        'fs_mobile_artwork_opacity',
                                      ),
                                      opacity: _activePanel == null ? 1.0 : 0.0,
                                      duration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      curve: Curves.easeInOut,
                                      child: Center(
                                        key: const Key('fs_mobile_artwork'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          child: LayoutBuilder(
                                            builder: (context, artBox) {
                                              final artDim = math
                                                  .min(
                                                    math.max(
                                                      0.0,
                                                      artBox.maxWidth - 48.0,
                                                    ),
                                                    artBox.maxHeight,
                                                  )
                                                  .clamp(160.0, 320.0);
                                              return _AnimatedCoverCarousel(
                                                track: track,
                                                size: artDim,
                                                borderRadius: 16,
                                                fullWidthMobile: true,
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  IgnorePointer(
                                    ignoring:
                                        _activePanel != SidePanelTab.lyrics,
                                    child: AnimatedOpacity(
                                      key: const Key(
                                        'fs_mobile_lyrics_opacity',
                                      ),
                                      opacity:
                                          _activePanel == SidePanelTab.lyrics
                                          ? 1.0
                                          : 0.0,
                                      duration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      curve: Curves.easeInOut,
                                      child: const QueueAndLyricsPanel(
                                        key: ValueKey('fs_mobile_panel_lyrics'),
                                        initialTab: SidePanelTab.lyrics,
                                        transparentBackground: true,
                                        showHeader: false,
                                      ),
                                    ),
                                  ),
                                  IgnorePointer(
                                    ignoring:
                                        _activePanel != SidePanelTab.queue,
                                    child: AnimatedOpacity(
                                      key: const Key(
                                        'fs_mobile_queue_opacity',
                                      ),
                                      opacity:
                                          _activePanel == SidePanelTab.queue
                                          ? 1.0
                                          : 0.0,
                                      duration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      curve: Curves.easeInOut,
                                      child: QueueAndLyricsPanel(
                                        key: const ValueKey(
                                          'fs_mobile_panel_queue',
                                        ),
                                        initialTab: SidePanelTab.queue,
                                        transparentBackground: true,
                                        showHeader: false,
                                        isVisible:
                                            _activePanel == SidePanelTab.queue,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildTitleAndArtist(palette, track),
                                  const SizedBox(height: 12),
                                  _FullScreenSeekBar(track: track),
                                  const SizedBox(height: 10),
                                  _buildTransportRow(
                                    palette,
                                    isPlaying,
                                    shuffle,
                                    repeatMode,
                                    ctrl,
                                  ),
                                  const SizedBox(height: 14),
                                  _buildUtilityActionRow(
                                    context: context,
                                    palette: palette,
                                    volume: volume,
                                    isMuted: isMuted,
                                    ctrl: ctrl,
                                    track: track,
                                    isFav: isFav,
                                    isDesktop: false,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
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

