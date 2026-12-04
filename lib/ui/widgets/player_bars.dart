import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artwork_widget.dart';
import 'lottie_icon_button.dart';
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
    final isFav = currentTrack != null && favorites.contains(currentTrack.path);
    final ctrl = ref.read(playbackControllerProvider);

    final maxDuration = playback.durationSeconds > 0
        ? playback.durationSeconds
        : (currentTrack?.duration ?? 0.0);
    final currentPos = playback.positionSeconds.clamp(
      0.0,
      maxDuration > 0 ? maxDuration : 0.0,
    );
    final remaining = (maxDuration - currentPos).clamp(0.0, maxDuration);
    final remainingLabel = maxDuration > 0
        ? '-${formatTrackDuration(remaining)}'
        : '--:--';

    return LayoutBuilder(
      builder: (context, barConstraints) {
        final showVolumeSlider = barConstraints.maxWidth >= 820;
        return GestureDetector(
          key: const Key('desktop_bottom_bar_background'),
          behavior: HitTestBehavior.opaque,
          onTap: currentTrack != null
              ? () => openFullScreenPlayerModal(context)
              : null,
          child: Container(
            height: 94,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: palette.surface,
              border: Border(top: BorderSide(color: palette.border)),
            ),
            child: Row(
              children: [
                // Left: Rounded square album art + Track Title & Artist Name
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      ArtworkWidget(
                        track: currentTrack,
                        size: 60,
                        borderRadius: 8,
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
                            AuraLottieIconButton(
                              key: const Key('desktop_bar_shuffle_button'),
                              assetPath: 'assets/lottie/shuffle.json',
                              fallbackIcon: Icons.shuffle_rounded,
                              tooltip: 'Shuffle',
                              size: 18,
                              buttonSize: 36,
                              speed: 2.5,
                              startFraction: 1.0,
                              endFraction: 0.0,
                              isActive: playback.shuffle,
                              color: playback.shuffle
                                  ? palette.accent
                                  : palette.textSecondary,
                              onPressed: ctrl.toggleShuffle,
                            ),
                            IconButton(
                              key: const Key('desktop_bar_prev_button'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                                maxWidth: 36,
                                maxHeight: 36,
                              ),
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: Icon(
                                Icons.skip_previous_rounded,
                                size: 22,
                                color: palette.textPrimary,
                              ),
                              tooltip: 'Previous',
                              onPressed: ctrl.previousTrack,
                            ),
                            const SizedBox(width: 6),
                            Container(
                              key: const Key('desktop_bar_play_pause_circle'),
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: palette.accent,
                                shape: BoxShape.circle,
                              ),
                              child: AuraLottieIconButton(
                                key: const Key('desktop_bar_play_pause_button'),
                                assetPath: 'assets/lottie/play_pause.json',
                                fallbackIcon: playback.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                tooltip: playback.isPlaying ? 'Pause' : 'Play',
                                size: 30,
                                buttonSize: 32,
                                speed: 2.5,
                                isActive: playback.isPlaying,
                                color: Colors.white,
                                onPressed: ctrl.togglePlayPause,
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              key: const Key('desktop_bar_next_button'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                                maxWidth: 36,
                                maxHeight: 36,
                              ),
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: Icon(
                                Icons.skip_next_rounded,
                                size: 22,
                                color: palette.textPrimary,
                              ),
                              tooltip: 'Next',
                              onPressed: ctrl.nextTrack,
                            ),
                            AuraRepeatLottieButton(
                              key: const Key('desktop_bar_repeat_button'),
                              mode: playback.repeatMode,
                              activeColor: palette.accent,
                              inactiveColor: palette.textSecondary,
                              size: 19,
                              buttonSize: 36,
                              onPressed: ctrl.cycleRepeatMode,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 22,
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
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 5,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 11,
                                  ),
                                ),
                                child: Slider(
                                  value: currentPos,
                                  min: 0.0,
                                  max: maxDuration > 0 ? maxDuration : 1.0,
                                  onChanged: maxDuration > 0
                                      ? (val) => ctrl.seek(val)
                                      : null,
                                ),
                              ),
                            ),
                            Text(
                              remainingLabel,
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
                            AuraLottieIconButton(
                              key: const Key('desktop_bar_heart_button'),
                              assetPath: 'assets/lottie/heart.json',
                              fallbackIcon: isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              tooltip: 'Toggle Favorite',
                              size: 30,
                              buttonSize: 34,
                              speed: 1.5,
                              isActive: isFav,
                              color: isFav
                                  ? palette.danger
                                  : palette.textSecondary,
                              onPressed: currentTrack != null
                                  ? () => ref
                                        .read(libraryProvider.notifier)
                                        .toggleFavorite(currentTrack.path)
                                  : null,
                            ),
                            IconButton(
                              key: const Key('desktop_bar_lyrics_button'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                                maxWidth: 34,
                                maxHeight: 34,
                              ),
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                            IconButton(
                              key: const Key('desktop_bar_queue_button'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                                maxWidth: 34,
                                maxHeight: 34,
                              ),
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                            Builder(
                              builder: (btnCtx) => IconButton(
                                key: const Key('desktop_bar_fullscreen_button'),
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
                                ),
                                icon: Icon(
                                  Icons.headphones_rounded,
                                  size: 20,
                                  color: palette.textSecondary,
                                ),
                                tooltip: 'Audio Output Device',
                                onPressed: () =>
                                    _showOutputDeviceMenu(btnCtx, palette, ref),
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
                                    value: playback.volume.clamp(0.0, 1.0),
                                    min: 0.0,
                                    max: 1.0,
                                    onChanged: ctrl.setVolume,
                                  ),
                                ),
                              ),
                            AuraMuteLottieButton(
                              key: const Key('desktop_bar_mute_button'),
                              isMuted:
                                  playback.isMuted || playback.volume == 0.0,
                              color: palette.textPrimary,
                              size: 20,
                              buttonSize: 34,
                              onPressed: ctrl.toggleMute,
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

  Future<void> _showOutputDeviceMenu(
    BuildContext btnContext,
    AuraPalette palette,
    WidgetRef ref,
  ) async {
    final box = btnContext.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(btnContext).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;

    final ctrl = ref.read(playbackControllerProvider);
    final playback = ref.read(playbackStateProvider);
    final selected = playback.audioOutputDevice;
    final devices = playback.availableAudioDevices;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final chosen = await showMenu<String>(
      context: btnContext,
      color: palette.surface,
      position: RelativeRect.fromRect(
        topLeft & box.size,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem<String>(
          value: 'auto',
          child: Row(
            children: [
              Icon(
                selected == 'auto'
                    ? Icons.check_rounded
                    : Icons.speaker_group_outlined,
                size: 16,
                color: selected == 'auto'
                    ? palette.accent
                    : palette.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'System Default',
                style: TextStyle(color: palette.textPrimary, fontSize: 13),
              ),
            ],
          ),
        ),
        if (devices.isNotEmpty) const PopupMenuDivider(),
        for (final dev in devices)
          PopupMenuItem<String>(
            value: dev.name,
            child: Row(
              children: [
                Icon(
                  selected == dev.name
                      ? Icons.check_rounded
                      : Icons.headphones_rounded,
                  size: 16,
                  color: selected == dev.name
                      ? palette.accent
                      : palette.textSecondary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    dev.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textPrimary, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (chosen != null) {
      await ctrl.setAudioDevice(chosen);
    }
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
    final progress = dur > 0
        ? (playback.positionSeconds / dur).clamp(0.0, 1.0)
        : 0.0;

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
                  ArtworkWidget(track: currentTrack, size: 44, borderRadius: 8),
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
                    fallbackIcon: playback.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    tooltip: playback.isPlaying ? 'Pause' : 'Play',
                    size: 40,
                    buttonSize: 38,
                    speed: 2,
                    isActive: playback.isPlaying,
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
              child: ColoredBox(color: palette.bg.withValues(alpha: 0.72)),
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
                          AuraLottieIconButton(
                            assetPath: 'assets/lottie/heart.json',
                            fallbackIcon: isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            tooltip: 'Toggle Favorite',
                            size: 24,
                            speed: 1.5,
                            isActive: isFav,
                            color: isFav
                                ? palette.danger
                                : palette.textSecondary,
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
                            AuraLottieIconButton(
                              assetPath: 'assets/lottie/shuffle.json',
                              fallbackIcon: Icons.shuffle_rounded,
                              tooltip: 'Shuffle',
                              size: 22,
                              speed: 2.5,
                              startFraction: 1.0,
                              endFraction: 0.0,
                              isActive: playback.shuffle,
                              color: playback.shuffle
                                  ? palette.accent
                                  : palette.textSecondary,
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
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: palette.accent,
                                shape: BoxShape.circle,
                              ),
                              child: AuraLottieIconButton(
                                assetPath: 'assets/lottie/play_pause.json',
                                fallbackIcon: playback.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                tooltip: playback.isPlaying ? 'Pause' : 'Play',
                                size: 40,
                                buttonSize: 60,
                                speed: 2.5,
                                isActive: playback.isPlaying,
                                color: Colors.white,
                                onPressed: ctrl.togglePlayPause,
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
                            AuraRepeatLottieButton(
                              mode: playback.repeatMode,
                              activeColor: palette.accent,
                              inactiveColor: palette.textSecondary,
                              size: 22,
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
