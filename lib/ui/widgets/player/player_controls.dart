part of '../player_bars.dart';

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
void openFullScreenPlayerModal(
  BuildContext context, {
  SidePanelTab? initialPanel,
}) {
  final isDesktop = MediaQuery.sizeOf(context).width >= 700.0;
  final rootNav = Navigator.of(context, rootNavigator: true);
  if (isDesktop) {
    rootNav.push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, secondaryAnimation) {
          return SizedBox.expand(
            child: FullScreenPlayerSheet(initialPanel: initialPanel),
          );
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

  rootNav.push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 350) {
              Navigator.of(context).pop();
            }
          },
          child: SizedBox.expand(
            child: FullScreenPlayerSheet(initialPanel: initialPanel),
          ),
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


