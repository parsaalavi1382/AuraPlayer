part of '../player_bars.dart';

/// Desktop (`>= 700px`) layout for [FullScreenPlayerSheet]: centered player
/// column by default, sliding smoothly left when Lyrics or Queue opens on the
/// right half.
class _DesktopFullPlayerLayout extends StatelessWidget {
  final BoxConstraints constraints;
  final SidePanelTab? activePanel;
  final SidePanelTab lastPanel;
  final Track? track;
  final Widget titleAndArtist;
  final Widget seekBar;
  final Widget transportRow;
  final Widget utilityActionRow;
  final ValueChanged<Track> onNavigateToAlbum;
  final ValueChanged<String> onNavigateToArtist;
  final bool hideCoverArtwork;

  const _DesktopFullPlayerLayout({
    required this.constraints,
    required this.activePanel,
    required this.lastPanel,
    required this.track,
    required this.titleAndArtist,
    required this.seekBar,
    required this.transportRow,
    required this.utilityActionRow,
    required this.onNavigateToAlbum,
    required this.onNavigateToArtist,
    this.hideCoverArtwork = false,
  });

  @override
  Widget build(BuildContext context) {
    final isPanelOpen = activePanel != null;
    final maxContentWidth = math.min(
      constraints.maxWidth - 48.0,
      1120.0,
    );
    final gap = (maxContentWidth * 0.045).clamp(24.0, 56.0);
    final playerColWidth = ((maxContentWidth - gap) * 0.44).clamp(280.0, 380.0);
    final rightPanelWidth =
        (maxContentWidth - gap - playerColWidth).clamp(280.0, 560.0);
    final artDim = math
        .min(playerColWidth, constraints.maxHeight - 270.0)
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
                  key: const Key('fs_desktop_panel_opacity'),
                  opacity: isPanelOpen ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOut,
                  child: AnimatedSlide(
                    offset: isPanelOpen ? Offset.zero : const Offset(0.06, 0),
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: QueueAndLyricsPanel(
                        key: ValueKey('fs_desktop_panel_${lastPanel.name}'),
                        initialTab: lastPanel,
                        transparentBackground: true,
                        showHeader: false,
                        isVisible: activePanel == SidePanelTab.queue,
                        onNavigateToAlbum: onNavigateToAlbum,
                        onNavigateToArtist: onNavigateToArtist,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Core Player Column: slides smoothly between centered and left half.
            AnimatedAlign(
              key: const Key('fs_desktop_player_align'),
              alignment: isPanelOpen ? Alignment.centerLeft : Alignment.center,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: SizedBox(
                  width: artDim,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Visibility(
                          visible: !hideCoverArtwork,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: _AnimatedCoverCarousel(
                            artworkKey: const Key('fs_desktop_artwork'),
                            track: track,
                            size: artDim,
                            borderRadius: 16,
                          ),
                        ),
                        const SizedBox(height: 18),
                        titleAndArtist,
                        const SizedBox(height: 12),
                        seekBar,
                        const SizedBox(height: 10),
                        transportRow,
                        const SizedBox(height: 12),
                        utilityActionRow,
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
}
