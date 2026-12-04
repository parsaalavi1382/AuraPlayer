import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

import '../models/lyric_line.dart';

/// Standard LRC, Enhanced word/syllable LRC (`<mm:ss.xx>`), Apple-style timed
/// lyrics (trailing end-timestamps, `[bg:...]` background vocals, `v1:`/`v2:`
/// duet markers, inline `[mm:ss.xx]` word tags), and Apple Music `.ttml` XML
/// parser & offline lyrics resolver.
///
/// Pure Dart implementation with zero Flutter UI dependencies.

class _RawSyllable {
  final String text;
  final double startTime;
  double? explicitEndTime;
  bool partOfWord;

  _RawSyllable(
    this.text,
    this.startTime, {
    this.explicitEndTime,
    this.partOfWord = false,
  });
}

class _ParsedSegment {
  final String cleanText;
  final List<_RawSyllable>? syllables;
  final double? explicitLineEnd;

  const _ParsedSegment({
    required this.cleanText,
    required this.syllables,
    this.explicitLineEnd,
  });
}

final RegExp _bracketTimestampPattern = RegExp(
  r'\[\s*(?:(\d+)\s*:\s*)?(\d+)\s*:\s*(\d+(?:[.:]\d+)?)\s*\]',
);

final RegExp _angleTimestampPattern = RegExp(
  r'<\s*(?:(\d+)\s*:\s*)?(\d+)\s*:\s*(\d+(?:[.:]\d+)?)\s*>',
);

final RegExp _offsetTagPattern = RegExp(
  r'^\[\s*offset\s*:\s*([+-]?\d+)\s*\]$',
  caseSensitive: false,
);

final RegExp _voicePrefixPattern = RegExp(
  r'^(v\d+)\s*:\s*',
  caseSensitive: false,
);

final RegExp _bgBlockPattern = RegExp(
  r'\[bg\s*:\s*(.*?)\](?!\d)',
  caseSensitive: false,
);

/// Parses `hh:mm:ss.xxx`, `mm:ss.xx`, `mm:ss:xx`, or `ss.xxx` timestamps into
/// seconds.
double? _parseTimestampGroups(
  String? hoursGroup,
  String? minutesGroup,
  String? secondsGroup,
) {
  if (minutesGroup == null || secondsGroup == null) return null;
  final hours = hoursGroup != null ? int.tryParse(hoursGroup) ?? 0 : 0;
  final minutes = int.tryParse(minutesGroup);
  final normalizedSec = secondsGroup.replaceAll(':', '.');
  final seconds = double.tryParse(normalizedSec);
  if (minutes == null || seconds == null) return null;
  return hours * 3600.0 + minutes * 60.0 + seconds;
}

double? _parseTtmlTime(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final v = raw.trim();
  if (v.endsWith('ms')) {
    final ms = double.tryParse(v.substring(0, v.length - 2));
    return ms != null ? ms / 1000.0 : null;
  }
  if (v.endsWith('s')) {
    return double.tryParse(v.substring(0, v.length - 1));
  }
  final parts = v.split(':');
  if (parts.length == 1) {
    return double.tryParse(parts[0]);
  }
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = double.tryParse(parts[1]);
    return (m != null && s != null) ? m * 60.0 + s : null;
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = double.tryParse(parts[2]);
    return (h != null && m != null && s != null)
        ? h * 3600.0 + m * 60.0 + s
        : null;
  }
  return null;
}

/// Parses `<mm:ss.xx>` syllable/word timestamps inside a line while preserving
/// exact word boundaries, intra-word syllables, and trailing end-timestamps.
_ParsedSegment _parseLineSyllables(
  String rawText,
  double defaultStartTime,
  double offsetSeconds,
) {
  final normalized = rawText.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  final matches = _angleTimestampPattern.allMatches(normalized).toList();
  if (matches.isEmpty) {
    return _ParsedSegment(cleanText: normalized, syllables: null);
  }

  final syllables = <_RawSyllable>[];
  double? explicitLineEnd;

  // Text appearing before the first inline tag inherits line start timestamp.
  if (matches.first.start > 0) {
    final preRaw = normalized.substring(0, matches.first.start);
    if (preRaw.trim().isNotEmpty) {
      final hasTrailingSpace = preRaw.endsWith(' ');
      final trimmed = preRaw.trim();
      syllables.add(
        _RawSyllable(
          hasTrailingSpace ? '$trimmed ' : trimmed,
          defaultStartTime,
        ),
      );
    }
  }

  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final parsed = _parseTimestampGroups(
      match.group(1),
      match.group(2),
      match.group(3),
    );
    final totalSeconds = math.max(
      0.0,
      (parsed ?? defaultStartTime) + offsetSeconds,
    );

    final startIdx = match.end;
    final endIdx =
        (i + 1 < matches.length) ? matches[i + 1].start : normalized.length;
    final slice = normalized.substring(startIdx, endIdx);
    final trimmed = slice.trim();

    if (trimmed.isEmpty) {
      // An empty timestamp token acts as an explicit end-timestamp for the
      // preceding syllable (and for the line if it's the final trailing tag).
      if (syllables.isNotEmpty) {
        final prev = syllables.last;
        prev.explicitEndTime ??= totalSeconds;
        // If whitespace existed between this end-tag and the next word tag,
        // ensure the preceding syllable carries a single trailing space.
        if (slice.contains(' ') &&
            i + 1 < matches.length &&
            !prev.text.endsWith(' ')) {
          syllables[syllables.length - 1] = _RawSyllable(
            '${prev.text} ',
            prev.startTime,
            explicitEndTime: prev.explicitEndTime,
          );
        }
      }
      if (i == matches.length - 1) {
        explicitLineEnd = totalSeconds;
      }
      continue;
    }

    // Preserve whether there was a leading space right after the tag or
    // trailing space before the next tag without introducing spurious spaces
    // inside multi-syllable words like `<00:01.00>beau<00:01.20>ti<00:01.40>ful`.
    if (slice.startsWith(' ') &&
        syllables.isNotEmpty &&
        !syllables.last.text.endsWith(' ')) {
      final prev = syllables.last;
      syllables[syllables.length - 1] = _RawSyllable(
        '${prev.text} ',
        prev.startTime,
        explicitEndTime: prev.explicitEndTime,
      );
    }

    final preserveTrailingSpace =
        slice.endsWith(' ') && i + 1 < matches.length;
    syllables.add(
      _RawSyllable(
        preserveTrailingSpace ? '$trimmed ' : trimmed,
        totalSeconds,
      ),
    );
  }

  // Strip any trailing space from the final syllable.
  if (syllables.isNotEmpty && syllables.last.text.endsWith(' ')) {
    final last = syllables.last;
    syllables[syllables.length - 1] = _RawSyllable(
      last.text.trimRight(),
      last.startTime,
      explicitEndTime: last.explicitEndTime,
    );
  }

  final cleanText = syllables.isNotEmpty
      ? syllables.map((s) => s.text).join().trim()
      : normalized
          .replaceAll(_angleTimestampPattern, '')
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .trim();

  return _ParsedSegment(
    cleanText: cleanText,
    syllables: syllables.isEmpty ? null : syllables,
    explicitLineEnd: explicitLineEnd,
  );
}

List<LyricSyllable> _buildSyllables(
  List<_RawSyllable> rawSyllables,
  double lineEnd, {
  bool isBackground = false,
}) {
  final built = <LyricSyllable>[];
  var charCursor = 0;

  for (var i = 0; i < rawSyllables.length; i++) {
    final item = rawSyllables[i];
    var sEnd = item.explicitEndTime ??
        ((i + 1 < rawSyllables.length)
            ? rawSyllables[i + 1].startTime
            : lineEnd);
    if (sEnd <= item.startTime) {
      sEnd = item.startTime + 0.35;
    }
    final hasTrailingSpace = item.text.endsWith(' ');
    final isLast = i == rawSyllables.length - 1;
    final cleanWord = item.text.trim();
    final glued = item.partOfWord || (!hasTrailingSpace && !isLast);
    final len = item.text.length;
    built.add(
      LyricSyllable(
        text: cleanWord.isEmpty ? item.text : cleanWord,
        startTime: item.startTime,
        endTime: sEnd,
        charStart: charCursor,
        charEnd: charCursor + len,
        isBackground: isBackground,
        partOfWord: glued && !isLast,
      ),
    );
    charCursor += len;
  }
  return built;
}

class _RawLineRecord {
  final double startTime;
  final String body;
  final String? voice;
  final bool isBackground;
  final List<String> inlineBgBlocks;

  _RawLineRecord({
    required this.startTime,
    required this.body,
    this.voice,
    this.isBackground = false,
    this.inlineBgBlocks = const [],
  });
}

/// Parses standard `[mm:ss.xx]`, enhanced `<mm:ss.xx>`, inline bracket
/// `[mm:ss.xx]word`, and Apple-style (`[bg:...]`, `v1:`/`v2:`, trailing end
/// timestamps) LRC content into sorted [LyricLine] entries.
List<LyricLine> parseLrc(String lrcText) {
  var offsetSeconds = 0.0;
  final rawRecords = <_RawLineRecord>[];

  for (final rawLine in lrcText.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    final offsetMatch = _offsetTagPattern.firstMatch(line);
    if (offsetMatch != null) {
      final offsetMs = int.tryParse(offsetMatch.group(1) ?? '');
      if (offsetMs != null) {
        // Standard LRC spec: positive offset shifts lyrics earlier (or vice
        // versa); subtracting offsetMs/1000 aligns timestamps cleanly.
        offsetSeconds = -offsetMs / 1000.0;
      }
      continue;
    }

    // Handle standalone `[bg:...]` line without leading timestamp (attach to
    // the most recently parsed line as an inline background vocal).
    if (line.toLowerCase().startsWith('[bg:') &&
        !_bracketTimestampPattern.hasMatch(line.substring(0, math.min(line.length, 4)))) {
      final bgMatch = _bgBlockPattern.firstMatch(line);
      if (bgMatch != null && rawRecords.isNotEmpty) {
        final prev = rawRecords.removeLast();
        rawRecords.add(
          _RawLineRecord(
            startTime: prev.startTime,
            body: prev.body,
            voice: prev.voice,
            isBackground: prev.isBackground,
            inlineBgBlocks: [...prev.inlineBgBlocks, bgMatch.group(1) ?? ''],
          ),
        );
        continue;
      }
    }

    final matches = _bracketTimestampPattern.allMatches(line).toList();
    if (matches.isEmpty) continue;

    // Distinguish consecutive leading chorus tags (`[00:10.00][01:20.00]Text`)
    // from inline word-level bracket tags (`[00:10.00]Hello [00:10.50]world`).
    final leadingMatches = <RegExpMatch>[matches.first];
    var cursor = matches.first.end;
    var hasInlineBracketWords = false;
    for (var i = 1; i < matches.length; i++) {
      final between = line.substring(cursor, matches[i].start).trim();
      if (between.isEmpty && !hasInlineBracketWords) {
        leadingMatches.add(matches[i]);
        cursor = matches[i].end;
      } else {
        hasInlineBracketWords = true;
        break;
      }
    }

    var body = line.substring(leadingMatches.last.end).trim();
    if (hasInlineBracketWords) {
      // Convert inline `[mm:ss.xx]` word tags into `<mm:ss.xx>` syntax so the
      // unified syllable pipeline handles them seamlessly.
      body = body.replaceAllMapped(_bracketTimestampPattern, (m) {
        final inner = m.group(0)!;
        return '<${inner.substring(1, inner.length - 1)}>';
      });
    }

    // Extract optional Apple-style `v1:` / `v2:` voice prefix.
    String? voice;
    final voiceMatch = _voicePrefixPattern.firstMatch(body);
    if (voiceMatch != null) {
      voice = voiceMatch.group(1)!.toLowerCase();
      body = body.substring(voiceMatch.end).trim();
    }

    // Extract optional inline `[bg:...]` background vocal markers.
    final bgBlocks = <String>[];
    body = body.replaceAllMapped(_bgBlockPattern, (m) {
      final inner = (m.group(1) ?? '').trim();
      if (inner.isNotEmpty) bgBlocks.add(inner);
      return '';
    }).trim();

    // Detect explicit standalone background-only line (`[bg:...]` was the entire body).
    final isBackgroundOnly = body.isEmpty && bgBlocks.isNotEmpty;

    for (final m in leadingMatches) {
      final ts = _parseTimestampGroups(m.group(1), m.group(2), m.group(3));
      if (ts == null) continue;
      final adjusted = math.max(0.0, ts + offsetSeconds);
      if (isBackgroundOnly) {
        rawRecords.add(
          _RawLineRecord(
            startTime: adjusted,
            body: bgBlocks.join(' '),
            voice: voice,
            isBackground: true,
          ),
        );
      } else {
        rawRecords.add(
          _RawLineRecord(
            startTime: adjusted,
            body: body,
            voice: voice,
            isBackground: false,
            inlineBgBlocks: bgBlocks,
          ),
        );
      }
    }
  }

  // Stash LrcParser rule: drop blank timestamp-only lines that collide with a
  // sung line at the same timestamp, and return empty if no sung lines exist.
  if (rawRecords.every((r) => r.body.trim().isEmpty && r.inlineBgBlocks.isEmpty)) {
    return const [];
  }
  final sungCentis = <int>{
    for (final r in rawRecords)
      if (r.body.trim().isNotEmpty || r.inlineBgBlocks.isNotEmpty)
        (r.startTime * 100).round(),
  };

  // Group duplicate timestamps rounded to centiseconds (`0.01s`).
  final grouped = <int, List<_RawLineRecord>>{};
  for (final rec in rawRecords) {
    final centis = (rec.startTime * 100).round();
    final isBlank = rec.body.trim().isEmpty && rec.inlineBgBlocks.isEmpty;
    if (isBlank && sungCentis.contains(centis)) continue;
    grouped.putIfAbsent(centis, () => <_RawLineRecord>[]).add(rec);
  }

  final sortedKeys = grouped.keys.toList()..sort();
  final staged = <(
    double ts,
    _ParsedSegment segment,
    String? voice,
    bool isBg,
    List<String> bgBlocks,
  )>[];

  for (final key in sortedKeys) {
    final ts = key / 100.0;
    final group = grouped[key]!;
    final mergedBody = group.map((r) => r.body).join('\n');
    final voice = group.map((r) => r.voice).firstWhere(
          (v) => v != null,
          orElse: () => null,
        );
    final isBg = group.every((r) => r.isBackground);
    final bgBlocks = <String>[
      for (final r in group) ...r.inlineBgBlocks,
    ];
    final segment = _parseLineSyllables(mergedBody, ts, offsetSeconds);
    staged.add((ts, segment, voice, isBg, bgBlocks));
  }

  final lines = <LyricLine>[];
  for (var i = 0; i < staged.length; i++) {
    final (ts, segment, voice, isBg, bgBlocks) = staged[i];
    final nextLineTs =
        (i + 1 < staged.length) ? staged[i + 1].$1 : (ts + 4.5);
    var lineEnd = segment.explicitLineEnd ?? nextLineTs;
    if (lineEnd <= ts) {
      lineEnd = math.max(nextLineTs, ts + 2.5);
    }

    final builtSyllables = segment.syllables != null
        ? _buildSyllables(
            segment.syllables!,
            lineEnd,
            isBackground: isBg,
          )
        : null;

    if (builtSyllables != null && builtSyllables.isNotEmpty) {
      final maxSylEnd = builtSyllables
          .map((s) => s.endTime)
          .reduce(math.max);
      if (maxSylEnd > lineEnd) {
        lineEnd = maxSylEnd;
      }
    }

    final parsedBgVocals = <LyricLine>[];
    for (final bgRaw in bgBlocks) {
      final bgSeg = _parseLineSyllables(bgRaw, ts, offsetSeconds);
      final bgStart = (bgSeg.syllables != null && bgSeg.syllables!.isNotEmpty)
          ? bgSeg.syllables!.first.startTime
          : ts;
      final bgEnd = bgSeg.explicitLineEnd ?? lineEnd;
      parsedBgVocals.add(
        LyricLine(
          timestamp: bgStart,
          endTime: bgEnd > bgStart ? bgEnd : bgStart + 2.0,
          text: bgSeg.cleanText,
          syllables: bgSeg.syllables != null
              ? _buildSyllables(
                  bgSeg.syllables!,
                  bgEnd > bgStart ? bgEnd : bgStart + 2.0,
                  isBackground: true,
                )
              : null,
          isBackground: true,
          voice: voice,
        ),
      );
    }

    lines.add(
      LyricLine(
        timestamp: ts,
        endTime: lineEnd,
        text: segment.cleanText,
        syllables: builtSyllables,
        isBackground: isBg,
        voice: voice,
        backgroundVocals: parsedBgVocals,
      ),
    );
  }

  return lines;
}

/// Parses Apple Music TTML (`.ttml`) timed text XML into [LyricLine] entries
/// matching Stash's `TtmlParser.kt`: word-level `<span>` timing with `partOfWord`
/// gluing, line-timed `<p>` proportional word splitting + inline `(adlib)`
/// extraction, duet `ttm:agent`, and `ttm:role="x-bg"` background vocals.
List<LyricLine> parseTtml(String ttmlText) {
  final cleanedXml = ttmlText.startsWith('\uFEFF')
      ? ttmlText.substring(1)
      : ttmlText;
  if (RegExp(r'itunes:timing\s*=\s*"None"', caseSensitive: false)
      .hasMatch(cleanedXml)) {
    return const [];
  }

  // Strip `<div itunes:songPart="Instrumental">...</div>` blocks (Stash rule).
  final withoutInstrumental = cleanedXml.replaceAll(
    RegExp(
      r'<div\b[^>]*itunes:songPart\s*=\s*"Instrumental"[^>]*>.*?</div>',
      dotAll: true,
      caseSensitive: false,
    ),
    '',
  );

  final lines = <LyricLine>[];
  final pPattern = RegExp(
    r'<p\b([^>]*)>(.*?)</p>',
    dotAll: true,
    caseSensitive: false,
  );
  final attrPattern = RegExp(r'([\w:.-]+)\s*=\s*"([^"]*)"');
  final spanPattern = RegExp(
    r'<span\b([^>]*)>(.*?)</span>',
    dotAll: true,
    caseSensitive: false,
  );
  final zeroWidthPattern = RegExp(r'[\u200B-\u200D\uFEFF]');

  bool isRenderable(String s) =>
      s.replaceAll(zeroWidthPattern, '').trim().isNotEmpty;

  Map<String, String> parseAttrs(String raw) {
    final map = <String, String>{};
    for (final m in attrPattern.allMatches(raw)) {
      map[m.group(1)!.toLowerCase()] = m.group(2)!;
    }
    return map;
  }

  String unescapeXml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'");
  }

  String stripTags(String input) {
    return unescapeXml(
      input.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll(RegExp(r'\s+'), ' '),
    ).trim();
  }

  List<_RawSyllable> wordsToProportionalSyllables(
    String text,
    double fromSec,
    double toSec,
  ) {
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final chars = math.max(1, words.fold<int>(0, (acc, w) => acc + w.length));
    final span = math.max(0.0, toSec - fromSec);
    var cursor = fromSec;
    final out = <_RawSyllable>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final start = cursor;
      final end = (i == words.length - 1)
          ? toSec
          : math.min(toSec, cursor + (w.length / chars) * span);
      cursor = end;
      out.add(
        _RawSyllable(
          i < words.length - 1 ? '$w ' : w,
          start,
          explicitEndTime: end,
          partOfWord: false,
        ),
      );
    }
    return out;
  }

  for (final pMatch in pPattern.allMatches(withoutInstrumental)) {
    final pAttrs = parseAttrs(pMatch.group(1) ?? '');
    final pBody = pMatch.group(2) ?? '';
    final pBegin = _parseTtmlTime(pAttrs['begin']);
    final pEnd = _parseTtmlTime(pAttrs['end']);
    final voice = pAttrs['ttm:agent'] ?? pAttrs['agent'];

    final mainSyllables = <_RawSyllable>[];
    final bgVocals = <LyricLine>[];

    // Check for explicit background vocal span (`ttm:role="x-bg"`).
    final bgSpanPattern = RegExp(
      r'<span\b([^>]*ttm:role\s*=\s*"x-bg"[^>]*)>(.*?)</span>',
      dotAll: true,
      caseSensitive: false,
    );
    final bodyWithoutBg = pBody.replaceAllMapped(bgSpanPattern, (bgMatch) {
      final bgAttrs = parseAttrs(bgMatch.group(1) ?? '');
      final inner = bgMatch.group(2) ?? '';
      final bgWords = <_RawSyllable>[];
      final bgMatches = spanPattern.allMatches(inner).toList();
      for (var i = 0; i < bgMatches.length; i++) {
        final s = bgMatches[i];
        final sAttrs = parseAttrs(s.group(1) ?? '');
        final sBegin = _parseTtmlTime(sAttrs['begin']);
        final sEnd = _parseTtmlTime(sAttrs['end']);
        final rawText = unescapeXml(
          (s.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), ''),
        );
        final wordText = rawText.replaceAll('(', '').replaceAll(')', '').trim();
        if (sBegin != null && isRenderable(wordText)) {
          final hasBetweenSpace = (i + 1 < bgMatches.length) &&
              inner
                  .substring(s.end, bgMatches[i + 1].start)
                  .contains(RegExp(r'\s'));
          final partOfWord = (i + 1 < bgMatches.length) &&
              !hasBetweenSpace &&
              !rawText.endsWith(' ') &&
              !wordText.endsWith(',');
          bgWords.add(
            _RawSyllable(
              partOfWord || i == bgMatches.length - 1 ? wordText : '$wordText ',
              sBegin,
              explicitEndTime: sEnd,
              partOfWord: partOfWord,
            ),
          );
        }
      }
      if (bgWords.isNotEmpty) {
        final bgStart =
            _parseTtmlTime(bgAttrs['begin']) ?? bgWords.first.startTime;
        final bgEnd = _parseTtmlTime(bgAttrs['end']) ??
            bgWords.last.explicitEndTime ??
            pEnd ??
            (bgStart + 2.0);
        bgVocals.add(
          LyricLine(
            timestamp: bgStart,
            endTime: bgEnd > bgStart ? bgEnd : bgStart + 2.0,
            text: bgWords.map((w) => w.text).join().trim(),
            syllables: _buildSyllables(bgWords, bgEnd, isBackground: true),
            isBackground: true,
            voice: voice,
          ),
        );
      } else {
        final plainBg =
            stripTags(inner).replaceAll('(', '').replaceAll(')', '').trim();
        if (isRenderable(plainBg) && pBegin != null) {
          final bgEnd = pEnd ?? (pBegin + 4.0);
          bgVocals.add(
            LyricLine(
              timestamp: pBegin,
              endTime: bgEnd,
              text: plainBg,
              isBackground: true,
              voice: voice,
            ),
          );
        }
      }
      return '';
    });

    final spanMatches = spanPattern.allMatches(bodyWithoutBg).toList();
    for (var i = 0; i < spanMatches.length; i++) {
      final s = spanMatches[i];
      final sAttrs = parseAttrs(s.group(1) ?? '');
      final sBegin = _parseTtmlTime(sAttrs['begin']);
      final sEnd = _parseTtmlTime(sAttrs['end']);
      final rawText = unescapeXml(
        (s.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), ''),
      );
      final word = rawText.trim();
      if (sBegin == null || !isRenderable(word)) continue;

      final hasBetweenSpace = (i + 1 < spanMatches.length) &&
          bodyWithoutBg
              .substring(s.end, spanMatches[i + 1].start)
              .contains(RegExp(r'\s'));
      final partOfWord = (i + 1 < spanMatches.length) &&
          !hasBetweenSpace &&
          !rawText.endsWith(' ') &&
          !word.endsWith(',');
      mainSyllables.add(
        _RawSyllable(
          partOfWord || i == spanMatches.length - 1 ? word : '$word ',
          sBegin,
          explicitEndTime: sEnd,
          partOfWord: partOfWord,
        ),
      );
    }

    // Line-timed <p> with no per-word spans (Stash TtmlParser.kt lines 134-182):
    // split into proportional word syllables and extract inline `(adlib)` rows.
    if (mainSyllables.isEmpty && pBegin != null && pEnd != null) {
      final t = stripTags(bodyWithoutBg);
      if (isRenderable(t)) {
        final totalDur = math.max(0.0, pEnd - pBegin);
        final totalChars = math.max(1, t.length);
        double secAt(int charIdx) =>
            (pBegin + (charIdx / totalChars) * totalDur).clamp(pBegin, pEnd);

        final parenMatches = RegExp(r'\(([^)]+)\)').allMatches(t).toList();
        if (parenMatches.isNotEmpty) {
          final leadText =
              t.replaceAll(RegExp(r'\s*\([^)]+\)\s*'), ' ').trim();
          mainSyllables.addAll(
            wordsToProportionalSyllables(leadText, pBegin, pEnd),
          );
          for (final pm in parenMatches) {
            final inner = (pm.group(1) ?? '').trim();
            if (!isRenderable(inner)) continue;
            final bStart = secAt(pm.start);
            final bEnd = secAt(pm.end);
            final bSyls = wordsToProportionalSyllables(inner, bStart, bEnd);
            if (bSyls.isNotEmpty) {
              bgVocals.add(
                LyricLine(
                  timestamp: bStart,
                  endTime: bEnd > bStart ? bEnd : bStart + 1.0,
                  text: inner,
                  syllables: _buildSyllables(bSyls, bEnd, isBackground: true),
                  isBackground: true,
                  voice: voice,
                ),
              );
            }
          }
        } else {
          mainSyllables.addAll(wordsToProportionalSyllables(t, pBegin, pEnd));
        }
      }
    }

    final cleanText = mainSyllables.isNotEmpty
        ? mainSyllables.map((s) => s.text).join().trim()
        : stripTags(bodyWithoutBg);

    if (cleanText.isEmpty && bgVocals.isEmpty) continue;

    // Lead window covers its adlibs so they are never clipped (Stash rule).
    var ls = pBegin ??
        (mainSyllables.isNotEmpty
            ? mainSyllables.first.startTime
            : bgVocals.map((b) => b.timestamp).reduce(math.min));
    var le = pEnd ??
        (mainSyllables.isNotEmpty
            ? (mainSyllables.last.explicitEndTime ??
                mainSyllables.last.startTime + 0.5)
            : bgVocals.map((b) => b.endTime).reduce(math.max));
    for (final bg in bgVocals) {
      if (bg.timestamp < ls) ls = bg.timestamp;
      if (bg.endTime > le) le = bg.endTime;
    }

    lines.add(
      LyricLine(
        timestamp: ls,
        endTime: le > ls ? le : ls + 3.0,
        text: cleanText,
        syllables: mainSyllables.isNotEmpty
            ? _buildSyllables(mainSyllables, le)
            : null,
        voice: voice,
        backgroundVocals: bgVocals,
      ),
    );
  }

  lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  return lines;
}

double? _parseJsonTimeValue(dynamic raw, {bool preferMs = false}) {
  if (raw == null) return null;
  if (raw is num) {
    final v = raw.toDouble();
    if (v < 0) return null;
    if (preferMs || v >= 1000.0) {
      return v / 1000.0;
    }
    return v;
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final asNum = double.tryParse(trimmed);
    if (asNum != null) {
      return (preferMs || asNum >= 1000.0) ? asNum / 1000.0 : asNum;
    }
    return _parseTtmlTime(trimmed);
  }
  return null;
}

/// Parses Apple Music / Stash / Spicy Lyrics JSON-derived timed structures
/// (including nested TTML payloads, word/syllable arrays, overlapping word
/// durations, duet voices, and background vocals) into sorted [LyricLine]s.
List<LyricLine> parseJsonLyrics(String jsonText) {
  final trimmed = jsonText.trim();
  if (trimmed.isEmpty) return const [];

  dynamic decoded;
  try {
    decoded = jsonDecode(trimmed);
  } catch (_) {
    return const [];
  }

  // Handle Spicy Lyrics API response (`{"Status": 200, "Body": {"Type": "Syllable"|"Line", "Content": [...]}}`)
  // matching Stash's `SpicyLyricsSource.kt`.
  if (decoded is Map<String, dynamic>) {
    final bodyObj = decoded['Body'];
    if (bodyObj is Map<String, dynamic> && bodyObj['Content'] is List) {
      final type = bodyObj['Type']?.toString();
      final content = bodyObj['Content'] as List;
      if (type == 'Syllable') {
        final spicyLines = <LyricLine>[];
        for (final entry in content) {
          if (entry is! Map<String, dynamic>) continue;
          if (entry['Type']?.toString() != 'Vocal') continue;
          final leadObj = entry['Lead'];
          if (leadObj is! Map<String, dynamic>) continue;
          final rawSyls = leadObj['Syllables'];
          if (rawSyls is! List || rawSyls.isEmpty) continue;

          List<_RawSyllable> parseSpicySyls(List list) {
            final res = <_RawSyllable>[];
            for (var i = 0; i < list.length; i++) {
              final s = list[i];
              if (s is! Map<String, dynamic>) continue;
              final txt = (s['Text'] ?? '').toString().trim();
              if (txt.isEmpty) continue;
              final st = (s['StartTime'] is num)
                  ? (s['StartTime'] as num).toDouble()
                  : 0.0;
              final en = (s['EndTime'] is num)
                  ? (s['EndTime'] as num).toDouble()
                  : st;
              final part = s['IsPartOfWord'] == true && i < list.length - 1;
              res.add(
                _RawSyllable(
                  part || i == list.length - 1 ? txt : '$txt ',
                  st,
                  explicitEndTime: en,
                  partOfWord: part,
                ),
              );
            }
            return res;
          }

          final leadSyls = parseSpicySyls(rawSyls);
          if (leadSyls.isEmpty) continue;
          var begin = (leadObj['StartTime'] is num)
              ? (leadObj['StartTime'] as num).toDouble()
              : leadSyls.first.startTime;
          var end = (leadObj['EndTime'] is num)
              ? (leadObj['EndTime'] as num).toDouble()
              : (leadSyls.last.explicitEndTime ?? begin + 2.0);
          final voice = entry['OppositeAligned'] == true ? 'v2' : 'v1';

          final bgList = <LyricLine>[];
          final rawBgs = entry['Background'];
          if (rawBgs is List) {
            for (final bg in rawBgs) {
              if (bg is! Map<String, dynamic>) continue;
              final bgSylList = bg['Syllables'];
              if (bgSylList is! List || bgSylList.isEmpty) continue;
              final parsedBgSyls = parseSpicySyls(bgSylList);
              if (parsedBgSyls.isEmpty) continue;
              final bgBegin = (bg['StartTime'] is num)
                  ? (bg['StartTime'] as num).toDouble()
                  : parsedBgSyls.first.startTime;
              final bgEnd = (bg['EndTime'] is num)
                  ? (bg['EndTime'] as num).toDouble()
                  : (parsedBgSyls.last.explicitEndTime ?? bgBegin + 1.5);
              if (bgBegin < begin) begin = bgBegin;
              if (bgEnd > end) end = bgEnd;
              bgList.add(
                LyricLine(
                  timestamp: bgBegin,
                  endTime: bgEnd > bgBegin ? bgEnd : bgBegin + 1.5,
                  text: parsedBgSyls.map((s) => s.text).join().trim(),
                  syllables:
                      _buildSyllables(parsedBgSyls, bgEnd, isBackground: true),
                  isBackground: true,
                  voice: voice,
                ),
              );
            }
          }

          spicyLines.add(
            LyricLine(
              timestamp: begin,
              endTime: end > begin ? end : begin + 2.0,
              text: leadSyls.map((s) => s.text).join().trim(),
              syllables: _buildSyllables(leadSyls, end),
              voice: voice,
              backgroundVocals: bgList,
            ),
          );
        }
        spicyLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        return spicyLines;
      } else if (type == 'Line') {
        final lineItems = <LyricLine>[];
        for (final entry in content) {
          if (entry is! Map<String, dynamic>) continue;
          final txt = (entry['Text'] ?? '').toString().trim();
          if (txt.isEmpty) continue;
          final st = (entry['StartTime'] is num)
              ? (entry['StartTime'] as num).toDouble()
              : 0.0;
          lineItems.add(LyricLine(timestamp: st, endTime: st + 4.0, text: txt));
        }
        lineItems.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        for (var i = 0; i < lineItems.length - 1; i++) {
          final cur = lineItems[i];
          lineItems[i] = LyricLine(
            timestamp: cur.timestamp,
            endTime: math.max(cur.timestamp + 0.5, lineItems[i + 1].timestamp),
            text: cur.text,
          );
        }
        return lineItems;
      }
    }

    // Handle Apple Music API envelope containing a raw `ttml` string.
    final directTtml = decoded['ttml'];
    if (directTtml is String && directTtml.contains('<p')) {
      return parseTtml(directTtml);
    }
    final data = decoded['data'];
    if (data is List && data.isNotEmpty) {
      final first = data.first;
      if (first is Map<String, dynamic>) {
        final attrs = first['attributes'];
        if (attrs is Map<String, dynamic> && attrs['ttml'] is String) {
          return parseTtml(attrs['ttml'] as String);
        }
      }
    }
  }

  List<dynamic>? rawLines;
  if (decoded is List) {
    rawLines = decoded;
  } else if (decoded is Map<String, dynamic>) {
    for (final key in const ['lines', 'lyrics', 'content', 'items']) {
      final candidate = decoded[key];
      if (candidate is List) {
        rawLines = candidate;
        break;
      }
    }
  }
  if (rawLines == null || rawLines.isEmpty) return const [];

  LyricLine? parseLineMap(
    Map<String, dynamic> map, {
    bool forceBackground = false,
  }) {
    final start = _parseJsonTimeValue(
          map['startTimeMs'] ?? map['start_time_ms'] ?? map['beginMs'],
          preferMs: true,
        ) ??
        _parseJsonTimeValue(
          map['startTime'] ??
              map['start'] ??
              map['begin'] ??
              map['timestamp'] ??
              map['time'],
        );
    if (start == null) return null;

    var end = _parseJsonTimeValue(
          map['endTimeMs'] ?? map['end_time_ms'] ?? map['endMs'],
          preferMs: true,
        ) ??
        _parseJsonTimeValue(map['endTime'] ?? map['end'] ?? map['until']);

    final rawWords =
        map['syllables'] ?? map['words'] ?? map['segments'] ?? map['spans'];
    final rawSyllables = <_RawSyllable>[];

    if (rawWords is List) {
      for (var i = 0; i < rawWords.length; i++) {
        final item = rawWords[i];
        if (item is! Map<String, dynamic>) continue;
        final wText = (item['text'] ??
                item['word'] ??
                item['syllable'] ??
                item['content'] ??
                '')
            .toString();
        if (wText.isEmpty) continue;

        final wStart = _parseJsonTimeValue(
              item['startTimeMs'] ?? item['start_time_ms'] ?? item['beginMs'],
              preferMs: true,
            ) ??
            _parseJsonTimeValue(
              item['startTime'] ??
                  item['start'] ??
                  item['begin'] ??
                  item['time'],
            ) ??
            start;

        var wEnd = _parseJsonTimeValue(
              item['endTimeMs'] ?? item['end_time_ms'] ?? item['endMs'],
              preferMs: true,
            ) ??
            _parseJsonTimeValue(item['endTime'] ?? item['end']);

        if (wEnd == null) {
          final dur = _parseJsonTimeValue(
                item['durationMs'] ?? item['duration_ms'],
                preferMs: true,
              ) ??
              _parseJsonTimeValue(item['duration']);
          if (dur != null && dur > 0) {
            wEnd = wStart + dur;
          }
        }

        final needsSpace = i + 1 < rawWords.length &&
            !wText.endsWith(' ') &&
            !(item['isPartOfWord'] == true);
        rawSyllables.add(
          _RawSyllable(
            needsSpace ? '$wText ' : wText,
            wStart,
            explicitEndTime: wEnd,
          ),
        );
      }
    }

    final isBg = forceBackground ||
        map['isBackground'] == true ||
        map['background'] == true ||
        map['role'] == 'x-bg';
    final voice = (map['voice'] ?? map['agent'] ?? map['singer'])?.toString();

    final textFromField = (map['text'] ?? map['line'] ?? '').toString().trim();
    final cleanText = rawSyllables.isNotEmpty
        ? rawSyllables.map((s) => s.text).join().trim()
        : textFromField;
    if (cleanText.isEmpty) return null;

    var resolvedEnd = end ?? (start + 4.0);
    if (resolvedEnd <= start) resolvedEnd = start + 2.5;

    final builtSyllables = rawSyllables.isNotEmpty
        ? _buildSyllables(rawSyllables, resolvedEnd, isBackground: isBg)
        : null;
    if (builtSyllables != null && builtSyllables.isNotEmpty) {
      final maxSylEnd =
          builtSyllables.map((s) => s.endTime).reduce(math.max);
      if (maxSylEnd > resolvedEnd) resolvedEnd = maxSylEnd;
    }

    final bgList = <LyricLine>[];
    final rawBg = map['backgroundVocals'] ?? map['bg'] ?? map['backgroundLines'];
    if (rawBg is List) {
      for (final bgItem in rawBg) {
        if (bgItem is Map<String, dynamic>) {
          final parsedBg = parseLineMap(bgItem, forceBackground: true);
          if (parsedBg != null) bgList.add(parsedBg);
        }
      }
    }

    return LyricLine(
      timestamp: start,
      endTime: resolvedEnd,
      text: cleanText,
      syllables: builtSyllables,
      isBackground: isBg,
      voice: voice,
      backgroundVocals: bgList,
    );
  }

  final lines = <LyricLine>[];
  for (final item in rawLines) {
    if (item is Map<String, dynamic>) {
      final parsed = parseLineMap(item);
      if (parsed != null) lines.add(parsed);
    }
  }

  lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));

  // Smoothly fill missing line end times using the next line's start time.
  for (var i = 0; i < lines.length; i++) {
    final cur = lines[i];
    if (i + 1 < lines.length && cur.endTime == cur.timestamp + 4.0) {
      final nextStart = lines[i + 1].timestamp;
      if (nextStart > cur.timestamp) {
        lines[i] = LyricLine(
          timestamp: cur.timestamp,
          endTime: math.max(nextStart, cur.effectiveEndTime),
          text: cur.text,
          syllables: cur.syllables,
          isBackground: cur.isBackground,
          voice: cur.voice,
          backgroundVocals: cur.backgroundVocals,
        );
      }
    }
  }

  return lines;
}

/// Resolves offline lyrics for [trackPath] following AuraPlayer's priority:
/// 1. `<track_base>.ttml` (Apple Music timed text XML)
/// 2. `<track_base>.lrc` (synced / enhanced / Apple-style LRC)
/// 3. `<track_base>.txt` (unsynced plain text)
/// 4. Embedded audio tags (`USLT`, Vorbis `LYRICS`, MP4 `©lyr`)
Future<ParsedLyrics> loadLyricsForTrack(String trackPath) async {
  if (trackPath.isEmpty) {
    return const ParsedLyrics();
  }

  final basePath = p.withoutExtension(trackPath);

  final ttmlFile = File('$basePath.ttml');
  if (await ttmlFile.exists()) {
    try {
      final raw = await ttmlFile.readAsString();
      final parsed = parseTtml(raw);
      if (parsed.isNotEmpty) {
        return ParsedLyrics(
          lines: parsed,
          rawText: raw,
          isSynced: true,
          source: 'ttml',
        );
      }
    } catch (_) {}
  }

  final jsonFile = File('$basePath.json');
  if (await jsonFile.exists()) {
    try {
      final raw = await jsonFile.readAsString();
      final parsed = parseJsonLyrics(raw);
      if (parsed.isNotEmpty) {
        return ParsedLyrics(
          lines: parsed,
          rawText: raw,
          isSynced: true,
          source: 'json',
        );
      }
    } catch (_) {}
  }

  final lrcFile = File('$basePath.lrc');
  if (await lrcFile.exists()) {
    try {
      final raw = await lrcFile.readAsString();
      final parsed = parseLrc(raw);
      if (parsed.isNotEmpty) {
        return ParsedLyrics(
          lines: parsed,
          rawText: raw,
          isSynced: true,
          source: 'lrc',
        );
      }
    } catch (_) {}
  }

  final txtFile = File('$basePath.txt');
  if (await txtFile.exists()) {
    try {
      final raw = await txtFile.readAsString();
      final lines = _plainTextLines(raw);
      if (lines.isNotEmpty) {
        return ParsedLyrics(
          lines: lines,
          rawText: raw,
          isSynced: false,
          source: 'txt',
        );
      }
    } catch (_) {}
  }

  // Fallback to embedded metadata lyrics
  try {
    final trackFile = File(trackPath);
    if (await trackFile.exists()) {
      final meta = readMetadata(trackFile, getImage: false);
      final raw = meta.lyrics?.trim() ?? '';
      if (raw.isNotEmpty) {
        if (raw.contains('<tt') && raw.contains('<p')) {
          final ttml = parseTtml(raw);
          if (ttml.isNotEmpty) {
            return ParsedLyrics(
              lines: ttml,
              rawText: raw,
              isSynced: true,
              source: 'embedded',
            );
          }
        }
        if (raw.startsWith('{') || raw.startsWith('[')) {
          final jsonLyrics = parseJsonLyrics(raw);
          if (jsonLyrics.isNotEmpty) {
            return ParsedLyrics(
              lines: jsonLyrics,
              rawText: raw,
              isSynced: true,
              source: 'embedded',
            );
          }
        }
        if (_bracketTimestampPattern.hasMatch(raw)) {
          final synced = parseLrc(raw);
          if (synced.isNotEmpty) {
            return ParsedLyrics(
              lines: synced,
              rawText: raw,
              isSynced: true,
              source: 'embedded',
            );
          }
        }
        final plain = _plainTextLines(raw);
        if (plain.isNotEmpty) {
          return ParsedLyrics(
            lines: plain,
            rawText: raw,
            isSynced: false,
            source: 'embedded',
          );
        }
      }
    }
  } catch (_) {}

  return const ParsedLyrics();
}

List<LyricLine> _plainTextLines(String raw) {
  return raw
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .map(
        (l) => LyricLine(
          timestamp: 0.0,
          endTime: 0.0,
          text: l,
        ),
      )
      .toList();
}
