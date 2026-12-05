import 'package:auraplayer/core/artist_splitter.dart';
import 'package:auraplayer/models/player_state_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Multi-artist splitter (artist_splitter.dart)', () {
    test('splits delimited strings and preserves word boundaries', () {
      final result = splitArtists(
        'Daft Punk & Pharrell Williams feat. Nile Rodgers, Soft Cell',
        kDefaultArtistSeparators,
      );
      expect(result, [
        'Daft Punk',
        'Pharrell Williams',
        'Nile Rodgers',
        'Soft Cell',
      ]);
    });

    test('splits multi-value tag lists and strips trailing semicolons', () {
      final result = splitArtists(
        ['Travis Scott', 'Future; 2 Chainz;', 'travis scott'],
        kDefaultArtistSeparators,
      );
      expect(result, ['Travis Scott', 'Future', '2 Chainz']);
    });

    test('falls back to Unknown Artist on null or empty input', () {
      expect(splitArtists(null, kDefaultArtistSeparators), ['Unknown Artist']);
      expect(splitArtists('   ', kDefaultArtistSeparators), ['Unknown Artist']);
    });
  });

}
