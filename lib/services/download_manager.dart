import 'dart:async';
import '../models/song.dart';
import 'lyrics_service.dart';

class DownloadManager {
  DownloadManager._internal();
  static final DownloadManager instance = DownloadManager._internal();
  factory DownloadManager() => instance;

  bool isRunning = false;
  double progress = 0.0;

  final StreamController<double> _progressController =
      StreamController<double>.broadcast();

  Stream<double> get progressStream => _progressController.stream;

  Future<void> downloadAll(
    List<Song> songs, {
    void Function(int completed, int total)? onProgress,
  }) async {
    if (isRunning || songs.isEmpty) return;

    isRunning = true;

    int completed = 0;
    const int poolSize = 3;

    final pending = List<Song>.from(songs);
    final active = <Future>[];

    Future<void> startTask(Song song) async {
      await LyricsService.downloadAndSave(song);
      completed++;
      _progressController.add(completed / songs.length);
      onProgress?.call(completed, songs.length);
    }

    while (pending.isNotEmpty || active.isNotEmpty) {
      while (pending.isNotEmpty && active.length < poolSize) {
        final song = pending.removeAt(0);
        final task = startTask(song);
        active.add(task);

        task.whenComplete(() {
          active.remove(task);
        });
      }

      await Future.delayed(const Duration(milliseconds: 20));
    }

    isRunning = false;
  }
}
