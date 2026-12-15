part of 'lrc_parser.dart';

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
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
          return m.group(0)!;
        })
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
          return m.group(0)!;
        })
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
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

    // Extract balanced `<span ... ttm:role="x-bg" ...>...</span>` blocks
    // using depth-aware tag matching so nested word `<span>` elements inside
    // background vocals never truncate at the first inner `</span>`.
    final bgOpenPattern = RegExp(
      r'<span\b([^>]*ttm:role\s*=\s*"x-bg"[^>]*)>',
      dotAll: true,
      caseSensitive: false,
    );
    final anySpanTagPattern = RegExp(
      r'<(/?)span\b([^>]*)>',
      dotAll: true,
      caseSensitive: false,
    );

    final bgMatchesList = <({int start, int end, String attrs, String inner})>[];
    var searchFrom = 0;
    while (searchFrom < pBody.length) {
      final openMatch = bgOpenPattern.firstMatch(pBody.substring(searchFrom));
      if (openMatch == null) break;
      final openStart = searchFrom + openMatch.start;
      final openEnd = searchFrom + openMatch.end;
      final attrsRaw = openMatch.group(1) ?? '';

      var depth = 1;
      var closeStart = -1;
      var closeEnd = -1;
      for (final tag in anySpanTagPattern.allMatches(pBody, openEnd)) {
        final isClosing = tag.group(1) == '/';
        final tagAttrs = tag.group(2) ?? '';
        final isSelfClosing = !isClosing && tagAttrs.trimRight().endsWith('/');
        if (isSelfClosing) continue;
        if (isClosing) {
          depth--;
          if (depth == 0) {
            closeStart = tag.start;
            closeEnd = tag.end;
            break;
          }
        } else {
          depth++;
        }
      }

      if (closeStart < 0) break;
      bgMatchesList.add((
        start: openStart,
        end: closeEnd,
        attrs: attrsRaw,
        inner: pBody.substring(openEnd, closeStart),
      ));
      searchFrom = closeEnd;
    }

    final bodyWithoutBgBuf = StringBuffer();
    var bodyCursor = 0;
    for (final bgMatch in bgMatchesList) {
      bodyWithoutBgBuf.write(pBody.substring(bodyCursor, bgMatch.start));
      bodyCursor = bgMatch.end;

      final bgAttrs = parseAttrs(bgMatch.attrs);
      final inner = bgMatch.inner;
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
    }
    bodyWithoutBgBuf.write(pBody.substring(bodyCursor));
    final bodyWithoutBg = bodyWithoutBgBuf.toString();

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

