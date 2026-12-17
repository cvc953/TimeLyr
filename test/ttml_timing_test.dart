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

    test('saveLrcFromTtml no regenera LRC desde un TTML con timing inválido', () async {
      await File(ttmlPath).writeAsString(longTtml);
      final lrcPath = '${tempDir.path}/track.lrc';
      await File(lrcPath).writeAsString('[00:00.00]Mala\n');

      expect(await FileService.saveLrcFromTtml(song.path, song), isFalse);
      expect(await File(lrcPath).readAsString(), '[00:00.00]Mala\n');
    });
  });
}
