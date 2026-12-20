import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/utils/lyrics_utils.dart';

void main() {
  group('cleanLyricsForDisplay', () {
    test('drops line and word timestamps plus metadata tags', () {
      const raw = '''
[ar:Artist]
[ti:Song]
[00:01.00]Hello <00:01.50>world
<00:02.00>Next line
''';

      expect(cleanLyricsForDisplay(raw), 'Hello world\nNext line');
    });

    test('formats background vocal lines', () {
      const raw = '''
[00:01.00]Main line
[bg:Background vocal]
''';

      expect(cleanLyricsForDisplay(raw), 'Main line\n   (Background vocal)');
    });

    test('keeps plain text and trims blank edges', () {
      expect(cleanLyricsForDisplay('\n  Just lyrics  \n'), 'Just lyrics');
    });
  });

  group('hasWordTags', () {
    test('true for line timestamp plus word tag', () {
      const enhanced = '[00:12.34]<00:12.34>Hello <00:12.80>world';
      expect(hasWordTags(enhanced), isTrue);
    });

    test('false for plain LRC and plain text', () {
      expect(hasWordTags('[00:12.34]Hello world'), isFalse);
      expect(hasWordTags('Just plain lyrics'), isFalse);
    });
  });

  group('cleanTrackTitle', () {
    test('removes featured artists and remaster suffixes', () {
      expect(cleanTrackTitle('Song (feat. Someone)'), 'Song');
      expect(cleanTrackTitle('Song [Remastered 2011]'), 'Song');
      expect(cleanTrackTitle('Song - Remastered 2011'), 'Song');
      expect(cleanTrackTitle('Song ft. Guest'), 'Song');
    });

    test('keeps plain titles and falls back when empty', () {
      expect(cleanTrackTitle('  Plain Title  '), 'Plain Title');
      expect(cleanTrackTitle('(feat. Someone)'), '(feat. Someone)');
    });
  });

  group('searchArtist', () {
    test('returns first credited artist without feat parts', () {
      expect(searchArtist('A / B'), 'A');
      expect(searchArtist('A feat. B'), 'A');
      expect(searchArtist('Simon & Garfunkel'), 'Simon & Garfunkel');
      expect(searchArtist('  Artist  '), 'Artist');
    });
  });
}
