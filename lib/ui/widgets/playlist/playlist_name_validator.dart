import '../../../models/playlist.dart';

/// Shared real-time playlist name validation for both Create and Edit Playlist
/// flows.
///
/// - Rejects empty/whitespace-only names.
/// - Rejects exact **case-sensitive** matches against other custom playlists
///   (excluding [excludePlaylistId] when editing an existing playlist).
/// - Allows names that differ in letter case (e.g., `rock` vs. `Rock`).
String? validateCustomPlaylistName({
  required String rawName,
  required List<Playlist> existingPlaylists,
  String? excludePlaylistId,
}) {
  final trimmed = rawName.trim();
  if (trimmed.isEmpty) {
    return 'Playlist name cannot be empty';
  }
  for (final pl in existingPlaylists) {
    if (SmartPlaylistIds.isSmart(pl.id) || pl.id == excludePlaylistId) {
      continue;
    }
    if (pl.name.trim() == trimmed) {
      return 'A playlist with this exact name already exists';
    }
  }
  return null;
}
