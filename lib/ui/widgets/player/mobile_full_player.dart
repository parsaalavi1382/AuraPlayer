part of '../player_bars.dart';

/// Mobile (`< 700px`) layout for [FullScreenPlayerSheet]: ONLY album artwork
/// fades out to reveal Lyrics / Queue inside a fixed `Stack + AnimatedOpacity`,
/// keeping bottom title, seek bar, transport controls, and utility row anchored.
class _MobileFullPlayerLayout extends StatelessWidget {
  final SidePanelTab? activePanel;
  final Track? track;
  final Widget titleAndArtist;
  final Widget seekBar;
  final Widget transportRow;
  final Widget utilityActionRow;
  final ValueChanged<Track> onNavigateToAlbum;
  final ValueChanged<String> onNavigateToArtist;
  final bool hideCoverArtwork;

  const _MobileFullPlayerLayout({
    required this.activePanel,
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
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                ignoring: activePanel != null,
                child: AnimatedOpacity(
                  key: const Key('fs_mobile_artwork_opacity'),
                  opacity: activePanel == null ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  child: Center(
                    key: const Key('fs_mobile_artwork'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: LayoutBuilder(
                        builder: (context, artBox) {
                          final artDim = math
                              .min(
                                math.max(0.0, artBox.maxWidth - 48.0),
                                artBox.maxHeight,
                              )
                              .clamp(160.0, 320.0);
                          return Visibility(
                            visible: !hideCoverArtwork,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: _AnimatedCoverCarousel(
                              track: track,
                              size: artDim,
                              borderRadius: 16,
                              fullWidthMobile: true,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              IgnorePointer(
                ignoring: activePanel != SidePanelTab.lyrics,
                child: AnimatedOpacity(
                  key: const Key('fs_mobile_lyrics_opacity'),
                  opacity: activePanel == SidePanelTab.lyrics ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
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
                ignoring: activePanel != SidePanelTab.queue,
                child: AnimatedOpacity(
                  key: const Key('fs_mobile_queue_opacity'),
                  opacity: activePanel == SidePanelTab.queue ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  child: QueueAndLyricsPanel(
                    key: const ValueKey('fs_mobile_panel_queue'),
                    initialTab: SidePanelTab.queue,
                    transparentBackground: true,
                    showHeader: false,
                    isVisible: activePanel == SidePanelTab.queue,
                    onNavigateToAlbum: onNavigateToAlbum,
                    onNavigateToArtist: onNavigateToArtist,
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
              titleAndArtist,
              const SizedBox(height: 12),
              seekBar,
              const SizedBox(height: 10),
              transportRow,
              const SizedBox(height: 14),
              utilityActionRow,
            ],
          ),
        ),
      ],
    );
  }
}
