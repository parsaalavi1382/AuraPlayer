part of '../lrc_parser.dart';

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

