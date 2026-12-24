import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timelyr/models/song.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/kpoe_remote_service.dart';
import 'package:timelyr/services/local_isrc_reader.dart';
import 'package:timelyr/services/word_sync_providers.dart';
import 'package:timelyr/utils/ttml_miss_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WordSyncProviders.hasWordTags', () {
    test('returns true for Enhanced LRC with line and word tags', () {
      const elrc = '[00:01.00]<00:01.00>Hello <00:01.50>world';
      expect(WordSyncProviders.hasWordTags(elrc), isTrue);
    });

    test('returns false for plain LRC, word tags alone, or plain text', () {
      expect(WordSyncProviders.hasWordTags('[00:01.00]Hello world'), isFalse);
      expect(
        WordSyncProviders.hasWordTags('<00:01.00>Hello <00:01.50>world'),
        isFalse,
      );
      expect(WordSyncProviders.hasWordTags('Hello world'), isFalse);
    });
  });

  group('WordSyncProviders.kpoeJsonToElrc', () {
    test('converts word/syllable payload with background vocals', () {
      final json = {
        'type': 'syllable',
        'lyrics': [
          {
            'time': 1000,
            'syllabus': [
              {'time': 1000, 'text': 'Hel', 'isBackground': false},
              {'time': 1250, 'text': 'lo ', 'isBackground': false},
              {'time': 1500, 'text': 'world', 'isBackground': false},
              {'time': 1800, 'text': 'ooh ', 'isBackground': true},
              {'time': 2100, 'text': 'yeah', 'isBackground': true},
            ],
          },
          {'time': 4000, 'text': 'Plain line'},
        ],
      };

      final elrc = WordSyncProviders.kpoeJsonToElrc(json);
      expect(elrc, isNotNull);
      expect(
        elrc,
        '[00:01.00]<00:01.00>Hel<00:01.25>lo <00:01.50>world\n'
        '[bg:<00:01.80>ooh <00:02.10>yeah]\n'
        '[00:04.00]Plain line',
      );
    });

    test('returns null for line-only or invalid payloads', () {
      expect(
        WordSyncProviders.kpoeJsonToElrc({
          'type': 'line',
          'lyrics': [
            {'time': 1000, 'text': 'Hello'},
          ],
        }),
        isNull,
      );
      expect(WordSyncProviders.kpoeJsonToElrc(null), isNull);
      expect(WordSyncProviders.kpoeJsonToElrc({'type': 'word'}), isNull);
      expect(
        WordSyncProviders.kpoeJsonToElrc({'type': 'word', 'lyrics': []}),
        isNull,
      );
    });
  });

  group('WordSyncProviders.elrcToTtml', () {
    test('preserves syllables and word spaces on round-trip', () {
      const elrc =
          '[00:01.00]<00:01.00>Hel<00:01.25>lo <00:01.50>world\n'
          '[00:04.00]<00:04.00>Good<00:04.30>bye <00:04.60>friend<00:05.20>';

      final ttml = WordSyncProviders.elrcToTtml(
        elrc,
        title: 'Test Song',
        artist: 'Test Artist',
      );

      expect(ttml, isNotEmpty);
      expect(FileService.hasTtmlTiming(ttml), isTrue);
      expect(FileService.isTtmlTimingCompatible(ttml, 120), isTrue);
      expect(WordSyncProviders.ttmlIsWordLevel(ttml), isTrue);

      expect(
        KpoeRemoteService.convertTtmlToLrc(ttml),
        '[00:01.00]Hello world\n[00:04.00]Goodbye friend',
      );

      final normalized = KpoeRemoteService.agregarEspacioEntreSpans(
        KpoeRemoteService.normalizeTtml(ttml),
      );
      expect(
        KpoeRemoteService.convertTtmlToLrc(normalized),
        '[00:01.00]Hello world\n[00:04.00]Goodbye friend',
      );
    });

    test('handles Musixmatch spacing and space-only separators', () {
      const elrc =
          '[00:01.00]<00:01.00> Hello <00:01.50> world\n'
          '[00:03.00]<00:03.00>be<00:03.20>fore<00:03.40> <00:03.50>dawn';

      final ttml = WordSyncProviders.elrcToTtml(elrc);
      expect(
        KpoeRemoteService.convertTtmlToLrc(ttml),
        '[00:01.00]Hello world\n[00:03.00]before dawn',
      );
    });

    test('handles background vocals with valid TTML metadata', () {
      const elrc =
          '[00:10.00]<00:10.00>Hello <00:11.00>world\n'
          '[bg:<00:11.50>ooh <00:12.00>yeah]\n'
          '[00:14.00]<00:14.00>Next <00:15.00>line';

      final ttml = WordSyncProviders.elrcToTtml(elrc);
      expect(ttml, contains('xmlns:ttm="http://www.w3.org/ns/ttml#metadata"'));
      expect(ttml, contains('ttm:role="x-bg"'));
      expect(FileService.hasTtmlTiming(ttml), isTrue);
      expect(FileService.isTtmlTimingCompatible(ttml, 60), isTrue);
      expect(
        KpoeRemoteService.convertTtmlToLrc(ttml),
        '[00:10.00]Hello world\n[00:11.50]ooh yeah\n[00:14.00]Next line',
      );
    });

    test('escapes XML special characters in lyrics and metadata', () {
      const elrc = '[00:01.00]<00:01.00>A&B <00:02.00>"hi" <00:03.00>it\'s';

      final ttml = WordSyncProviders.elrcToTtml(
        elrc,
        title: 'Rock & Roll',
        artist: 'A "B" C',
      );
      expect(ttml, contains('Rock &amp; Roll'));
      expect(ttml, contains('A &quot;B&quot; C'));
      expect(ttml, contains('A&amp;B'));
      expect(ttml, contains('&quot;hi&quot;'));
      expect(ttml, contains('it&apos;s'));
      expect(
        KpoeRemoteService.convertTtmlToLrc(ttml),
        '[00:01.00]A&B "hi" it\'s',
      );
    });

    test('handles lines without word tags gracefully', () {
      const elrc =
          '[00:01.00]Line without tags\n'
          '[00:04.00]<00:04.00>With <00:04.50>tags';

      final ttml = WordSyncProviders.elrcToTtml(elrc);
      expect(ttml, isNotEmpty);
      expect(FileService.hasTtmlTiming(ttml), isTrue);
      expect(KpoeRemoteService.hasParagraphWithoutAnySpan(ttml), isFalse);
      expect(
        KpoeRemoteService.convertTtmlToLrc(ttml),
        '[00:01.00]Line without tags\n[00:04.00]With tags',
      );
    });

    test('returns empty string for empty or untimed input', () {
      expect(WordSyncProviders.elrcToTtml(''), isEmpty);
      expect(WordSyncProviders.elrcToTtml('[ar:Artist]\nPlain text'), isEmpty);
    });
  });

  group('WordSyncProviders.ttmlIsWordLevel', () {
    test('detects word-level vs line-level or empty TTML', () {
      const wordTtml =
          '<tt><body><div><p begin="00:01.00" end="00:03.00">'
          '<span begin="00:01.00" end="00:02.00">Hi</span> '
          '<span begin="00:02.00" end="00:03.00">there</span>'
          '</p></div></body></tt>';
      const lineTtml =
          '<tt><body><div><p begin="00:01.00" end="00:03.00">'
          'Hi there</p></div></body></tt>';
      const untimedSpanTtml =
          '<tt><body><div><p begin="00:01.00" end="00:03.00">'
          '<span>Hi there</span></p></div></body></tt>';

      expect(WordSyncProviders.ttmlIsWordLevel(wordTtml), isTrue);
      expect(WordSyncProviders.ttmlIsWordLevel(lineTtml), isFalse);
      expect(WordSyncProviders.ttmlIsWordLevel(untimedSpanTtml), isFalse);
      expect(WordSyncProviders.ttmlIsWordLevel(''), isFalse);
    });
  });

  group('KpoeRemoteService.extractIsrc', () {
    test('QQ Music v1 payload without genuine ISRC does not match local ISRC', () {
      const payload =
          '{"processingTime":{"selectedSongMetadata":{"title":"Till I Collapse","artist":"Eminem"}}}';
      expect(KpoeRemoteService.extractIsrc(payload), '');
      expect(
        LocalIsrcReader.matches('USIR10211066', ''),
        isFalse,
      );
    });

    test('extracts v1 selectedSongMetadata.songISRC', () {
      const payload =
          '{"processingTime":{"selectedSongMetadata":{"songISRC":"GBAYE9200070"}}}';
      expect(KpoeRemoteService.extractIsrc(payload), 'GBAYE9200070');
    });

    test('extracts v2 metadata.sourceUrl /s/{isrc} path', () {
      const payload =
          '{"metadata":{"sourceUrl":"https://lrc.red/s/GBAYE9200070"}}';
      expect(KpoeRemoteService.extractIsrc(payload), 'GBAYE9200070');
    });

    test('extracts ISRC from page/url values and normalizes', () {
      final decoded = {
        'metadata': {
          'page': '/s/us-rc1-76-07839.ttml',
        },
      };
      expect(KpoeRemoteService.extractIsrcFromJson(decoded), 'USRC17607839');
    });

    test('extracts case-insensitive known keys inside lists', () {
      final decoded = {
        'results': [
          {'trackisrc': 'gbaye9200070'},
        ],
      };
      expect(KpoeRemoteService.extractIsrcFromJson(decoded), 'GBAYE9200070');
    });

    test('returns empty for raw TTML, invalid or ISRC-less input', () {
      expect(
        KpoeRemoteService.extractIsrc(
          '<tt xmlns="http://www.w3.org/ns/ttml"></tt>',
        ),
        '',
      );
      expect(KpoeRemoteService.extractIsrc(''), '');
      expect(KpoeRemoteService.extractIsrc('not json'), '');
      expect(KpoeRemoteService.extractIsrcFromJson(null), '');
      expect(KpoeRemoteService.extractIsrcFromJson({'lyrics': []}), '');
    });

    test('WordSyncResult defaults isrc to empty and keeps a given ISRC', () {
      const fallback = WordSyncResult(
        source: 'LyricsPlus',
        format: WordSyncFormat.elrc,
        content: 'x',
      );
      const known = WordSyncResult(
        source: 'LyricsPlus',
        format: WordSyncFormat.elrc,
        content: 'x',
        isrc: 'GBAYE9200070',
      );
      expect(fallback.isrc, '');
      expect(known.isrc, 'GBAYE9200070');
    });
  });

  group('FileService.saveTTMLForSongResult', () {
    late Directory tempDir;
    late String songPath;
    late Song song;
    late String ttmlPath;
    late String lrcPath;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('timelyr_auto_ttml_');
      songPath = '${tempDir.path}/track.mp3';
      await File(songPath).writeAsString('');
      song = Song(
        path: songPath,
        title: 'Track',
        artist: 'Artist',
        album: 'Album',
        durationSeconds: 120,
      );
      ttmlPath = '${tempDir.path}/track.ttml';
      lrcPath = '${tempDir.path}/track.lrc';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('fails closed with isrcUnverified when local audio has no ISRC', () async {
      final res = await FileService.saveTTMLForSongResult(
        songPath,
        song,
        ignoreMissCache: true,
      );

      expect(res.saved, isFalse);
      expect(res.failure, TtmlSaveFailure.isrcUnverified);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(await File(lrcPath).exists(), isFalse);
    });
  });

  group('FileService.saveManualTtml', () {
    late Directory tempDir;
    late Song song;
    late String ttmlPath;
    late String lrcPath;

    const validRawTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <head>
    <metadata>
      <title>Track</title>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="00:01.00" end="00:03.00"><span begin="00:01.00" end="00:02.00">Hello</span> <span begin="00:02.00" end="00:03.00">world</span></p>
    </div>
  </body>
</tt>
''';

    const untimedTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <head><metadata><title>Untimed</title></metadata></head>
  <body><div><p begin="00:00.00" end="00:00.00">Hello world without real timing</p></div></body>
</tt>
''';

    const mismatchTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <head><metadata><title>Too Long</title></metadata></head>
  <body><div><p begin="05:00.00" end="05:05.00"><span begin="05:00.00" end="05:05.00">Late line</span></p></div></body>
</tt>
''';

    const validElrc =
        '[00:01.00]<00:01.00>Hel<00:01.20>lo <00:01.50>world\n'
        '[00:04.00]<00:04.00>See <00:04.50>you';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('timelyr_manual_ttml_');
      final songPath = '${tempDir.path}/track.mp3';
      await File(songPath).writeAsString('');
      song = Song(
        path: songPath,
        title: 'Track',
        artist: 'Artist',
        album: 'Album',
        durationSeconds: 120,
      );
      ttmlPath = '${tempDir.path}/track.ttml';
      lrcPath = '${tempDir.path}/track.lrc';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns permissionDenied and writes nothing when denied', () async {
      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
        ),
        permissionCheck: () async => false,
      );

      expect(res.saved, isFalse);
      expect(res.failure, TtmlSaveFailure.permissionDenied);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('rejects untimed TTML and writes nothing', () async {
      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'BetterLyrics',
          format: WordSyncFormat.ttml,
          content: untimedTtml,
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isFalse);
      expect(res.failure, TtmlSaveFailure.untimed);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('rejects incompatible duration TTML and writes nothing', () async {
      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: mismatchTtml,
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isFalse);
      expect(res.failure, TtmlSaveFailure.timingMismatch);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('rejects a known mismatched result ISRC and writes nothing', () async {
      await File(
        song.path,
      ).writeAsBytes(_id3TagV23WithIsrc('USRC17607839'));

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
          isrc: 'GBAYE9200070',
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isFalse);
      expect(res.failure, TtmlSaveFailure.isrcMismatch);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('accepts a matching normalized result ISRC', () async {
      await File(
        song.path,
      ).writeAsBytes(_id3TagV23WithIsrc('USRC17607839'));

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
          isrc: 'us-rc1-76-07839',
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isTrue);
      expect(res.failure, isNull);
      expect(await File(ttmlPath).exists(), isTrue);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('allows an unknown result ISRC when local ISRC is known', () async {
      await File(
        song.path,
      ).writeAsBytes(_id3TagV23WithIsrc('USRC17607839'));

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isTrue);
      expect(res.failure, isNull);
      expect(await File(ttmlPath).exists(), isTrue);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('saves raw TTML, clears miss cache, and never writes .lrc', () async {
      await TtmlMissCache.recordMiss(song.path);
      expect(await TtmlMissCache.isMiss(song.path), isTrue);

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isTrue);
      expect(await File(ttmlPath).exists(), isTrue);
      expect(await File(lrcPath).exists(), isFalse);
      expect(await TtmlMissCache.isMiss(song.path), isFalse);
    });

    test('converts ELRC to TTML, writes .ttml, and never writes .lrc', () async {
      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'LyricsPlus',
          format: WordSyncFormat.elrc,
          content: validElrc,
        ),
        permissionCheck: () async => true,
      );

      expect(res.saved, isTrue);
      expect(await File(ttmlPath).exists(), isTrue);
      expect(await File(lrcPath).exists(), isFalse);
      final saved = await File(ttmlPath).readAsString();
      expect(saved, contains('<tt'));
      expect(
        KpoeRemoteService.convertTtmlToLrc(saved),
        '[00:01.00]Hello world\n[00:04.00]See you',
      );
    });

    test('respects overwrite: false by preserving existing .ttml', () async {
      const existingContent = 'EXISTING_TTML_CONTENT';
      await File(ttmlPath).writeAsString(existingContent);

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
        ),
        overwrite: false,
        permissionCheck: () async => true,
      );

      expect(res.saved, isFalse);
      expect(await File(ttmlPath).readAsString(), existingContent);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('respects overwrite: true by replacing existing .ttml', () async {
      await File(ttmlPath).writeAsString('OLD_TTML_CONTENT');

      final res = await FileService.saveManualTtml(
        song.path,
        song,
        const WordSyncResult(
          source: 'lrc.red',
          format: WordSyncFormat.ttml,
          content: validRawTtml,
        ),
        overwrite: true,
        permissionCheck: () async => true,
      );

      expect(res.saved, isTrue);
      final saved = await File(ttmlPath).readAsString();
      expect(saved, contains('<tt'));
      expect(saved, isNot('OLD_TTML_CONTENT'));
      expect(await File(lrcPath).exists(), isFalse);
    });
  });
}

List<int> _asciiBytes(String value) => value.codeUnits;

List<int> _synchsafeBytes(int value) => <int>[
  (value >> 21) & 0x7f,
  (value >> 14) & 0x7f,
  (value >> 7) & 0x7f,
  value & 0x7f,
];

List<int> _uint32beBytes(int value) => <int>[
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

List<int> _id3TagV23WithIsrc(String isrc) {
  final payload = <int>[0x00, ..._asciiBytes(isrc), 0x00];
  final frame = <int>[
    ..._asciiBytes('TSRC'),
    ..._uint32beBytes(payload.length),
    0,
    0,
    ...payload,
  ];
  return <int>[
    ..._asciiBytes('ID3'),
    3,
    0,
    0,
    ..._synchsafeBytes(frame.length),
    ...frame,
  ];
}
