import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import '../../models/lyric_line.dart';
import 'lyrics_storage_service.dart';

part 'ttml_lyrics_parser.dart';
part 'json_lyrics_parser.dart';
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

/// Resolves offline lyrics for [trackPath].
///
/// If [preferredSource] is an explicit format (`'ttml'`, `'json'`, `'lrc'`,
/// `'txt'`, or `'embedded'`) and that source exists with non-empty content, it
/// is loaded first. Otherwise falls back to AuraPlayer's default priority
/// (checking both primary sidecar next to the audio file and app-managed
/// fallback storage for each extension):
/// 1. `<track_base>.ttml` (Apple Music timed text XML)
/// 2. `<track_base>.json` (Spicy / JSON synced lyrics)
/// 3. `<track_base>.lrc` (synced / enhanced / Apple-style LRC)
/// 4. `<track_base>.txt` (unsynced plain text)
/// 5. Embedded audio tags (`USLT`, Vorbis `LYRICS`, MP4 `©lyr`)
Future<ParsedLyrics> loadLyricsForTrack(
  String trackPath, {
  String? preferredSource,
}) async {
  if (trackPath.isEmpty) {
    return const ParsedLyrics();
  }

  final preferredFormat =
      (preferredSource != null && preferredSource != 'auto')
          ? LyricsFormat.fromSource(preferredSource)
          : null;

  if (preferredFormat != null) {
    final preferred = await _tryLoadLyricsFormat(trackPath, preferredFormat);
    if (preferred != null && preferred.isNotEmpty) {
      return preferred;
    }
  }

  for (final format in LyricsFormat.values) {
    if (format == preferredFormat) continue;
    final loaded = await _tryLoadLyricsFormat(trackPath, format);
    if (loaded != null && loaded.isNotEmpty) {
      return loaded;
    }
  }

  return const ParsedLyrics();
}

Future<ParsedLyrics?> _tryLoadLyricsFormat(
  String trackPath,
  LyricsFormat format,
) async {
  switch (format) {
    case LyricsFormat.ttml:
      final raw =
          await LyricsStorageService.readSidecarRaw(trackPath, LyricsFormat.ttml);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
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
      return null;

    case LyricsFormat.json:
      final raw =
          await LyricsStorageService.readSidecarRaw(trackPath, LyricsFormat.json);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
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
      return null;

    case LyricsFormat.lrc:
      final raw =
          await LyricsStorageService.readSidecarRaw(trackPath, LyricsFormat.lrc);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final parsed = parseLrc(raw);
          if (parsed.isNotEmpty) {
            return ParsedLyrics(
              lines: parsed,
              rawText: raw,
              isSynced: true,
              source: 'lrc',
            );
          }
          final plainLrc = _plainTextLines(raw);
          if (plainLrc.isNotEmpty) {
            return ParsedLyrics(
              lines: plainLrc,
              rawText: raw,
              isSynced: false,
              source: 'lrc',
            );
          }
        } catch (_) {}
      }
      return null;

    case LyricsFormat.txt:
      final raw =
          await LyricsStorageService.readSidecarRaw(trackPath, LyricsFormat.txt);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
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
      return null;

    case LyricsFormat.embedded:
      try {
        final trackFile = File(trackPath);
        if (await trackFile.exists() && await trackFile.length() >= 128) {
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
      return null;
  }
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
