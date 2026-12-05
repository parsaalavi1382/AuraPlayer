/// Multi-artist string & tag-list parser ported directly from
/// `python/utils/artist_parser.py`.
///
/// Pure Dart implementation with zero Flutter UI dependencies.
library;

List<String> _splitOneString(String raw, RegExp? pattern) {
  String cleanToken(String value) {
    return value.trim().replaceAll(RegExp(r';+$'), '').trim();
  }

  if (pattern == null) {
    final cleaned = cleanToken(raw);
    return cleaned.isEmpty ? const [] : [cleaned];
  }

  final parts = raw.split(pattern);
  final cleaned = <String>[];
  for (final part in parts) {
    final token = cleanToken(part);
    if (token.isNotEmpty) {
      cleaned.add(token);
    }
  }
  return cleaned;
}

/// Splits a raw artist tag (`String` or `Iterable<String>`) into individual
/// artist names using the user's active [separators].
///
/// Handles both:
/// 1. Single delimited strings:
///    `"Daft Punk & Pharrell Williams feat. Nile Rodgers"`
///    -> `["Daft Punk", "Pharrell Williams", "Nile Rodgers"]`
/// 2. Multi-value tag lists (each entry also run through separator splitting):
///    `["Travis Scott", "Future", "2 Chainz;"]`
///    -> `["Travis Scott", "Future", "2 Chainz"]`
///
/// Deduplicates case-insensitively while preserving first-seen casing and order,
/// falling back to `["Unknown Artist"]` when empty.
List<String> splitArtists(Object? raw, List<String> separators) {
  if (raw == null) {
    return const ['Unknown Artist'];
  }
  if (raw is String && raw.trim().isEmpty) {
    return const ['Unknown Artist'];
  }

  // Sort longest-first so multi-char tokens like "feat." are matched before
  // any shorter overlapping separator.
  final sortedSeps = separators
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList()
    ..sort((a, b) => b.length.compareTo(a.length));

  RegExp? pattern;
  if (sortedSeps.isNotEmpty) {
    final escaped = sortedSeps.map((sep) {
      final esc = RegExp.escape(sep);
      // Word-like separators (letters/dots, e.g. "feat.", "ft.", "vs.")
      // require surrounding whitespace or word boundaries so artist names like
      // "Soft Cell" or "Daft Punk" are never split mid-word.
      final startsWithWord = RegExp(r'^[a-zA-Z0-9]').hasMatch(sep);
      final endsWithWord = RegExp(r'[a-zA-Z0-9]$').hasMatch(sep);
      final prefix = startsWithWord ? r'(?:\b|\s+)' : '';
      final suffix = endsWithWord ? r'(?:\b|\s+)' : '';
      return '$prefix$esc$suffix';
    }).join('|');
    pattern = RegExp(escaped, caseSensitive: false);
  }

  final rawTokens = <String>[];
  if (raw is Iterable) {
    for (final entry in raw) {
      if (entry == null) continue;
      final str = entry.toString();
      if (str.trim().isEmpty) continue;
      rawTokens.addAll(_splitOneString(str, pattern));
    }
  } else {
    rawTokens.addAll(_splitOneString(raw.toString(), pattern));
  }

  final seenLower = <String>{};
  final deduped = <String>[];
  for (final name in rawTokens) {
    final key = name.toLowerCase();
    if (seenLower.add(key)) {
      deduped.add(name);
    }
  }

  return deduped.isEmpty ? const ['Unknown Artist'] : deduped;
}
