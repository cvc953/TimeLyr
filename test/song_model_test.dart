import 'package:flutter_test/flutter_test.dart';
import 'package:timelyr/models/song.dart';

Song _song({String genre = '', int year = 0}) {
  return Song(
    path: '/music/song.mp3',
    title: 'Song',
    artist: 'Artist',
    album: 'Album',
    durationSeconds: 200,
    genre: genre,
    year: year,
  );
}

void main() {
  group('Song.toJson', () {
    test('includes genre and year', () {
      final json = _song(genre: 'Rock', year: 1999).toJson();

      expect(json['genre'], 'Rock');
      expect(json['year'], 1999);
    });
  });

  group('Song.fromJson', () {
    test('defaults genre and year when missing', () {
      final song = Song.fromJson({
        'path': '/music/song.mp3',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
        'durationSeconds': 200,
      });

      expect(song.genre, '');
      expect(song.year, 0);
    });

    test('parses genre and year when present', () {
      final song = Song.fromJson({
        'path': '/music/song.mp3',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
        'durationSeconds': 200,
        'genre': 'Jazz',
        'year': 1975,
      });

      expect(song.genre, 'Jazz');
      expect(song.year, 1975);
    });

    test('round-trips genre and year through JSON', () {
      final json = _song(genre: 'Pop', year: 2020).toJson();
      final song = Song.fromJson(json);

      expect(song.genre, 'Pop');
      expect(song.year, 2020);
    });
  });
}
