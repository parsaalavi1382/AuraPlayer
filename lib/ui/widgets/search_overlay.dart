import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/library_groups.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import '../views/album_detail_view.dart';
import '../views/artist_detail_view.dart';
import '../views/artists_view.dart';
import '../views/genre_detail_view.dart';
import 'artwork_widget.dart';
import 'common/artist_links_text.dart';
import 'search/search_track_tile.dart';
import 'selection_action_bar.dart';

part 'search/categorized_search_results.dart';

/// Ranks [items] matching `python/ui/views/search_view.py` `rank_items`:
/// 1. Case-insensitive prefix match (`startsWith`)
/// 2. Case-insensitive substring match (`contains`)
/// 3. Alphabetical fallback
List<T> rankSearchItems<T>(
  List<T> items,
  String query,
  String Function(T item) nameFn,
) {
  final qLower = query.trim().toLowerCase();
  if (qLower.isEmpty) return const [];

  final prefix = <T>[];
  final contains = <T>[];
  for (final item in items) {
    final name = nameFn(item);
    if (name.isEmpty) continue;
    final lower = name.toLowerCase();
    if (lower.startsWith(qLower)) {
      prefix.add(item);
    } else if (lower.contains(qLower)) {
      contains.add(item);
    }
  }
  prefix.sort(
    (a, b) => nameFn(a).toLowerCase().compareTo(nameFn(b).toLowerCase()),
  );
  contains.sort(
    (a, b) => nameFn(a).toLowerCase().compareTo(nameFn(b).toLowerCase()),
  );
  return [...prefix, ...contains];
}

/// Floating modal search overlay for Desktop, modeled 1:1 after
/// `SearchOverlay` in `python/ui/views/search_view.py`.
class DesktopSearchOverlay extends ConsumerWidget {
  final String query;
  final VoidCallback onClose;

  const DesktopSearchOverlay({
    super.key,
    required this.query,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.auraColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onClose,
      child: Container(
        color: Colors.black.withValues(alpha: 0.45),
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
        child: GestureDetector(
          // Consume clicks inside the modal box so backdrop doesn't dismiss.
          onTap: () {},
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 460,
              maxWidth: 680,
              maxHeight: 540,
            ),
            child: Material(
              color: palette.surface,
              elevation: 16,
              shadowColor: Colors.black.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: palette.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: _CategorizedSearchResults(
                query: query,
                isDesktop: true,
                onItemSelected: onClose,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen dedicated search page for Mobile (`Android` / `iOS`), with
/// an auto-focused top search bar and categorized results matching `python/`.
class MobileSearchPage extends ConsumerStatefulWidget {
  const MobileSearchPage({super.key});

  @override
  ConsumerState<MobileSearchPage> createState() => _MobileSearchPageState();
}

class _MobileSearchPageState extends ConsumerState<MobileSearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isMultiSelect = ref.watch(
      trackSelectionProvider.select((s) => s.isActive),
    );
    final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
    final matchedTrackPaths = rankSearchItems<Track>(
      tracks,
      _query,
      (t) => t.title,
    ).map((t) => t.path).toList(growable: false);

    return PopScope(
      canPop: !isMultiSelect,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isMultiSelect) {
          ref.read(trackSelectionProvider.notifier).clear();
        }
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        appBar: isMultiSelect
            ? TrackSelectionBar(availablePaths: matchedTrackPaths)
            : AppBar(
                backgroundColor: palette.surface,
                titleSpacing: 0,
                title: TextField(
                  key: const Key('mobile_search_text_field'),
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: true,
                  style: TextStyle(color: palette.textPrimary, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Search tracks, artists, albums, genres...',
                    hintStyle:
                        TextStyle(color: palette.textSecondary, fontSize: 14),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onChanged: (val) => setState(() => _query = val),
                ),
                actions: [
                  if (_query.isNotEmpty)
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: palette.textSecondary,
                      ),
                      onPressed: () {
                        _controller.clear();
                        setState(() => _query = '');
                        _focusNode.requestFocus();
                      },
                    ),
                ],
              ),
        body: _CategorizedSearchResults(
          query: _query,
          isDesktop: false,
          onItemSelected: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}
