import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Multi-select state for tracks across Mobile & Desktop.
class TrackSelectionState {
  final Set<String> selectedPaths;
  final String? anchorPath;

  const TrackSelectionState({
    this.selectedPaths = const {},
    this.anchorPath,
  });

  bool get isActive => selectedPaths.isNotEmpty;
  int get count => selectedPaths.length;
  bool isSelected(String path) => selectedPaths.contains(path);

  /// Returns selected paths ordered by [visibleOrder] (falling back to
  /// insertion order for any path not in [visibleOrder]).
  List<String> orderedPaths(List<String> visibleOrder) {
    final ordered = <String>[];
    for (final p in visibleOrder) {
      if (selectedPaths.contains(p)) ordered.add(p);
    }
    for (final p in selectedPaths) {
      if (!ordered.contains(p)) ordered.add(p);
    }
    return ordered;
  }
}

class TrackSelectionNotifier extends Notifier<TrackSelectionState> {
  @override
  TrackSelectionState build() => const TrackSelectionState();

  void toggle(String path) {
    final next = Set<String>.of(state.selectedPaths);
    String? nextAnchor = state.anchorPath;
    if (next.contains(path)) {
      next.remove(path);
      if (next.isEmpty) {
        state = const TrackSelectionState();
        return;
      }
      if (nextAnchor == path) {
        nextAnchor = next.last;
      }
    } else {
      next.add(path);
      nextAnchor = path;
    }
    state = TrackSelectionState(selectedPaths: next, anchorPath: nextAnchor);
  }

  void selectRange(String targetPath, List<String> visibleOrder) {
    final targetIdx = visibleOrder.indexOf(targetPath);
    if (targetIdx < 0) {
      toggle(targetPath);
      return;
    }
    final anchor = state.anchorPath ??
        (state.selectedPaths.isNotEmpty ? state.selectedPaths.last : null);
    final anchorIdx = anchor != null ? visibleOrder.indexOf(anchor) : -1;
    if (anchorIdx < 0) {
      final next = Set<String>.of(state.selectedPaths)..add(targetPath);
      state = TrackSelectionState(selectedPaths: next, anchorPath: targetPath);
      return;
    }

    final start = anchorIdx < targetIdx ? anchorIdx : targetIdx;
    final end = anchorIdx < targetIdx ? targetIdx : anchorIdx;
    final next = Set<String>.of(state.selectedPaths);
    for (var i = start; i <= end; i++) {
      next.add(visibleOrder[i]);
    }
    state = TrackSelectionState(selectedPaths: next, anchorPath: anchor);
  }

  void selectAll(List<String> visibleOrder) {
    if (visibleOrder.isEmpty) return;
    state = TrackSelectionState(
      selectedPaths: visibleOrder.toSet(),
      anchorPath: state.anchorPath ?? visibleOrder.first,
    );
  }

  void clear() {
    if (!state.isActive) return;
    state = const TrackSelectionState();
  }
}

final trackSelectionProvider =
    NotifierProvider<TrackSelectionNotifier, TrackSelectionState>(
      TrackSelectionNotifier.new,
    );
