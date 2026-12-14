part of '../player_bars.dart';

class FullScreenPlayerSheet extends ConsumerStatefulWidget {
  final SidePanelTab? initialPanel;
  final VoidCallback? onDismiss;
  final bool hideBackground;
  final bool hideCoverArtwork;

  const FullScreenPlayerSheet({
    super.key,
    this.initialPanel,
    this.onDismiss,
    this.hideBackground = false,
    this.hideCoverArtwork = false,
  });

  @override
  ConsumerState<FullScreenPlayerSheet> createState() =>
      _FullScreenPlayerSheetState();
}

class _FullScreenPlayerSheetState extends ConsumerState<FullScreenPlayerSheet> {
  late SidePanelTab? _activePanel = widget.initialPanel;
  late SidePanelTab _lastPanel = widget.initialPanel ?? SidePanelTab.lyrics;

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

  void _dismissPlayer() {
    if (widget.onDismiss != null) {
      widget.onDismiss!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _navigateToAlbumFromPlayer(Track track) {
    ref.read(detailNavigationProvider.notifier).openAlbum(
          track.albumKey,
          enableHeroTransition: false,
          skipEntranceAnimation: true,
        );
    _dismissPlayer();
  }

  void _navigateToArtistFromPlayer(String artistName) {
    ref.read(detailNavigationProvider.notifier).openArtist(
          artistName,
          enableHeroTransition: false,
          skipEntranceAnimation: true,
        );
    _dismissPlayer();
  }

  Widget _buildTitleAndArtist(
    AuraPalette palette,
    Track? track, {
    required bool isDesktop,
  }) {
    final artistStyle = TextStyle(
      color: palette.textSecondary,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: track != null ? () => _navigateToAlbumFromPlayer(track) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: HoverableLinkText(
              key: const Key('fs_track_title_link'),
              text: track?.title ?? 'No track playing',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
              onTap: track != null
                  ? () => _navigateToAlbumFromPlayer(track)
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (track == null)
          const SizedBox.shrink()
        else if (isDesktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: ArtistLinksText(
              key: const Key('fs_artist_name_link'),
              artists: track.artists,
              userEdited: track.isMetadataUserEdited,
              textAlign: TextAlign.center,
              onArtistTap: _navigateToArtistFromPlayer,
              style: artistStyle,
            ),
          )
        else
          GestureDetector(
            key: const Key('fs_artist_name_link'),
            behavior: HitTestBehavior.opaque,
            onTap: track.artistsDisplay.isNotEmpty
                ? () => handleMobileGoToArtist(
                      context: context,
                      ref: ref,
                      track: track,
                      beforeNavigate: _dismissPlayer,
                      skipEntranceAnimation: true,
                    )
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                track.artistsDisplay,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: artistStyle,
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
      child: AuraFavoriteHeartButton(
        key: const Key('fs_heart_button'),
        isFavorited: isFav,
        identityKey: track?.path,
        tooltip: 'Toggle Favorite',
        size: 30,
        buttonSize: 36,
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

    final moreBtn = _DesktopHoverScale(
      child: Builder(
        builder: (btnCtx) => IconButton(
          key: const Key('fs_more_button'),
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
            Icons.more_horiz_rounded,
            size: 21,
            color: track == null
                ? palette.textSecondary.withValues(alpha: 0.35)
                : palette.textSecondary,
          ),
          tooltip: 'More',
          onPressed: track == null
              ? null
              : () {
                  void dismissPlayer() => _dismissPlayer();

                  if (!isDesktop) {
                    showMobileTrackActionSheet(
                      context: context,
                      ref: ref,
                      track: track,
                      showGoToAlbum: true,
                      showEditLyrics: true,
                      beforeNavigate: dismissPlayer,
                      skipEntranceAnimation: true,
                    );
                    return;
                  }

                  final box = btnCtx.findRenderObject() as RenderBox?;
                  final pos = box != null
                      ? box.localToGlobal(const Offset(0, -8))
                      : Offset.zero;
                  showDesktopTrackContextMenu(
                    context: context,
                    ref: ref,
                    track: track,
                    globalPosition: pos,
                    onPlay: () => ctrl.playQueueIndex(
                      ref.read(playbackStateProvider).queueIndex,
                    ),
                    showGoToAlbum: false,
                    showGoToArtist: false,
                    showGoToGenre: true,
                    showEditLyrics: true,
                    beforeNavigate: dismissPlayer,
                    skipEntranceAnimation: true,
                  );
                },
        ),
      ),
    );

    if (!isDesktop) {
      return Row(
        key: const Key('fs_mobile_action_row'),
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [heartBtn, lyricsBtn, queueBtn, deviceBtn, moreBtn],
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
        const SizedBox(width: 6),
        moreBtn,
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor:
            widget.hideBackground ? Colors.transparent : palette.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Dynamic blurred album-art backdrop with content-hash cross-fade
            // and rapid-skip debounce, isolated in a single RepaintBoundary.
            if (!widget.hideBackground)
              _BlurredCoverBackdrop(
                artworkPath: track?.artworkPath,
                bgColor: palette.bg,
              ),

            // Foreground player layout inside SafeArea so header sits below
            // Status Bar and bottom controls sit above system Navigation Bar.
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
                            onPressed: _dismissPlayer,
                          ),
                        ),
                        const Spacer(),
                        IgnorePointer(
                          ignoring: _activePanel != SidePanelTab.lyrics ||
                              track == null,
                          child: AnimatedOpacity(
                            opacity: (_activePanel == SidePanelTab.lyrics &&
                                    track != null)
                                ? 1.0
                                : 0.0,
                            duration: const Duration(milliseconds: 200),
                            child: _DesktopHoverScale(
                              child: IconButton(
                                key: const Key('fs_edit_lyrics_button'),
                                style: IconButton.styleFrom(
                                  enabledMouseCursor: SystemMouseCursors.click,
                                ),
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 21,
                                  color: palette.textPrimary
                                      .withValues(alpha: 0.85),
                                ),
                                tooltip: 'Edit lyrics',
                                onPressed: track == null
                                    ? null
                                    : () => showLyricsEditorModal(
                                          context,
                                          track: track,
                                        ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isDesktop = constraints.maxWidth >= 700.0;

                        final titleAndArtist = _buildTitleAndArtist(
                          palette,
                          track,
                          isDesktop: isDesktop,
                        );
                        final seekBar = _FullScreenSeekBar(track: track);
                        final transportRow = _buildTransportRow(
                          palette,
                          isPlaying,
                          shuffle,
                          repeatMode,
                          ctrl,
                        );
                        final utilityActionRow = _buildUtilityActionRow(
                          context: context,
                          palette: palette,
                          volume: volume,
                          isMuted: isMuted,
                          ctrl: ctrl,
                          track: track,
                          isFav: isFav,
                          isDesktop: isDesktop,
                        );

                        if (isDesktop) {
                          return _DesktopFullPlayerLayout(
                            constraints: constraints,
                            activePanel: _activePanel,
                            lastPanel: _lastPanel,
                            track: track,
                            titleAndArtist: titleAndArtist,
                            seekBar: seekBar,
                            transportRow: transportRow,
                            utilityActionRow: utilityActionRow,
                            onNavigateToAlbum: _navigateToAlbumFromPlayer,
                            onNavigateToArtist: _navigateToArtistFromPlayer,
                            hideCoverArtwork: widget.hideCoverArtwork,
                          );
                        }

                        return _MobileFullPlayerLayout(
                          activePanel: _activePanel,
                          track: track,
                          titleAndArtist: titleAndArtist,
                          seekBar: seekBar,
                          transportRow: transportRow,
                          utilityActionRow: utilityActionRow,
                          onNavigateToAlbum: _navigateToAlbumFromPlayer,
                          onNavigateToArtist: _navigateToArtistFromPlayer,
                          hideCoverArtwork: widget.hideCoverArtwork,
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

