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
/// Semicolon / User-Edited Standard:
/// - If [userEdited] is `true` OR the raw tag contains `;` (e.g.
///   `"Simon & Garfunkel; AC/DC"`), **only** splits on `;` and never splits on
///   `&`, `/`, `,`, or `feat.`, preserving artist names that contain those
///   characters.
/// - Otherwise (untouched files without `;`), applies the full [separators]
///   list for initial scanning.
List<String> splitArtists(
  Object? raw,
  List<String> separators, {
  bool userEdited = false,
}) {
  if (raw == null) {
    return const ['Unknown Artist'];
  }
  if (raw is String && raw.trim().isEmpty) {
    return const ['Unknown Artist'];
  }

  // Detect whether any raw entry uses the `;` standard (excluding a lone
  // trailing semicolon left by legacy single-artist tags like "2 Chainz;").
  bool hasInternalSemicolon(String s) {
    final trimmed = s.trim().replaceAll(RegExp(r';+$'), '').trim();
    return trimmed.contains(';');
  }

  final bool semicolonOnly = userEdited ||
      (raw is Iterable
          ? raw.any((e) => e != null && hasInternalSemicolon(e.toString()))
          : hasInternalSemicolon(raw.toString()));

  // Sort longest-first so multi-char tokens like "feat." are matched before
  // any shorter overlapping separator.
  final effectiveSeparators = semicolonOnly ? const [';'] : separators;
  final sortedSeps = effectiveSeparators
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
