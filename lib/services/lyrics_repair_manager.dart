import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/song.dart';
import 'local_notification_service.dart';
import 'lyrics_service.dart';
import 'notifications_settings.dart';

/// Owns the single active lyrics repair run and exposes its live progress.
///
/// The run is independent from any dialog: dismissing the progress dialog only
/// detaches the UI, the repair keeps going and [progressNotifier] keeps
/// publishing snapshots.
class LyricsRepairManager {
  LyricsRepairManager._internal();

  static final LyricsRepairManager instance = LyricsRepairManager._internal();

  factory LyricsRepairManager() => instance;

  static const int _notificationId = 2;
  static const String _channelId = 'repair_progress_channel';
  static const String _channelName = 'Progreso de reparación';
  static const String _channelDescription =
      'Muestra el avance de la reparación de letras en segundo plano.';
  static const String _errorMessage =
      'No se pudieron reparar las letras dañadas.';

  final ValueNotifier<LyricsRepairProgress?> progressNotifier =
      ValueNotifier<LyricsRepairProgress?>(null);

  Future<LyricsRepairResult?>? _activeRun;

  bool get isRunning => _activeRun != null;

  /// Starts a repair run, or returns the active one when already running.
  Future<LyricsRepairResult?> start(List<Song> songs) {
    final active = _activeRun;
    if (active != null) return active;

    progressNotifier.value = LyricsRepairProgress(
      scanned: 0,
      totalSongs: songs.length,
      foundLrc: 0,
      foundTtml: 0,
      fixedLrc: 0,
      fixedTtml: 0,
      currentSong: '',
      finished: false,
    );

    final future = _run(songs);
    _activeRun = future;
    unawaited(
      future
          .whenComplete(() {
            if (identical(_activeRun, future)) {
              _activeRun = null;
            }
          })
          .catchError((Object _) => null),
    );
    return future;
  }

  Future<LyricsRepairResult?> _run(List<Song> songs) async {
    var sendNotifications = false;
    try {
      sendNotifications = await NotificationSettings.isEnabled();
    } catch (_) {
      // If preferences cannot be read, run without notifications.
      sendNotifications = false;
    }
    Future<void> notificationChain = Future<void>.value();

    void enqueue(Future<void> Function() action) {
      notificationChain = notificationChain.then((_) async {
        if (!sendNotifications) return;
        try {
          await action();
        } catch (_) {
          // A broken notification channel must not break the repair.
          sendNotifications = false;
        }
      });
    }

    void notify(LyricsRepairProgress progress, {required bool completed}) {
      final notifier = LocalNotificationService.instance;
      enqueue(
        () => notifier.showProgressNotification(
          id: _notificationId,
          channelId: _channelId,
          channelName: _channelName,
          channelDescription: _channelDescription,
          title: _titleFor(progress),
          body: _bodyFor(progress, completed: completed),
          progress: progress.scanned,
          max: progress.totalSongs,
          completed: completed,
        ),
      );
    }

    int? lastFound;
    int? lastFixed;
    int? lastFailed;
    String? lastFailure;
    int? lastPercent;
    bool sentInitial = false;
    bool finalQueued = false;

    void handle(LyricsRepairProgress progress) {
      progressNotifier.value = progress;

      if (progress.finished) {
        if (finalQueued) return;
        finalQueued = true;
        notify(progress, completed: true);
        return;
      }

      final percent = progress.totalSongs > 0
          ? (progress.scanned * 100) ~/ progress.totalSongs
          : 0;
      final shouldSend =
          !sentInitial ||
          progress.found != lastFound ||
          progress.fixed != lastFixed ||
          progress.failed != lastFailed ||
          progress.lastFailure != lastFailure ||
          percent != lastPercent;
      if (!shouldSend) return;

      sentInitial = true;
      lastFound = progress.found;
      lastFixed = progress.fixed;
      lastFailed = progress.failed;
      lastFailure = progress.lastFailure;
      lastPercent = percent;
      notify(progress, completed: false);
    }

    final initial = progressNotifier.value;
    if (initial != null) {
      handle(initial);
    }

    try {
      final result = await LyricsService.fixBadLyricsFiles(
        songs,
        onProgress: handle,
      );
      await notificationChain;
      return result;
    } catch (_) {
      final current =
          progressNotifier.value ??
          LyricsRepairProgress(
            scanned: 0,
            totalSongs: songs.length,
            foundLrc: 0,
            foundTtml: 0,
            fixedLrc: 0,
            fixedTtml: 0,
          );
      progressNotifier.value = current.copyWith(
        finished: true,
        currentSong: '',
        error: _errorMessage,
      );

      final notifier = LocalNotificationService.instance;
      enqueue(
        () => notifier.showProgressNotification(
          id: _notificationId,
          channelId: _channelId,
          channelName: _channelName,
          channelDescription: _channelDescription,
          title: 'Error al reparar letras',
          body: _errorMessage,
          progress: current.scanned,
          max: current.totalSongs,
          completed: true,
        ),
      );
      await notificationChain;
      return null;
    }
  }

  static String _titleFor(LyricsRepairProgress progress) {
    if (progress.error != null) return 'Error al reparar letras';
    if (progress.finished) return 'Reparación completada';
    if (progress.found == 0) return 'Buscando letras dañadas';
    return 'Reparando letras dañadas';
  }

  static String _bodyFor(
    LyricsRepairProgress progress, {
    required bool completed,
  }) {
    if (completed && progress.found == 0 && progress.error == null) {
      return 'No se encontraron LRC ni TTML dañados.';
    }

    final failed = progress.failed > 0
        ? '\nFallidas: ${progress.failed}'
        : '';
    final failure = progress.failed > 0 && progress.lastFailure != null
        ? '\n${progress.lastFailure}'
        : '';
    final counts =
        'Encontradas: ${progress.found} '
        '(${progress.foundLrc} LRC, ${progress.foundTtml} TTML) · '
        'Reparadas: ${progress.fixed} '
        '(${progress.fixedLrc} LRC, ${progress.fixedTtml} TTML)'
        '$failed$failure';

    if (completed) return counts;
    return '$counts\nEscaneadas: ${progress.scanned}/${progress.totalSongs} canciones';
  }
}
