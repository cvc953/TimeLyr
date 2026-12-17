import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/song.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/lyrics_service.dart';

void main() {
  group('Lyrics repair', () {
    late Directory tempDir;
    late Song song;
    late String lrcPath;
    late String ttmlPath;

    const validTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p begin="00:01.00" end="00:02.00"><span>Hola</span> <span>mundo</span></p>
      <p begin="00:03.00" end="00:04.00"><span>Otra</span> <span>línea</span></p>
    </div>
  </body>
</tt>
''';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('timelyr_repair_');
      final songPath = '${tempDir.path}/track.mp3';
      await File(songPath).writeAsString('');
      song = Song(
        path: songPath,
        title: 'Track',
        artist: 'Artist',
        album: 'Album',
        durationSeconds: 120,
      );
      lrcPath = '${tempDir.path}/track.lrc';
      ttmlPath = '${tempDir.path}/track.ttml';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('isBadTtmlFile detecta contenido inválido y acepta TTML válido', () async {
      await File(ttmlPath).writeAsString('<html>error</html>');
      expect(await FileService.isBadTtmlFile(song.path), isTrue);

      await File(ttmlPath).writeAsString(validTtml);
      expect(await FileService.isBadTtmlFile(song.path), isFalse);
    });

    test('isBadTtmlFile detecta un TTML sin timing real', () async {
      await File(ttmlPath).writeAsString('''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p>Primera línea sin begin</p>
      <p>Segunda línea sin begin</p>
    </div>
  </body>
</tt>
''');

      expect(await FileService.isBadTtmlFile(song.path), isTrue);
    });

    test('isBadTtmlFile acepta un TTML ausente como no dañado', () async {
      expect(await FileService.isBadTtmlFile(song.path), isFalse);
    });

    test('isBadLrcFile detecta un LRC cuyo timing excede la canción', () async {
      await File(lrcPath).writeAsString('[05:00.00]Muy tarde\n');

      expect(
        await LyricsService.isBadLrcFile(
          lrcPath,
          durationSeconds: song.durationSeconds,
        ),
        isTrue,
      );
      expect(await LyricsService.isBadLrcFile(lrcPath), isFalse);
    });

    test('saveLrcFromTtml sobrescribe un LRC dañado', () async {
      await File(lrcPath).writeAsString('[00:00.00]Mala\n');
      await File(ttmlPath).writeAsString(validTtml);

      final repaired = await FileService.saveLrcFromTtml(song.path, song);

      expect(repaired, isTrue);
      final content = await File(lrcPath).readAsString();
      expect(content, contains('[00:01.00]Hola mundo'));
      expect(content, isNot(contains('[00:00.00]Mala')));
      expect(await LyricsService.isBadLrcFile(lrcPath), isFalse);
    });

    test('fixBadLyricsFiles repara un LRC dañado usando el TTML local', () async {
      await File(lrcPath).writeAsString(
        '[00:00.00]Primera\n[00:00.00]Segunda\n',
      );
      await File(ttmlPath).writeAsString(validTtml);
      var progressCalls = 0;

      final result = await LyricsService.fixBadLyricsFiles(
        [song],
        onProgress: (_, _, _) => progressCalls++,
      );

      expect(result.totalLrc, 1);
      expect(result.fixedLrc, 1);
      expect(result.totalTtml, 0);
      expect(result.fixedTtml, 0);
      expect(progressCalls, 1);
      expect(await LyricsService.isBadLrcFile(lrcPath), isFalse);
    });
  });
}
