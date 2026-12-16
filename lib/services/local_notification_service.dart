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
    await _ensureInitialized();

    final bool completed = max > 0 && progress >= max;

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'download_progress_channel',
          'Progreso de descargas',
          channelDescription:
              'Muestra el avance de la descarga de letras en segundo plano.',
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
          progress: progress,
          maxProgress: max,
          category: AndroidNotificationCategory.progress,
        );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    await _plugin.show(
      id,
      completed ? 'Descarga completada' : 'Descargando letras',
      max > 0 ? 'Progreso: $progress / $max' : null,
      notificationDetails,
    );
  }
}
