import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/playback_controller.dart';
import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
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
                              child: AuraLottieIconButton(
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
                            ),
                            _DesktopHoverScale(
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
                                  enabledMouseCursor: SystemMouseCursors.click,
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
                            _DesktopHoverScale(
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
                                  enabledMouseCursor: SystemMouseCursors.click,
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

/// Shared audio output device popup menu used by DesktopBottomTransportBar
/// and FullScreenPlayerSheet (both Desktop and Mobile).
Future<void> showAudioOutputDeviceMenu(
  BuildContext btnContext,
  AuraPalette palette,
  WidgetRef ref,
) async {
  final ctrl = ref.read(playbackControllerProvider);
  if (Platform.isAndroid || Platform.isIOS) {
    await ctrl.openAndroidOutputSwitcher();
    return;
  }

  final box = btnContext.findRenderObject() as RenderBox?;
  final overlay =
      Overlay.of(btnContext).context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return;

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

class _DesktopBottomSeekBar extends ConsumerWidget {
  final Track? currentTrack;

  const _DesktopBottomSeekBar({required this.currentTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final (posSecs, durSecs) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.positionSeconds, s.durationSeconds),
      ),
    );
    final ctrl = ref.read(playbackControllerProvider);
    final maxDuration = durSecs > 0
        ? durSecs
        : (currentTrack?.duration ?? 0.0);
    final currentPos = posSecs.clamp(0.0, maxDuration > 0 ? maxDuration : 0.0);
    final remaining = (maxDuration - currentPos).clamp(0.0, maxDuration);
    final remainingLabel = maxDuration > 0
        ? '-${formatTrackDuration(remaining)}'
        : '--:--';

    return SizedBox(
      height: 22,
      child: Row(
        children: [
          Text(
            formatTrackDuration(currentPos),
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              ),
              child: Slider(
                value: currentPos,
                min: 0.0,
                max: maxDuration > 0 ? maxDuration : 1.0,
                mouseCursor: maxDuration > 0
                    ? SystemMouseCursors.click
                    : MouseCursor.defer,
                onChanged: maxDuration > 0 ? ctrl.seek : null,
              ),
            ),
          ),
          Text(
            remainingLabel,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileMiniProgressBar extends ConsumerWidget {
  final Track currentTrack;

  const _MobileMiniProgressBar({required this.currentTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final (posSecs, durSecs) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.positionSeconds, s.durationSeconds),
      ),
    );
    final dur = durSecs > 0 ? durSecs : currentTrack.duration;
    final progress = dur > 0 ? (posSecs / dur).clamp(0.0, 1.0) : 0.0;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 2.5,
        backgroundColor: Colors.transparent,
        valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
      ),
    );
  }
}

/// Opens the full-screen AuraPlayer overlay (with blurred album-art
/// backdrop, large cover art, transport controls, synced lyrics, and queue).
void openFullScreenPlayerModal(BuildContext context) {
  final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;
  if (isDesktop) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, animation, secondaryAnimation) {
          return const SizedBox.expand(child: FullScreenPlayerSheet());
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final slide = Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          );
          return SlideTransition(position: slide, child: child);
        },
      ),
    );
    return;
  }

  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (context, animation, secondaryAnimation) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 350) {
              Navigator.of(context).pop();
            }
          },
          child: const SafeArea(child: FullScreenPlayerSheet()),
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final slide = Tween<Offset>(
          begin: const Offset(0.0, 1.0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuart,
            reverseCurve: Curves.easeInCubic,
          ),
        );
        return SlideTransition(position: slide, child: child);
      },
    ),
  );
}

class _DesktopHoverScale extends StatefulWidget {
  final Widget child;

  const _DesktopHoverScale({required this.child});

  @override
  State<_DesktopHoverScale> createState() => _DesktopHoverScaleState();
}

class _DesktopHoverScaleState extends State<_DesktopHoverScale> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      opaque: false,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.12 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Smooth blurred album-art backdrop for [FullScreenPlayerSheet].
///
/// Keyed strictly by cover-art content fingerprint (FNV-1a hash + length of
/// actual image bytes, or `'no_artwork'` when absent — never by album name).
/// Debounces rapid Next/Previous skipping (~130ms) and supersedes in-flight
/// async reads so intermediate skipped tracks never flash or stack blur passes.
class _BlurredCoverBackdrop extends StatefulWidget {
  final String? artworkPath;
  final Color bgColor;

  const _BlurredCoverBackdrop({
    required this.artworkPath,
    required this.bgColor,
  });

  @override
  State<_BlurredCoverBackdrop> createState() => _BlurredCoverBackdropState();
}

class _BlurredCoverBackdropState extends State<_BlurredCoverBackdrop> {
  static final Map<String, String> _pathSignatureCache = {};

  String _activeKey = 'no_artwork';
  String? _activePath;
  int _bgRequestId = 0;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _scheduleResolve(widget.artworkPath, immediate: true);
  }

  @override
  void didUpdateWidget(covariant _BlurredCoverBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkPath != widget.artworkPath) {
      _scheduleResolve(widget.artworkPath, immediate: false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _scheduleResolve(String? path, {required bool immediate}) {
    _debounceTimer?.cancel();
    final reqId = ++_bgRequestId;
    if (immediate) {
      unawaited(_resolveArtworkSignature(path, reqId));
    } else {
      _debounceTimer = Timer(
        const Duration(milliseconds: 130),
        () => unawaited(_resolveArtworkSignature(path, reqId)),
      );
    }
  }

  static String _fnv1aSignature(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < bytes.length; i++) {
      hash ^= bytes[i];
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'art_${bytes.length}_${hash.toRadixString(16)}';
  }

  Future<void> _resolveArtworkSignature(String? rawPath, int reqId) async {
    final path = (rawPath != null && rawPath.isNotEmpty) ? rawPath : null;
    String nextKey = 'no_artwork';
    String? validPath;

    if (path != null) {
      final cached = _pathSignatureCache[path];
      if (cached != null) {
        nextKey = cached;
        validPath = cached == 'no_artwork' ? null : path;
      } else {
        try {
          final file = File(path);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) {
              nextKey = _fnv1aSignature(bytes);
              validPath = path;
            }
          }
        } catch (_) {}
        _pathSignatureCache[path] = nextKey;
      }
    }

    if (!mounted || reqId != _bgRequestId) return;
    if (nextKey == _activeKey) return;

    setState(() {
      _activeKey = nextKey;
      _activePath = validPath;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.bgColor;
    final Widget artChild = (_activeKey == 'no_artwork' || _activePath == null)
        ? ColoredBox(key: const ValueKey('no_artwork'), color: bg)
        : Image.file(
            File(_activePath!),
            key: ValueKey(_activeKey),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => ColoredBox(color: bg),
          );

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 45, sigmaY: 45),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              child: artChild,
            ),
          ),
          ColoredBox(color: bg.withValues(alpha: 0.72)),
        ],
      ),
    );
  }
}

class _FullScreenSeekBar extends ConsumerWidget {
  final Track? track;

  const _FullScreenSeekBar({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    final (posSecs, durSecs) = ref.watch(
      playbackStateProvider.select(
        (s) => (s.positionSeconds, s.durationSeconds),
      ),
    );
    final ctrl = ref.read(playbackControllerProvider);

    final maxDuration = durSecs > 0 ? durSecs : (track?.duration ?? 0.0);
    final pos = posSecs.clamp(0.0, maxDuration > 0 ? maxDuration : 0.0);
    final remaining = (maxDuration - pos).clamp(0.0, maxDuration);
    final remainingLabel = maxDuration > 0
        ? '-${formatTrackDuration(remaining)}'
        : '--:--';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            key: const Key('fs_seek_slider'),
            value: pos,
            min: 0.0,
            max: maxDuration > 0 ? maxDuration : 1.0,
            mouseCursor: maxDuration > 0
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            onChanged: maxDuration > 0 ? ctrl.seek : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatTrackDuration(pos),
                key: const Key('fs_elapsed_time'),
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                remainingLabel,
                key: const Key('fs_remaining_time'),
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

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
                                              ArtworkWidget(
                                                key: const Key(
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
                                            horizontal: 24,
                                            vertical: 12,
                                          ),
                                          child: LayoutBuilder(
                                            builder: (context, artBox) {
                                              final artDim = artBox
                                                  .biggest
                                                  .shortestSide
                                                  .clamp(160.0, 320.0);
                                              return ArtworkWidget(
                                                track: track,
                                                size: artDim,
                                                borderRadius: 16,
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
