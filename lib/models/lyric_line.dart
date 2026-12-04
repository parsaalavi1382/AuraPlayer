/// Word/syllable timing segment parsed from enhanced LRC `<mm:ss.xx>`,
/// inline `[mm:ss.xx]`, or Apple Music TTML `<span>` timing tags.
class LyricSyllable {
  final String text;
  final double startTime;
  final double endTime;
  final int charStart;
  final int charEnd;

  /// True when this syllable belongs to a background vocal segment.
  final bool isBackground;

  /// True when this syllable glues directly onto the next syllable with no
  /// space between them (matches Stash's `TtmlSyllable.partOfWord`).
  final bool partOfWord;

  const LyricSyllable({
    required this.text,
    required this.startTime,
    required this.endTime,
    required this.charStart,
    required this.charEnd,
    this.isBackground = false,
    this.partOfWord = false,
  });

  int get startMs => (startTime * 1000.0).round();
  int get endMs => (endTime * 1000.0).round();
  double get duration => (endTime - startTime).clamp(0.0, double.infinity);
}

/// A single parsed lyric line (synced, word-synced, background vocal, or plain).
class LyricLine {
  final double timestamp;
  final double endTime;
  final String text;
  final List<LyricSyllable>? syllables;

  /// True when this line is a background vocal (e.g., Apple `[bg:...]` or
  /// TTML `ttm:role="x-bg"`).
  final bool isBackground;

  /// Optional speaker/voice identifier (e.g., `'v1'`, `'v2'`) for duets.
  final String? voice;

  /// Optional inline background vocal sub-lines attached to this line.
  final List<LyricLine> backgroundVocals;

  const LyricLine({
    required this.timestamp,
    required this.endTime,
    required this.text,
    this.syllables,
    this.isBackground = false,
    this.voice,
    this.backgroundVocals = const [],
  });

  bool get hasWordTiming => syllables != null && syllables!.isNotEmpty;

  int get timestampMs => (timestamp * 1000.0).round();
  int get endMs => (endTime * 1000.0).round();
  int get effectiveEndMs => (effectiveEndTime * 1000.0).round();

  /// Matches Stash's `TtmlLine.oppositeAligned` (`agent == "v2" || agent == "v2000"`).
  bool get oppositeAligned => voice == 'v2' || voice == 'v2000';

  /// Latest end timestamp across the line itself, its timed syllables, and
  /// any attached background vocals—ensuring overlapping trailing words are
  /// never clipped when playback advances to the next line.
  double get effectiveEndTime {
    var maxEnd = endTime;
    final syls = syllables;
    if (syls != null) {
      for (final s in syls) {
        if (s.endTime > maxEnd) maxEnd = s.endTime;
      }
    }
    for (final bg in backgroundVocals) {
      final bgEnd = bg.effectiveEndTime;
      if (bgEnd > maxEnd) maxEnd = bgEnd;
    }
    return maxEnd;
  }
}

/// Complete resolved lyrics payload for a track.
class ParsedLyrics {
  final List<LyricLine> lines;
  final String rawText;
  final bool isSynced;

  /// `"ttml"` | `"lrc"` | `"txt"` | `"embedded"` | `null`
  final String? source;

  const ParsedLyrics({
    this.lines = const [],
    this.rawText = '',
    this.isSynced = false,
    this.source,
  });

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  bool get hasWordTiming => lines.any((l) => l.hasWordTiming);
}
