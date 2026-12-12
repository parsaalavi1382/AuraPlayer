import 'package:material_ui/material_ui.dart';

import '../../../models/track.dart';
import '../../theme/aura_theme.dart';
import '../artwork_widget.dart';

/// Shared searchable checkbox track selector used inside `EditPlaylistModal`
/// for both Category 2 (`Favorites`) and Category 3 (`Custom Playlists`).
class EditPlaylistTrackPicker extends StatefulWidget {
  final List<Track> allTracks;
  final Set<String> selectedPaths;
  final ValueChanged<String> onToggleTrack;

  const EditPlaylistTrackPicker({
    super.key,
    required this.allTracks,
    required this.selectedPaths,
    required this.onToggleTrack,
  });

  @override
  State<EditPlaylistTrackPicker> createState() =>
      _EditPlaylistTrackPickerState();
}

class _EditPlaylistTrackPickerState extends State<EditPlaylistTrackPicker> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Track> _filteredTracks() {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.allTracks;
    return widget.allTracks.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artistsDisplay.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final filtered = _filteredTracks();
    final selectedCount = widget.selectedPaths.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Tracks',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              '$selectedCount selected',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('edit_playlist_track_search_field'),
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          style: TextStyle(color: palette.textPrimary, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: 'Search tracks, artists, albums...',
            hintStyle: TextStyle(color: palette.textSecondary, fontSize: 13),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: palette.textSecondary,
            ),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: palette.textSecondary,
                    ),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  )
                : null,
            isDense: true,
            filled: true,
            fillColor: palette.bg,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.accent, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: palette.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      widget.allTracks.isEmpty
                          ? 'No tracks in your library'
                          : 'No matching tracks',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ListView.builder(
                      itemExtent: 54,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final track = filtered[index];
                        final checked =
                            widget.selectedPaths.contains(track.path);
                        return InkWell(
                          key: Key('edit_playlist_track_row_${track.path}'),
                          onTap: () => widget.onToggleTrack(track.path),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: checked,
                                  activeColor: palette.accent,
                                  onChanged: (_) =>
                                      widget.onToggleTrack(track.path),
                                ),
                                ArtworkWidget(
                                  track: track,
                                  size: 36,
                                  borderRadius: 5,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        track.artistsDisplay,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  formatTrackDuration(track.duration),
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 11.5,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
