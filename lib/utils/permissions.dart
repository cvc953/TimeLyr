import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

class AppPermissions {
  static Future<bool> requestStorage() async {
    if (Platform.isAndroid) {
      try {
        // "Acceso a todos los archivos" (Android 11+). Sin esto no se puede
        // escribir junto a la música en /storage/emulated/0.
        final manage = await Permission.manageExternalStorage.request();
        if (manage.isGranted) return true;
        if (manage.isRestricted) {
          // Android 10 o menos: el permiso no existe, usar almacenamiento.
          final storage = await Permission.storage.request();
          return storage.isGranted;
        }
      } catch (_) {
        // Si el plugin falla, seguir con los permisos de lectura.
      }
    }
    return _requestReadAccess();
  }

  /// Permisos de lectura usados como fallback para que la app siga siendo
  /// usable aunque no se conceda el acceso total de escritura.
  static Future<bool> _requestReadAccess() async {
    // Android 13+
    final audio = await Permission.audio.request();
    if (audio.isGranted) return true;

    final photos = await Permission.photos.request();
    if (photos.isGranted) return true;

    // Android 12 o menos
    final storage = await Permission.storage.request();
    return storage.isGranted;
  }

  /// Devuelve true si la app puede escribir archivos junto a la música.
  static Future<bool> hasStorageWriteAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final status = await Permission.manageExternalStorage.status;
      if (status.isGranted) return true;
      if (status.isRestricted) {
        // Android 10 o menos: el permiso no existe, usar almacenamiento.
        final storage = await Permission.storage.status;
        return storage.isGranted;
      }
      return false;
    } catch (_) {
      // Ante un error inesperado del plugin, dejar que el intento de escritura
      // real exponga el FileSystemException correspondiente.
      return true;
    }
  }

  /// Solicita el acceso de escritura a todos los archivos.
  static Future<bool> requestStorageWriteAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final manage = await Permission.manageExternalStorage.request();
      if (manage.isGranted) return true;
      if (manage.isRestricted) {
        // Android 10 o menos: el permiso no existe, usar almacenamiento.
        final storage = await Permission.storage.request();
        return storage.isGranted;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotification() async {
    final notification = await Permission.notification.request();
    return notification.isGranted;
  }
}
