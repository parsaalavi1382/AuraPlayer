import 'package:auraplayer/core/lyrics/lrc_parser.dart';
import 'package:auraplayer/core/lyrics/stash_lyrics_motion.dart';
import 'package:auraplayer/models/lyric_line.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Enhanced LRC parser (lrc_parser.dart)', () {
    test('parses standard and syllable-timed LRC lines', () {
      const sample = '''
[00:05.00]First line
[00:10.50]<00:10.50>Hello <00:11.20>world
''';
      final lines = parseLrc(sample);
      expect(lines.length, 2);
      expect(lines[0].timestamp, closeTo(5.0, 0.01));
      expect(lines[0].text, 'First line');
      expect(lines[0].syllables, isNull);

      expect(lines[1].timestamp, closeTo(10.5, 0.01));
      expect(lines[1].text, 'Hello world');
      expect(lines[1].syllables, isNotNull);
      expect(lines[1].syllables!.length, 2);
    });

    test(
        'parses trailing end-timestamps, intra-word syllables, voice & [bg:...] markers',
        () {
      const sample = '''
[00:01.00]v1: <00:01.00>beau<00:01.20>ti<00:01.40>ful<00:01.60> <00:01.80>day<00:02.20> [bg:<00:01.90>ooh<00:02.30>]
[00:05.00]Hello [00:05.50]inline [00:06.00]
''';
      final lines = parseLrc(sample);
      expect(lines.length, 2);

      // Intra-word syllables stay joined without extra spaces and respect explicit end times
      expect(lines[0].voice, 'v1');
      expect(lines[0].text, 'beautiful day');
      expect(lines[0].endTime, closeTo(2.20, 0.01));
      expect(lines[0].syllables!.length, 4);
      expect(lines[0].syllables![2].endTime, closeTo(1.60, 0.01));
      expect(lines[0].syllables![3].endTime, closeTo(2.20, 0.01));
      expect(lines[0].backgroundVocals.length, 1);
      expect(lines[0].backgroundVocals.first.text, 'ooh');
      expect(lines[0].backgroundVocals.first.isBackground, isTrue);

      // Inline bracket word timing
      expect(lines[1].text, 'Hello inline');
      expect(lines[1].hasWordTiming, isTrue);
      expect(lines[1].endTime, closeTo(6.00, 0.01));
    });

    test('parses Apple Music TTML timed lyrics with background vocals', () {
      const ttml = '''
<tt><body><div>
  <p begin="00:01.000" end="00:03.500" ttm:agent="v1">
    <span begin="00:01.000" end="00:01.500">Star</span>
    <span begin="00:01.600" end="00:02.400">light</span>
    <span ttm:role="x-bg"><span begin="00:02.500" end="00:03.400">(shine)</span></span>
  </p>
</div></body></tt>
''';
      final lines = parseTtml(ttml);
      expect(lines.length, 1);
      expect(lines.first.voice, 'v1');
      expect(lines.first.text, 'Star light');
      expect(lines.first.syllables!.length, 2);
      expect(lines.first.backgroundVocals.length, 1);
      // Stash TtmlParser strips parens from x-bg spans: "(shine)" -> "shine"
      expect(lines.first.backgroundVocals.first.text, 'shine');
    });

    test('ports Stash CubicSpline, MotionSpring, EmphasisMotion, breaks & layout math 1:1', () {
      // Spline knots match Stash LyricsMotion.kt exactly
      expect(StashLyricsMotion.wordScale.at(0.0), closeTo(0.95, 1e-4));
      expect(StashLyricsMotion.wordScale.at(0.7), closeTo(1.0505, 1e-4));
      expect(StashLyricsMotion.wordScale.at(1.0), closeTo(1.0, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseUpcoming, 0.0), closeTo(-0.2, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseActive, 0.5), closeTo(0.4, 1e-4));
      expect(StashLyricsMotion.gradientFor(StashLyricsMotion.phaseSung, 1.0), closeTo(1.0, 1e-4));

      // Underdamped MotionSpring settles cleanly toward goal
      final spring = MotionSpring(0.95, StashLyricsMotion.scaleFreq, StashLyricsMotion.scaleDamp);
      spring.setGoal(1.0);
      for (var i = 0; i < 180; i++) {
        spring.step(1.0 / 60.0);
      }
      expect(spring.value, closeTo(1.0, 0.01));

      // isEmphasis: >=1000ms LTR true; RTL false (preserves cursive ligatures)
      const longLtr = LyricSyllable(text: 'hold', startTime: 1.0, endTime: 2.2, charStart: 0, charEnd: 4);
      const longRtl = LyricSyllable(text: 'سلام', startTime: 1.0, endTime: 2.2, charStart: 0, charEnd: 4);
      expect(stashIsEmphasis(longLtr), isTrue);
      expect(stashIsEmphasis(longRtl), isFalse);

      // Layout math matches Stash LyricsModeModel.kt
      expect(stashLyricFontSizeSp(393.0), closeTo((393.0 - 48.0) / 14.0, 0.01));
      expect(stashLyricBlurDp(0, 24.0), 0.0);
      expect(stashLyricBlurDp(1, 24.0), 0.0);
      expect(stashLyricBlurDp(2, 24.0), greaterThan(0.0));
      expect(stashLyricBlurDp(3, 24.0), greaterThan(stashLyricBlurDp(2, 24.0)));

      // linesWithBreaks inserts intro break for >=3s intro & keeps >=3s gaps
      final broken = linesWithBreaks(const [
        LyricLine(timestamp: 4.0, endTime: 6.0, text: 'First'),
        LyricLine(timestamp: 6.0, endTime: 10.0, text: ''),
        LyricLine(timestamp: 10.0, endTime: 12.0, text: 'Second'),
      ]);
      expect(broken.length, 4);
      expect(broken.first.text, isEmpty);
      expect(broken[2].text, isEmpty);
    });

    test('parses Spicy Lyrics Syllable JSON format (Stash SpicyLyricsSource.kt)', () {
      const spicyJson = '''
      {
        "Status": 200,
        "Body": {
          "Type": "Syllable",
          "StartTime": 1.0,
          "EndTime": 4.0,
          "Content": [
            {
              "Type": "Vocal",
              "OppositeAligned": true,
              "Lead": {
                "StartTime": 1.0,
                "EndTime": 3.0,
                "Syllables": [
                  {"Text": "beau", "StartTime": 1.0, "EndTime": 1.4, "IsPartOfWord": true},
                  {"Text": "tiful", "StartTime": 1.4, "EndTime": 2.0, "IsPartOfWord": false},
                  {"Text": "sky", "StartTime": 2.1, "EndTime": 3.0, "IsPartOfWord": false}
                ]
              },
              "Background": [
                {
                  "StartTime": 2.5,
                  "EndTime": 3.6,
                  "Syllables": [
                    {"Text": "yeah", "StartTime": 2.5, "EndTime": 3.6, "IsPartOfWord": false}
                  ]
                }
              ]
            }
          ]
        }
      }
      ''';
      final lines = parseJsonLyrics(spicyJson);
      expect(lines.length, 1);
      expect(lines.first.oppositeAligned, isTrue);
      expect(lines.first.text, 'beautiful sky');
      expect(lines.first.syllables!.length, 3);
      expect(lines.first.syllables![0].partOfWord, isTrue);
      expect(lines.first.syllables![1].partOfWord, isFalse);
      expect(lines.first.effectiveEndTime, closeTo(3.6, 0.01));
      expect(lines.first.backgroundVocals.length, 1);
      expect(lines.first.backgroundVocals.first.text, 'yeah');
    });

    test(
      'parses TTML nested word <span> inside ttm:role="x-bg" and numeric XML entities',
      () {
        const ttml = '''
<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body>
    <div>
      <p begin="00:01.000" end="00:05.000" ttm:agent="v1">
        <span begin="00:01.000" end="00:01.600">I&#8217;m</span>
        <span begin="00:01.600" end="00:02.400">here</span>
        <span ttm:role="x-bg">
          <span begin="00:02.500" end="00:03.100">(ooh</span>
          <span begin="00:03.100" end="00:03.800">yeah</span>
          <span begin="00:03.800" end="00:04.500">baby)</span>
        </span>
      </p>
      <p begin="00:05.200" end="00:08.000" ttm:agent="v2">
        <span begin="00:05.200" end="00:06.000">Don&#x2019;t</span>
        <span begin="00:06.000" end="00:07.000">stop&#x27;s</span>
        <span begin="00:07.000" end="00:07.800">A&amp;B</span>
      </p>
    </div>
  </body>
</tt>
''';
        final lines = parseTtml(ttml);
        expect(lines.length, 2);

        // First line: lead must NOT contain leaked background words, and
        // decimal entity &#8217; must decode cleanly to right single quote.
        expect(lines[0].text, 'I\u2019m here');
        expect(lines[0].syllables!.map((s) => s.text).toList(), [
          'I\u2019m',
          'here',
        ]);
        expect(lines[0].backgroundVocals.length, 1);
        expect(lines[0].backgroundVocals.first.text, 'ooh yeah baby');
        expect(
          lines[0].backgroundVocals.first.syllables!.map((s) => s.text).toList(),
          ['ooh', 'yeah', 'baby'],
        );

        // Second line: hex entities &#x2019; / &#x27; and &amp; decode cleanly.
        expect(lines[1].text, "Don\u2019t stop's A&B");
      },
    );
  });

}
