import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timelyr/utils/ttml_miss_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TtmlMissCache.clearAll();
  });

  test('a song without a recorded failure is not a miss', () async {
    expect(await TtmlMissCache.isMiss('/music/song.mp3'), isFalse);
  });

  test('recordMiss marks the song as a miss', () async {
    await TtmlMissCache.recordMiss('/music/song.mp3');
    expect(await TtmlMissCache.isMiss('/music/song.mp3'), isTrue);
  });

  test('clear removes a single song from the miss cache', () async {
    await TtmlMissCache.recordMiss('/music/song.mp3');
    await TtmlMissCache.clear('/music/song.mp3');
    expect(await TtmlMissCache.isMiss('/music/song.mp3'), isFalse);
  });

  test('clearAll removes every recorded miss', () async {
    await TtmlMissCache.recordMiss('/music/a.mp3');
    await TtmlMissCache.recordMiss('/music/b.mp3');
    await TtmlMissCache.clearAll();
    expect(await TtmlMissCache.isMiss('/music/a.mp3'), isFalse);
    expect(await TtmlMissCache.isMiss('/music/b.mp3'), isFalse);
  });
}
