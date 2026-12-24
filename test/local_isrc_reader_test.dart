import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/services/local_isrc_reader.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_isrc_reader_');
  });

  tearDown(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {
      // Best-effort cleanup; tests should not fail on temp cleanup.
    }
  });

  Future<File> writeFixture(String name, List<int> bytes) async {
    final file = File('${tempDir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  group('normalize', () {
    test('normalizes valid uppercase, lowercase, and hyphenated ISRCs', () {
      expect(LocalIsrcReader.normalize('USRC17607839'), 'USRC17607839');
      expect(LocalIsrcReader.normalize('usrc17607839'), 'USRC17607839');
      expect(LocalIsrcReader.normalize('us-rc1-76-07839'), 'USRC17607839');
      expect(LocalIsrcReader.normalize('  usrc1 7607839 '), 'USRC17607839');
    });

    test('returns an empty string for invalid ISRCs', () {
      expect(LocalIsrcReader.normalize(''), '');
      expect(LocalIsrcReader.normalize('USRC1760783'), '');
      expect(LocalIsrcReader.normalize('USRC176078390'), '');
      expect(LocalIsrcReader.normalize('U1RC17607839'), '');
      expect(LocalIsrcReader.normalize('USRC1760783A'), '');
      expect(LocalIsrcReader.normalize('not an isrc'), '');
    });
  });

  group('isMismatch', () {
    test('is false when either ISRC is empty or invalid', () {
      expect(LocalIsrcReader.isMismatch('', ''), isFalse);
      expect(LocalIsrcReader.isMismatch('USRC17607839', ''), isFalse);
      expect(LocalIsrcReader.isMismatch('', 'USRC17607839'), isFalse);
      expect(
        LocalIsrcReader.isMismatch('not-an-isrc', 'USRC17607839'),
        isFalse,
      );
      expect(
        LocalIsrcReader.isMismatch('USRC17607839', 'not-an-isrc'),
        isFalse,
      );
    });

    test('is false for matching ISRCs after normalization', () {
      expect(
        LocalIsrcReader.isMismatch('USRC17607839', 'USRC17607839'),
        isFalse,
      );
      expect(
        LocalIsrcReader.isMismatch('us-rc1-76-07839', '  USRC17607839 '),
        isFalse,
      );
    });

    test('is true for differing normalized ISRCs', () {
      expect(
        LocalIsrcReader.isMismatch('USRC17607839', 'GBAYE9200070'),
        isTrue,
      );
      expect(
        LocalIsrcReader.isMismatch('us-rc1-76-07839', 'gbaye9200070'),
        isTrue,
      );
    });
  });

  group('matches', () {
    test('is true for normalized equal valid ISRCs', () {
      expect(
        LocalIsrcReader.matches('USRC17607839', 'USRC17607839'),
        isTrue,
      );
      expect(
        LocalIsrcReader.matches('us-rc1-76-07839', '  USRC17607839 '),
        isTrue,
      );
    });

    test('is false when either ISRC is empty or invalid', () {
      expect(LocalIsrcReader.matches('', ''), isFalse);
      expect(LocalIsrcReader.matches('USRC17607839', ''), isFalse);
      expect(LocalIsrcReader.matches('', 'USRC17607839'), isFalse);
      expect(
        LocalIsrcReader.matches('not-an-isrc', 'USRC17607839'),
        isFalse,
      );
      expect(
        LocalIsrcReader.matches('USRC17607839', 'not-an-isrc'),
        isFalse,
      );
      expect(
        LocalIsrcReader.matches('not-an-isrc', 'not-an-isrc'),
        isFalse,
      );
    });

    test('is false for differing valid ISRCs', () {
      expect(
        LocalIsrcReader.matches('USRC17607839', 'GBAYE9200070'),
        isFalse,
      );
      expect(
        LocalIsrcReader.matches('us-rc1-76-07839', 'gbaye9200070'),
        isFalse,
      );
    });
  });

  group('ID3v2', () {
    test('reads TSRC from an ID3v2.3 tag and skips other frames', () async {
      final artwork = _id3FrameV23('APIC', List<int>.filled(300, 0x7f));
      final title = _id3FrameV23('TIT2', <int>[0x00, ...asciiBytes('Creep')]);
      final isrc = _id3FrameV23('TSRC', <int>[
        0x00,
        ...asciiBytes('USRC17607839'),
        0x00,
      ]);
      final file = await writeFixture(
        'tag-v23.mp3',
        _id3Tag(major: 3, body: <int>[...title, ...artwork, ...isrc]),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });

    test('reads TRC from an ID3v2.2 tag with UTF-16 text', () async {
      final payload = <int>[0x01, 0xff, 0xfe, ...utf16LeBytes('USRC17607839')];
      final file = await writeFixture(
        'tag-v22.mp3',
        _id3Tag(major: 2, body: _id3FrameV22('TRC', payload)),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });

    test('reads TSRC from an ID3v2.4 tag with extended header', () async {
      // A payload over 127 bytes exercises multi-byte synchsafe sizes.
      final payload = <int>[
        0x03,
        ...List<int>.filled(200, 0x20),
        ...utf8.encode('USRC17607839'),
      ];
      final file = await writeFixture(
        'tag-v24.mp3',
        _id3Tag(
          major: 4,
          flags: 0x40,
          body: <int>[
            0x00,
            0x00,
            0x00,
            0x06,
            0x01,
            0x00,
            ..._id3FrameV24('TSRC', payload),
          ],
        ),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });
  });

  group('FLAC', () {
    test('reads ISRC from a VORBIS_COMMENT block', () async {
      final file = await writeFixture('track.flac', <int>[
        ...asciiBytes('fLaC'),
        ..._flacBlock(0, List<int>.filled(34, 0)),
        ..._flacBlock(
          4,
          _vorbisComments(<String>['ARTIST=Radiohead', 'ISRC=USRC17607839']),
          last: true,
        ),
      ]);

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });

    test('returns an empty string when FLAC comments lack ISRC', () async {
      final file = await writeFixture('track-no-isrc.flac', <int>[
        ...asciiBytes('fLaC'),
        ..._flacBlock(
          4,
          _vorbisComments(<String>['ARTIST=Radiohead']),
          last: true,
        ),
      ]);

      expect(await LocalIsrcReader.read(file.path), '');
    });
  });

  group('OGG', () {
    test('reads ISRC from a Vorbis comment packet with continuation', () async {
      final comments = _vorbisComments(<String>[
        'COMMENT=${List<String>.filled(300, 'x').join()}',
        'ISRC=USRC17607839',
      ]);
      final file = await writeFixture(
        'track.ogg',
        _oggPage(<List<int>>[
          <int>[0x01, ...asciiBytes('vorbis')],
          <int>[0x03, ...asciiBytes('vorbis'), ...comments],
        ]),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });

    test('reads ISRC from an Opus comment packet', () async {
      final comments = _vorbisComments(<String>['ISRC=USRC17607839']);
      final file = await writeFixture(
        'track.opus',
        _oggPage(<List<int>>[
          <int>[...asciiBytes('OpusHead')],
          <int>[...asciiBytes('OpusTags'), ...comments],
        ]),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });
  });

  group('MP4/M4A', () {
    test('reads ISRC from a freeform ilst ----:name atom', () async {
      final file = await writeFixture(
        'track.m4a',
        _mp4File(
          _mp4Box('----', <int>[
            ..._mp4Box('mean', <int>[
              0,
              0,
              0,
              0,
              ...utf8.encode('com.apple.iTunes'),
            ]),
            ..._mp4Box('name', <int>[0, 0, 0, 0, ...utf8.encode('ISRC')]),
            ..._mp4Box('data', <int>[
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              ...utf8.encode('USRC17607839'),
              0,
            ]),
          ]),
        ),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });

    test('reads ISRC from a direct ©isr ilst atom', () async {
      final file = await writeFixture(
        'track-direct.m4a',
        _mp4File(
          _mp4BoxBytes(
            <int>[0xa9, 0x69, 0x73, 0x72],
            _mp4Box('data', <int>[
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              ...utf8.encode('USRC17607839'),
            ]),
          ),
        ),
      );

      expect(await LocalIsrcReader.read(file.path), 'USRC17607839');
    });
  });

  group('robustness', () {
    test('returns an empty string for missing and malformed files', () async {
      final missing = '${tempDir.path}/missing.mp3';
      expect(await LocalIsrcReader.read(missing), '');

      final malformed = await writeFixture('malformed.bin', <int>[
        0x00,
        0x01,
        0x02,
        0x03,
        0x04,
        0x05,
        0x06,
        0x07,
      ]);
      expect(await LocalIsrcReader.read(malformed.path), '');

      final truncatedId3 = await writeFixture('truncated.mp3', <int>[
        ...asciiBytes('ID3'),
        0x04,
        0x00,
        0x00,
        0x7f,
        0x7f,
        0x7f,
        0x7f,
      ]);
      expect(await LocalIsrcReader.read(truncatedId3.path), '');
    });

    test('caches results per path, including empty results', () async {
      final path = '${tempDir.path}/cached.mp3';
      expect(await LocalIsrcReader.read(path), '');

      await File(path).writeAsBytes(
        _id3Tag(
          major: 3,
          body: _id3FrameV23('TSRC', <int>[
            0x00,
            ...asciiBytes('USRC17607839'),
          ]),
        ),
      );
      expect(await LocalIsrcReader.read(path), '');
    });
  });
}

List<int> asciiBytes(String value) => value.codeUnits;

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

List<int> _uint32leBytes(int value) => <int>[
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

List<int> utf16LeBytes(String value) => <int>[
  for (final unit in value.codeUnits) ...[unit & 0xff, (unit >> 8) & 0xff],
];

List<int> _id3Tag({
  required int major,
  required List<int> body,
  int flags = 0,
}) => <int>[
  ...asciiBytes('ID3'),
  major,
  0,
  flags,
  ..._synchsafeBytes(body.length),
  ...body,
];

List<int> _id3FrameV23(String id, List<int> payload) => <int>[
  ...asciiBytes(id),
  ..._uint32beBytes(payload.length),
  0,
  0,
  ...payload,
];

List<int> _id3FrameV24(String id, List<int> payload) => <int>[
  ...asciiBytes(id),
  ..._synchsafeBytes(payload.length),
  0,
  0,
  ...payload,
];

List<int> _id3FrameV22(String id, List<int> payload) => <int>[
  ...asciiBytes(id),
  (payload.length >> 16) & 0xff,
  (payload.length >> 8) & 0xff,
  payload.length & 0xff,
  ...payload,
];

List<int> _vorbisComments(List<String> entries, {String vendor = 'test'}) {
  final bytes = <int>[];
  final vendorBytes = utf8.encode(vendor);
  bytes.addAll(_uint32leBytes(vendorBytes.length));
  bytes.addAll(vendorBytes);
  bytes.addAll(_uint32leBytes(entries.length));
  for (final entry in entries) {
    final encoded = utf8.encode(entry);
    bytes.addAll(_uint32leBytes(encoded.length));
    bytes.addAll(encoded);
  }
  return bytes;
}

List<int> _flacBlock(int type, List<int> data, {bool last = false}) => <int>[
  (last ? 0x80 : 0x00) | (type & 0x7f),
  (data.length >> 16) & 0xff,
  (data.length >> 8) & 0xff,
  data.length & 0xff,
  ...data,
];

List<int> _oggPage(List<List<int>> packets, {int headerType = 0}) {
  final lacing = <int>[];
  final body = <int>[];

  for (final packet in packets) {
    var offset = 0;
    while (packet.length - offset >= 255) {
      lacing.add(255);
      body.addAll(packet.sublist(offset, offset + 255));
      offset += 255;
    }
    final remainder = packet.length - offset;
    lacing.add(remainder);
    if (remainder > 0) {
      body.addAll(packet.sublist(offset));
    }
  }

  return <int>[
    ...asciiBytes('OggS'),
    0x00,
    headerType,
    ...List<int>.filled(8, 0),
    ..._uint32leBytes(1),
    ..._uint32leBytes(0),
    ..._uint32leBytes(0),
    lacing.length,
    ...lacing,
    ...body,
  ];
}

List<int> _mp4File(List<int> ilstItem) {
  final ilst = _mp4Box('ilst', ilstItem);
  final meta = _mp4Box('meta', <int>[0, 0, 0, 0, ...ilst]);
  final udta = _mp4Box('udta', meta);
  final moov = _mp4Box('moov', udta);
  final ftyp = _mp4Box('ftyp', <int>[...asciiBytes('M4A '), 0, 0, 0, 0]);
  final mdat = _mp4Box('mdat', List<int>.filled(512, 0x55));

  return <int>[...ftyp, ...mdat, ...moov];
}

List<int> _mp4Box(String type, List<int> payload) =>
    _mp4BoxBytes(asciiBytes(type), payload);

List<int> _mp4BoxBytes(List<int> type, List<int> payload) => <int>[
  ..._uint32beBytes(8 + payload.length),
  ...type,
  ...payload,
];
