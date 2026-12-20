import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/song.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/kpoe_remote_service.dart';

void main() {
  group('TTML timing validation', () {
    late Directory tempDir;
    late Song song;
    late String ttmlPath;

    const shortTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p begin="00:01.00" end="00:04.00"><span>Hola</span> <span>mundo</span></p>
    </div>
  </body>
</tt>
''';

    const longTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p begin="00:01.00" end="05:00.00"><span>Hola</span> <span>mundo</span></p>
    </div>
  </body>
</tt>
''';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('timelyr_timing_');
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
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('maxTtmlTimestampSeconds interpreta segundos y mm:ss', () {
      expect(
        KpoeRemoteService.maxTtmlTimestampSeconds(
          '<p begin="19.764" end="3:50.693"><span>x</span></p>',
        ),
        closeTo(230.693, 0.001),
      );
      expect(
        KpoeRemoteService.maxTtmlTimestampSeconds(
          '<p begin="00:01.00" end="00:04.00"><span>x</span></p>',
        ),
        closeTo(4.0, 0.001),
      );
    });

    test('isTtmlTimingCompatible rechaza letras más largas que la canción', () {
      expect(FileService.isTtmlTimingCompatible(shortTtml, 120), isTrue);
      expect(FileService.isTtmlTimingCompatible(longTtml, 120), isFalse);
      expect(FileService.isTtmlTimingCompatible(longTtml, 0), isTrue);
    });

    test('hasTtmlTiming detecta TTML sin timing y con timing real', () {
      expect(
        FileService.hasTtmlTiming(
          '<tt><body><div><p>Hola</p></div></body></tt>',
        ),
        isFalse,
      );
      expect(
        FileService.hasTtmlTiming(
          '<tt><body dur="00:00.000"><div>'
          '<p begin="00:00.000" end="00:00.000">Hola</p>'
          '</div></body></tt>',
        ),
        isFalse,
      );
      expect(
        FileService.hasTtmlTiming(
          '<tt><body><div>'
          '<p begin="00:01.00" end="00:04.00">Hola</p>'
          '</div></body></tt>',
        ),
        isTrue,
      );
    });

    test('isBadTtmlFile marca como dañado un TTML con timing de otra versión', () async {
      await File(ttmlPath).writeAsString(longTtml);

      expect(
        await FileService.isBadTtmlFile(
          song.path,
          durationSeconds: song.durationSeconds,
        ),
        isTrue,
      );

      await File(ttmlPath).writeAsString(shortTtml);
      expect(
        await FileService.isBadTtmlFile(
          song.path,
          durationSeconds: song.durationSeconds,
        ),
        isFalse,
      );
    });

    test('ttmlDeclaredDurationSeconds interpreta dur de body', () {
      expect(
        KpoeRemoteService.ttmlDeclaredDurationSeconds(
          '<tt><body dur="3:00.710"><div><p begin="00:01.00"><span>x</span></p></div></body></tt>',
        ),
        closeTo(180.71, 0.001),
      );
      expect(
        KpoeRemoteService.ttmlDeclaredDurationSeconds(
          "<tt><body DUR='00:03:00.710'><div></div></body></tt>",
        ),
        closeTo(180.71, 0.001),
      );
      expect(
        KpoeRemoteService.ttmlDeclaredDurationSeconds(
          '<tt><body></body></tt>',
        ),
        isNull,
      );
      expect(
        KpoeRemoteService.ttmlDeclaredDurationSeconds(
          '<tt><body dur="0:00"></body></tt>',
        ),
        isNull,
      );
    });

    test('isTtmlTimingCompatible rechaza duración mayor y acepta menor o igual', () {
      String ttmlWithDeclaredDuration(String dur) => '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body dur="$dur">
    <div>
      <p begin="00:01.00" end="00:04.00"><span>Hola</span></p>
    </div>
  </body>
</tt>
''';

      final tooLongDeclared = ttmlWithDeclaredDuration('03:00.00');
      final tooShortDeclared = ttmlWithDeclaredDuration('01:00.00');
      final matchingDeclared = ttmlWithDeclaredDuration('02:00.00');

      expect(FileService.isTtmlTimingCompatible(tooLongDeclared, 120), isFalse);
      expect(FileService.isTtmlTimingCompatible(tooShortDeclared, 120), isTrue);
      expect(FileService.isTtmlTimingCompatible(matchingDeclared, 120), isTrue);
    });

    test('isBadTtmlFile marca como dañado un TTML con duración declarada errónea', () async {
      await File(ttmlPath).writeAsString('''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body dur="03:00.00">
    <div>
      <p begin="00:01.00" end="00:04.00"><span>Hola</span></p>
    </div>
  </body>
</tt>
''');

      expect(
        await FileService.isBadTtmlFile(
          song.path,
          durationSeconds: song.durationSeconds,
        ),
        isTrue,
      );

      // La letra puede terminar antes que el audio: duración declarada menor
      // que la canción sigue siendo válida.
      await File(ttmlPath).writeAsString('''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body dur="01:00.00">
    <div>
      <p begin="00:01.00" end="00:04.00"><span>Hola</span></p>
    </div>
  </body>
</tt>
''');

      expect(
        await FileService.isBadTtmlFile(
          song.path,
          durationSeconds: song.durationSeconds,
        ),
        isFalse,
      );

      await File(ttmlPath).writeAsString('''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body dur="02:00.00">
    <div>
      <p begin="00:01.00" end="00:04.00"><span>Hola</span></p>
    </div>
  </body>
</tt>
''');

      expect(
        await FileService.isBadTtmlFile(
          song.path,
          durationSeconds: song.durationSeconds,
        ),
        isFalse,
      );
    });
  });
}
