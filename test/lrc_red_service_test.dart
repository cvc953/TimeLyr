import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/services/lrc_red_service.dart';

void main() {
  group('LrcRedTrack.fromSearchJson', () {
    test('parsea los campos de un hit de búsqueda', () {
      final track = LrcRedTrack.fromSearchJson({
        'isrc': 'USRC17607839',
        'title': 'Creep',
        'artist': 'Radiohead',
        'album': 'Pablo Honey',
        'year': 1993,
        'duration': 238.4,
        'cover': 'https://lrc.red/cover/creep.jpg',
        'color': '#123456',
      });

      expect(track.isrc, 'USRC17607839');
      expect(track.title, 'Creep');
      expect(track.artist, 'Radiohead');
      expect(track.album, 'Pablo Honey');
      expect(track.year, 1993);
      expect(track.durationSeconds, closeTo(238.4, 0.001));
      expect(track.coverUrl, 'https://lrc.red/cover/creep.jpg');
      expect(track.sync, isEmpty);
      expect(track.ttmlUrl, isEmpty);
      expect(track.lrcUrl, isEmpty);
      expect(track.pageUrl, isEmpty);
    });

    test('tolera campos ausentes o inválidos', () {
      final track = LrcRedTrack.fromSearchJson({
        'isrc': 'USRC17607839',
        'duration': 'desconocida',
      });

      expect(track.isrc, 'USRC17607839');
      expect(track.title, isEmpty);
      expect(track.artist, isEmpty);
      expect(track.album, isEmpty);
      expect(track.year, isNull);
      expect(track.durationSeconds, 0);
      expect(track.coverUrl, isEmpty);
    });
  });

  group('LrcRedTrack.fromTrackJson', () {
    test('parsea files.ttml, files.lrc, page y sync', () {
      final track = LrcRedTrack.fromTrackJson({
        'isrc': 'USRC17607839',
        'title': 'Creep',
        'artist': 'Radiohead',
        'album': 'Pablo Honey',
        'year': 1993,
        'duration': 238,
        'sync': 'word',
        'page': '/s/USRC17607839',
        'files': {
          'ttml': '/s/USRC17607839.ttml',
          'lrc': 'https://cdn.example.com/creep.lrc',
        },
      });

      expect(track.ttmlUrl, 'https://lrc.red/s/USRC17607839.ttml');
      expect(track.lrcUrl, 'https://cdn.example.com/creep.lrc');
      expect(track.pageUrl, 'https://lrc.red/s/USRC17607839');
      expect(track.sync, 'word');
      expect(track.durationSeconds, 238);
      expect(track.hasTtml, isTrue);
    });

    test('tolera la ausencia de files', () {
      final track = LrcRedTrack.fromTrackJson({'isrc': 'USRC17607839'});

      expect(track.ttmlUrl, isEmpty);
      expect(track.lrcUrl, isEmpty);
      expect(track.pageUrl, isEmpty);
      expect(track.hasTtml, isFalse);
      expect(track.sync, isEmpty);
    });
  });

  group('LrcRedService.selectBest', () {
    const exact = LrcRedTrack(
      isrc: 'EXACT',
      title: 'Creep',
      artist: 'Radiohead',
      album: 'Pablo Honey',
      year: 1993,
      durationSeconds: 238,
      sync: 'word',
    );
    const acoustic = LrcRedTrack(
      isrc: 'ACOUSTIC',
      title: 'Creep (Acoustic)',
      artist: 'Radiohead',
      album: 'Acoustic Hits',
      durationSeconds: 258,
    );
    const lenaHall = LrcRedTrack(
      isrc: 'LENA',
      title: 'Creep',
      artist: 'Lena Hall',
      durationSeconds: 212,
    );
    const elizaLumley = LrcRedTrack(
      isrc: 'ELIZA',
      title: 'Creep',
      artist: 'Eliza Lumley',
      durationSeconds: 301,
    );

    test('prefiere la coincidencia exacta de título, artista y duración', () {
      final best = LrcRedService.selectBest(
        [lenaHall, acoustic, exact, elizaLumley],
        title: 'Creep',
        artist: 'Radiohead',
        album: 'Pablo Honey',
        durationSeconds: 238,
      );

      expect(best, isNotNull);
      expect(best!.isrc, 'EXACT');
    });

    test('devuelve null cuando ningún resultado coincide', () {
      final best = LrcRedService.selectBest(
        [lenaHall, elizaLumley],
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      expect(best, isNull);
    });

    test('rechaza el mismo título de otro artista aunque la duración coincida', () {
      const wrongArtist = LrcRedTrack(
        isrc: 'WRONG',
        title: 'Creep',
        artist: 'Lena Hall',
        durationSeconds: 238,
      );

      final score = LrcRedService.scoreTrack(
        wrongArtist,
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );
      expect(score, lessThan(0.7));

      final best = LrcRedService.selectBest(
        [wrongArtist],
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );
      expect(best, isNull);
    });

    test('rechaza otra versión de la misma canción con duración distinta', () {
      const liveVersion = LrcRedTrack(
        isrc: 'LIVE',
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 258,
      );

      final score = LrcRedService.scoreTrack(
        liveVersion,
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );
      expect(score, lessThan(0.7));

      final best = LrcRedService.selectBest(
        [liveVersion],
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );
      expect(best, isNull);
    });

    test('rechaza una versión acústica con el mismo artista y título base', () {
      const acousticVersion = LrcRedTrack(
        isrc: 'ACOUSTIC',
        title: 'Creep (Acoustic)',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      final best = LrcRedService.selectBest(
        [acousticVersion],
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      expect(best, isNull);
    });

    test('acepta diferencias de formato en el artista y remasters', () {
      const remaster = LrcRedTrack(
        isrc: 'REMASTER',
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      final still = LrcRedService.scoreTrack(
        const LrcRedTrack(
          isrc: 'BEATLES',
          title: 'Something',
          artist: 'Beatles',
          durationSeconds: 183,
        ),
        title: 'Something',
        artist: 'The Beatles',
        durationSeconds: 183,
      );
      final remasterScore = LrcRedService.scoreTrack(
        remaster,
        title: 'Creep (Remastered 2009)',
        artist: 'Radiohead',
        durationSeconds: 239,
      );

      expect(still, greaterThanOrEqualTo(0.7));
      expect(remasterScore, greaterThanOrEqualTo(0.7));
    });
  });

  group('LrcRedService.scoreTrack', () {
    test('puntúa alto una coincidencia exacta', () {
      const track = LrcRedTrack(
        isrc: 'EXACT',
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      final score = LrcRedService.scoreTrack(
        track,
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      expect(score, greaterThanOrEqualTo(0.9));
    });

    test('puntúa bajo una coincidencia con artista y duración distintos', () {
      const track = LrcRedTrack(
        isrc: 'LENA',
        title: 'Creep',
        artist: 'Lena Hall',
        durationSeconds: 212,
      );

      final score = LrcRedService.scoreTrack(
        track,
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );

      expect(score, lessThan(0.7));
    });
  });

  group('LrcRedService.durationToleranceSeconds', () {
    test('usa al menos 4 segundos y crece al 2% de la duración', () {
      expect(LrcRedService.durationToleranceSeconds(100), 4);
      expect(LrcRedService.durationToleranceSeconds(1000), closeTo(20, 0.001));
    });
  });

  group('LrcRedService ISRC validation', () {
    test('rejects invalid ISRC without making network requests', () async {
      expect(await LrcRedService.getTrack(''), isNull);
      expect(await LrcRedService.getTrack('not-an-isrc'), isNull);
      expect(await LrcRedService.fetchTtml('not-an-isrc'), isNull);
    });

    const expectedIsrc = 'USRC17607839';
    const otherIsrc = 'GBAYE9200070';
    const matchingTrack = LrcRedTrack(
      isrc: 'us-rc1-76-07839',
      title: 'Creep',
      artist: 'Radiohead',
      album: 'Pablo Honey',
      durationSeconds: 238,
    );
    const otherTrack = LrcRedTrack(
      isrc: otherIsrc,
      title: 'Creep',
      artist: 'Radiohead',
      album: 'Pablo Honey',
      durationSeconds: 238,
    );
    const missingIsrcTrack = LrcRedTrack(
      isrc: '',
      title: 'Creep',
      artist: 'Radiohead',
      album: 'Pablo Honey',
      durationSeconds: 238,
    );

    test('rejects a different ISRC even when metadata matches', () {
      expect(
        LrcRedService.scoreTrack(
          otherTrack,
          title: 'Creep',
          artist: 'Radiohead',
          album: 'Pablo Honey',
          durationSeconds: 238,
          isrc: expectedIsrc,
        ),
        0,
      );
      final best = LrcRedService.selectBest(
        [otherTrack],
        title: 'Creep',
        artist: 'Radiohead',
        album: 'Pablo Honey',
        durationSeconds: 238,
        isrc: expectedIsrc,
      );
      expect(best, isNull);
    });

    test('rejects a missing candidate ISRC when expected ISRC is known', () {
      expect(
        LrcRedService.scoreTrack(
          missingIsrcTrack,
          title: 'Creep',
          artist: 'Radiohead',
          album: 'Pablo Honey',
          durationSeconds: 238,
          isrc: expectedIsrc,
        ),
        0,
      );
    });

    test('accepts a matching normalized ISRC', () {
      final score = LrcRedService.scoreTrack(
        matchingTrack,
        title: 'Creep',
        artist: 'Radiohead',
        album: 'Pablo Honey',
        durationSeconds: 238,
        isrc: expectedIsrc,
      );
      expect(score, greaterThanOrEqualTo(0.9));

      final best = LrcRedService.selectBest(
        [otherTrack, matchingTrack],
        title: 'Creep',
        artist: 'Radiohead',
        album: 'Pablo Honey',
        durationSeconds: 238,
        isrc: expectedIsrc,
      );
      expect(best, isNotNull);
      expect(best!.isrc, 'us-rc1-76-07839');
    });

    test('keeps existing scoring when no expected ISRC is provided', () {
      final score = LrcRedService.scoreTrack(
        otherTrack,
        title: 'Creep',
        artist: 'Radiohead',
        album: 'Pablo Honey',
        durationSeconds: 238,
      );
      expect(score, greaterThanOrEqualTo(0.9));

      final best = LrcRedService.selectBest(
        [otherTrack],
        title: 'Creep',
        artist: 'Radiohead',
        durationSeconds: 238,
      );
      expect(best, isNotNull);
      expect(best!.isrc, otherIsrc);
    });
  });
}
