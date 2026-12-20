import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/song.dart';
import 'package:timelyr/services/lyrics_service.dart';

Song _song(String name) => Song(
  path: '/music/$name.mp3',
  title: name,
  artist: 'Artist',
  album: 'Album',
  durationSeconds: 120,
);

void main() {
  group('LyricsRepairProgress', () {
    test('emits incremental found/fixed counters before and after repairs', () async {
      final badTtmlSong = _song('bad_ttml');
      final badLrcSong = _song('bad_lrc');

      final badTtml = <String>{badTtmlSong.path};
      final badLrc = <String>{'/music/bad_lrc.lrc'};

      Future<bool> checkLrc(
        String path, {
        int durationSeconds = 0,
      }) async => badLrc.contains(path);

      Future<bool> checkTtml(
        String path, {
        int durationSeconds = 0,
      }) async => badTtml.contains(path);

      Future<String?> repairLrc(Song song, String lrcPath) async {
        badLrc.remove(lrcPath);
        return null;
      }

      Future<String?> repairTtml(Song song) async {
        badTtml.remove(song.path);
        return null;
      }

      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [badTtmlSong, badLrcSong],
        onProgress: events.add,
        checkBadLrc: checkLrc,
        checkBadTtml: checkTtml,
        repairLrc: repairLrc,
        repairTtml: repairTtml,
      );

      // Every song check emits a snapshot with scanned/totalSongs.
      final scanTtmlSong = events.firstWhere(
        (e) => e.currentSong == badTtmlSong.title && e.scanned == 1,
      );
      expect(scanTtmlSong.totalSongs, 2);
      expect(scanTtmlSong.foundTtml, 1);
      expect(scanTtmlSong.fixedTtml, 0);

      final scanLrcSong = events.firstWhere(
        (e) => e.currentSong == badLrcSong.title && e.scanned == 2,
      );
      expect(scanLrcSong.totalSongs, 2);
      expect(scanLrcSong.foundLrc, 1);
      expect(scanLrcSong.fixedLrc, 0);
      expect(scanLrcSong.foundTtml, 1);
      expect(scanLrcSong.fixedTtml, 1);

      // Found TTML is visible before the repair is confirmed.
      final foundBeforeTtmlRepair = events.indexWhere(
        (e) => e.foundTtml == 1 && e.fixedTtml == 0,
      );
      final fixedTtmlIndex = events.indexWhere((e) => e.fixedTtml == 1);
      expect(foundBeforeTtmlRepair, isNonNegative);
      expect(fixedTtmlIndex, greaterThan(foundBeforeTtmlRepair));

      // Found LRC is visible before the repair is confirmed.
      final foundBeforeLrcRepair = events.indexWhere(
        (e) => e.foundLrc == 1 && e.fixedLrc == 0,
      );
      final fixedLrcIndex = events.indexWhere((e) => e.fixedLrc == 1);
      expect(foundBeforeLrcRepair, isNonNegative);
      expect(fixedLrcIndex, greaterThan(foundBeforeLrcRepair));

      final last = events.last;
      expect(last.finished, isTrue);
      expect(last.scanned, 2);
      expect(last.totalSongs, 2);
      expect(last.foundLrc, 1);
      expect(last.foundTtml, 1);
      expect(last.fixedLrc, 1);
      expect(last.fixedTtml, 1);
      expect(last.failed, 0);
      expect(last.lastFailure, isNull);
      expect(last.currentSong, isEmpty);

      expect(result.totalLrc, 1);
      expect(result.totalTtml, 1);
      expect(result.fixedLrc, 1);
      expect(result.fixedTtml, 1);
    });

    test('emits progress for healthy songs and a final empty snapshot', () async {
      final healthy = _song('healthy');
      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [healthy],
        onProgress: events.add,
        checkBadLrc: (path, {int durationSeconds = 0}) async => false,
        checkBadTtml: (path, {int durationSeconds = 0}) async => false,
        repairLrc: (song, lrcPath) async => null,
        repairTtml: (song) async => null,
      );

      final scan = events.firstWhere((e) => e.currentSong == healthy.title);
      expect(scan.scanned, 1);
      expect(scan.totalSongs, 1);
      expect(scan.found, 0);
      expect(scan.finished, isFalse);

      final last = events.last;
      expect(last.finished, isTrue);
      expect(last.scanned, 1);
      expect(last.totalSongs, 1);
      expect(last.found, 0);
      expect(last.fixed, 0);
      expect(last.failed, 0);
      expect(last.currentSong, isEmpty);

      expect(result.totalLrc, 0);
      expect(result.totalTtml, 0);
      expect(result.fixedLrc, 0);
      expect(result.fixedTtml, 0);
    });

    test('counts failed repairs and exposes the last failure reason', () async {
      final failedTtmlSong = _song('failed_ttml');
      final failedLrcSong = _song('failed_lrc');
      final lrcPath = '/music/failed_lrc.lrc';

      final events = <LyricsRepairProgress>[];

      final result = await LyricsService.fixBadLyricsFiles(
        [failedTtmlSong, failedLrcSong],
        onProgress: events.add,
        checkBadLrc: (path, {int durationSeconds = 0}) async =>
            path == lrcPath,
        checkBadTtml: (path, {int durationSeconds = 0}) async =>
            path == failedTtmlSong.path,
        repairLrc: (song, path) async =>
            'Sin permiso para escribir. Activá "Acceso a todos los archivos".',
        repairTtml: (song) async =>
            'El TTML encontrado no coincide con la duración de la canción.',
      );

      final ttmlFailure = events.firstWhere(
        (e) =>
            e.failedTtml == 1 &&
            e.failedLrc == 0 &&
            e.currentSong == failedTtmlSong.title,
      );
      expect(ttmlFailure.failed, 1);
      expect(ttmlFailure.fixedTtml, 0);
      expect(ttmlFailure.foundTtml, 1);
      expect(ttmlFailure.lastFailure, contains(failedTtmlSong.title));
      expect(
        ttmlFailure.lastFailure,
        contains(
          'El TTML encontrado no coincide con la duración de la canción.',
        ),
      );

      final lrcFailure = events.firstWhere(
        (e) =>
            e.failedLrc == 1 &&
            e.failedTtml == 1 &&
            e.currentSong == failedLrcSong.title,
      );
      expect(lrcFailure.failed, 2);
      expect(lrcFailure.fixedLrc, 0);
      expect(lrcFailure.foundLrc, 1);
      expect(lrcFailure.lastFailure, contains(failedLrcSong.title));
      expect(
        lrcFailure.lastFailure,
        contains('Sin permiso para escribir'),
      );

      final last = events.last;
      expect(last.finished, isTrue);
      expect(last.failed, 2);
      expect(last.failedLrc, 1);
      expect(last.failedTtml, 1);
      expect(last.fixed, 0);
      expect(last.lastFailure, contains(failedLrcSong.title));
      expect(last.currentSong, isEmpty);

      expect(result.fixedLrc, 0);
      expect(result.fixedTtml, 0);
      expect(result.totalLrc, 1);
      expect(result.totalTtml, 1);
    });
  });
}
