import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/song.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/lyrics_service.dart';

void main() {
  group('Lyrics repair untimed TTML fallback', () {
    late Directory tempDir;
    late Song song;
    late String lrcPath;
    late String ttmlPath;

    const untimedTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyrics">
  <body dur="00:00.000">
    <div>
      <p begin="00:00.000" end="00:00.000">Hola</p>
    </div>
  </body>
</tt>
''';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('timelyr_untimed_');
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
      await File(ttmlPath).writeAsString(untimedTtml);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('saves LRCLib LRC and deletes untimed TTML on success', () async {
      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [song],
        onProgress: events.add,
        checkBadTtml: FileService.isBadTtmlFile,
        checkBadLrc: LyricsService.isBadLrcFile,
        saveTtmlForRepair: (song) async =>
            const TtmlSaveResult.failure(
              TtmlSaveFailure.untimed,
              'La letra disponible no está sincronizada.',
            ),
        fetchLrclibForFallback: (song) async =>
            LyricsFetchResult.success('[00:01.00]Hola'),
        deleteTtmlForRepair: (song) =>
            FileService.deleteTtmlForSong(song.path),
      );

      expect(result.fixedTtml, 1);
      final last = events.last;
      expect(last.fixedTtml, 1);
      expect(last.failed, 0);
      expect(last.lastFailure, isNull);

      expect(await File(lrcPath).exists(), isTrue);
      final lrcContent = await File(lrcPath).readAsString();
      expect(lrcContent, contains('[00:01.00]Hola'));
      expect(lrcContent, contains('[source:LRCLib.net]'));
      expect(await File(ttmlPath).exists(), isFalse);
    });

    test('keeps untimed TTML and reports failure when LRCLib has no lyrics', () async {
      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [song],
        onProgress: events.add,
        checkBadTtml: FileService.isBadTtmlFile,
        checkBadLrc: LyricsService.isBadLrcFile,
        saveTtmlForRepair: (song) async =>
            const TtmlSaveResult.failure(
              TtmlSaveFailure.untimed,
              'La letra disponible no está sincronizada.',
            ),
        fetchLrclibForFallback: (song) async => LyricsFetchResult.notFound(),
        deleteTtmlForRepair: (song) =>
            FileService.deleteTtmlForSong(song.path),
      );

      expect(result.fixedTtml, 0);
      expect(await File(ttmlPath).exists(), isTrue);
      expect(await File(lrcPath).exists(), isFalse);

      final last = events.last;
      expect(last.failedTtml, 1);
      expect(last.lastFailure, contains(song.title));
      expect(last.lastFailure, contains('LRCLib'));
    });

    test('does not rerun LRC repairer when fallback saved a valid LRC', () async {
      await File(lrcPath).writeAsString('[00:00.00]Dañada');
      var lrcRepairCalls = 0;
      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [song],
        onProgress: events.add,
        checkBadTtml: FileService.isBadTtmlFile,
        checkBadLrc: LyricsService.isBadLrcFile,
        repairLrc: (song, lrcPath) async {
          lrcRepairCalls++;
          return 'No debería ejecutarse.';
        },
        saveTtmlForRepair: (song) async =>
            const TtmlSaveResult.failure(
              TtmlSaveFailure.untimed,
              'La letra disponible no está sincronizada.',
            ),
        fetchLrclibForFallback: (song) async =>
            LyricsFetchResult.success('[00:01.00]Hola'),
        deleteTtmlForRepair: (song) =>
            FileService.deleteTtmlForSong(song.path),
      );

      expect(lrcRepairCalls, 0);
      expect(result.fixedTtml, 1);
      expect(result.fixedLrc, 1);
      expect(events.last.fixedLrc, 1);
      expect(events.last.failed, 0);
      expect(await File(ttmlPath).exists(), isFalse);
      expect(
        await File(lrcPath).readAsString(),
        contains('[00:01.00]Hola'),
      );
    });
  });
}
