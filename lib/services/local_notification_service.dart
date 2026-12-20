import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class LocalNotificationService {
  LocalNotificationService._internal();

  static final LocalNotificationService instance =
      LocalNotificationService._internal();

  factory LocalNotificationService() => instance;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  Future<void>? _initialization;

  Future<void> _ensureInitialized() async {
    final existing = _initialization;
    if (existing != null) {
      return existing;
    }

    final future = _initialize();
    _initialization = future;
    try {
      await future;
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
    );

    await _plugin.initialize(initSettings);
  }

  Future<void> showNotification({
    required int id,
    required int progress,
    required int max,
  }) async {
    final bool completed = max > 0 && progress >= max;
    await showProgressNotification(
      id: id,
      channelId: 'download_progress_channel',
      channelName: 'Progreso de descargas',
      channelDescription:
          'Muestra el avance de la descarga de letras en segundo plano.',
      title: completed ? 'Descarga completada' : 'Descargando letras',
      body: max > 0 ? 'Progreso: $progress / $max' : null,
      progress: progress,
      max: max,
      completed: completed,
    );
  }

  /// Shows (or updates) a progress notification in [channelId].
  ///
  /// [progress] is clamped to `[0, max]` whenever [max] is positive, so
  /// callers can pass raw counters safely.
  Future<void> showProgressNotification({
    required int id,
    required String channelId,
    required String channelName,
    required String channelDescription,
    required String title,
    String? body,
    required int progress,
    required int max,
    bool completed = false,
  }) async {
    await _ensureInitialized();

    final int safeProgress;
    if (max > 0) {
      safeProgress = progress.clamp(0, max);
    } else {
      safeProgress = progress < 0 ? 0 : progress;
    }

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: channelDescription,
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          enableVibration: false,
          enableLights: false,
          channelShowBadge: false,
          silent: true,
          onlyAlertOnce: true,
          ongoing: !completed,
          autoCancel: completed,
          showProgress: max > 0,
          progress: safeProgress,
          maxProgress: max,
          category: AndroidNotificationCategory.progress,
        );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    await _plugin.show(id, title, body, notificationDetails);
  }
}
