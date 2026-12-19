import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/lyric_result.dart';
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

    test('saveLRC siempre escribe la fuente LRCLib.net', () async {
      await FileService.saveLRC(song.path, '[00:01.00]Hola', song);

      final content = await File(lrcPath).readAsString();
      expect(content, contains('[source:LRCLib.net]'));
      expect(content, isNot(contains('[source:Lyrics+]')));
    });

    test('saveTTMLForSong con TTML local válido no crea un LRC', () async {
      await File(ttmlPath).writeAsString(validTtml);

      final saved = await FileService.saveTTMLForSong(song.path, song);

      expect(saved, isTrue);
      expect(await File(lrcPath).exists(), isFalse);
    });

    test('saveTTMLForSong no sobrescribe un LRC manual existente', () async {
      await File(ttmlPath).writeAsString(validTtml);
      const manualLrc = '[00:05.00]Letra manual\n[source:Manual]\n';
      await File(lrcPath).writeAsString(manualLrc);

      final saved = await FileService.saveTTMLForSong(song.path, song);

      expect(saved, isTrue);
      expect(await File(lrcPath).readAsString(), manualLrc);
    });

    test('saveManualResult conserva la letra elegida y fuente LRCLib.net', () async {
      await File(ttmlPath).writeAsString(validTtml);
      final result = LyricResult(
        id: 1,
        plainLyrics: 'Letra elegida',
        syncedLyrics: '[00:05.00]Letra elegida',
        title: song.title,
        artist: song.artist,
        album: song.album,
        durationSeconds: 120,
        isInstrumental: false,
      );

      final saved = await LyricsService.saveManualResult(song, result);

      expect(saved, isTrue);
      final content = await File(lrcPath).readAsString();
      expect(content, contains('[00:05.00]Letra elegida'));
      expect(content, contains('[source:LRCLib.net]'));
    });
  });
}
