import 'dart:async';
import 'package:flutter/material.dart';
import 'package:timelyr/screens/about_screen.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/lyrics_repair_manager.dart';
import 'package:timelyr/services/lyrics_service.dart';
import 'package:timelyr/widgets/scan_music.dart';
import 'package:timelyr/widgets/select_directory.dart';
import '../services/notifications_settings.dart';
import '../utils/app_storage.dart';
import '../utils/permissions.dart';
import 'package:timelyr/theme/app_theme.dart';

class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  bool notificationsEnable = true;
  bool watcherEnabled = true;

  @override
  void initState() {
    super.initState();
    enableNotifications();
    loadWatcherPref();
  }

  void enableNotifications() async {
    notificationsEnable = await NotificationSettings.isEnabled();
    setState(() {});
  }

  void loadWatcherPref() async {
    watcherEnabled = await AppStorage.loadWatcherEnabled();
    setState(() {});
  }

  Future<void> _fixBadLyrics(BuildContext context) async {
    final manager = LyricsRepairManager.instance;
    if (!manager.isRunning) {
      if (!await AppPermissions.hasStorageWriteAccess()) {
        if (!context.mounted) return;
        final openSettings = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: AppTheme.background,
            title: const Text(
              'Permiso necesario',
              style: TextStyle(color: Colors.white),
            ),
            content: const Text(
              'Para reparar las letras, TimeLyr necesita "Acceso a todos los archivos" en los ajustes del sistema.',
              style: TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text(
                  'Cancelar',
                  style: TextStyle(color: Colors.white),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'Abrir ajustes',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        );
        if (openSettings == true) {
          await AppPermissions.requestStorageWriteAccess();
        }
        if (!await AppPermissions.hasStorageWriteAccess()) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Sin "Acceso a todos los archivos" no se pueden reparar las letras.',
              ),
            ),
          );
          return;
        }
      }
      if (!context.mounted) return;
      unawaited(manager.start(FileService.librarySongs));
    }
    if (!context.mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LyricsRepairDialog(manager: manager),
    );
  }

  String _repairTileSubtitle(LyricsRepairProgress? progress) {
    if (progress == null) {
      return 'Re-descarga LRC y TTML con datos incorrectos';
    }
    final failed = progress.failed > 0
        ? ' · fallidas ${progress.failed}'
        : '';
    if (!progress.finished) {
      return 'Escaneadas: ${progress.scanned}/${progress.totalSongs} · '
          'Encontradas: ${progress.found} · Reparadas: ${progress.fixed}'
          '$failed';
    }
    if (progress.error != null) {
      return 'Última reparación con error';
    }
    return 'Última: encontradas ${progress.found} · '
        'reparadas ${progress.fixed}$failed';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Más',
          style: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          ListTile(
            leading: null,
            title: Center(
              child: Text(
                'TimeLyr',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 40,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            subtitle: Center(
              child: Text(
                'Encuentra letras sincronizadas para toda tu música',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          SizedBox(height: 30),
          ListTile(
            leading: notificationsEnable == true
                ? Icon(Icons.notifications_on, color: Colors.white)
                : Icon(Icons.notifications_off, color: Colors.white),
            title: Text(
              'Notificaciones',
              style: TextStyle(color: Colors.white),
            ),
            trailing: Switch(
              value: notificationsEnable,
              activeThumbColor: AppTheme.accent,
              activeTrackColor: AppTheme.accent.withValues(alpha: 0.25),
              inactiveThumbColor: Colors.white70,
              inactiveTrackColor: Colors.white24,
              onChanged: (v) async {
                // Acción al tocar "Notificaciones"
                notificationsEnable = v;
                await NotificationSettings.setEnabled(v);
                setState(() {});
              },
            ),
          ),
          ListTile(
            leading: Icon(Icons.sd_card, color: Colors.white),
            title: Text(
              'Almacenamiento',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () {
              // Acción al tocar "Configuración"
              showDialog(
                context: context,
                builder: (context) => SelectDirectory(),
              );
            },
          ),
          ListTile(
            leading: Icon(
              watcherEnabled ? Icons.sync : Icons.sync_disabled,
              color: Colors.white,
            ),
            title: Text(
              'Escaneo al abrir la app',
              style: TextStyle(color: Colors.white),
            ),
            trailing: Switch(
              value: watcherEnabled,
              activeThumbColor: AppTheme.accent,
              activeTrackColor: AppTheme.accent.withValues(alpha: 0.25),
              inactiveThumbColor: Colors.white70,
              inactiveTrackColor: Colors.white24,
              onChanged: (v) async {
                watcherEnabled = v;
                await AppStorage.saveWatcherEnabled(v);

                setState(() {});
              },
            ),
          ),
          ListTile(
            leading: Icon(Icons.search, color: Colors.white),
            title: Text(
              'Escanear música',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () {
              showDialog(context: context, builder: (context) => ScanMusic());
            },
          ),
          ValueListenableBuilder<LyricsRepairProgress?>(
            valueListenable: LyricsRepairManager.instance.progressNotifier,
            builder: (context, progress, _) {
              return ListTile(
                leading: Icon(Icons.healing, color: Colors.orangeAccent),
                title: Text(
                  'Reparar letras dañadas',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: Text(
                  _repairTileSubtitle(progress),
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                  ),
                ),
                onTap: () => _fixBadLyrics(context),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.info, color: Colors.white),
            title: Text('Acerca de', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AboutScreen()),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Live repair dialog. It only listens to the manager: closing it never
/// cancels the running repair.
class _LyricsRepairDialog extends StatelessWidget {
  const _LyricsRepairDialog({required this.manager});

  final LyricsRepairManager manager;

  static const LyricsRepairProgress _empty = LyricsRepairProgress(
    scanned: 0,
    totalSongs: 0,
    foundLrc: 0,
    foundTtml: 0,
    fixedLrc: 0,
    fixedTtml: 0,
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LyricsRepairProgress?>(
      valueListenable: manager.progressNotifier,
      builder: (context, progress, _) {
        final data = progress ?? _empty;
        final bool running = !data.finished;
        final String title = data.error != null
            ? 'Error al reparar'
            : data.finished
            ? 'Reparación completa'
            : data.found == 0
            ? 'Buscando letras dañadas...'
            : 'Reparando letras dañadas...';

        return AlertDialog(
          backgroundColor: AppTheme.background,
          title: Text(title, style: const TextStyle(color: Colors.white)),
          content: running
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(
                      value: data.totalSongs > 0
                          ? data.scanned / data.totalSongs
                          : null,
                      color: AppTheme.accent,
                      backgroundColor: Colors.white24,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Escaneadas: ${data.scanned}/${data.totalSongs}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      'Encontradas: ${data.found} '
                      '(${data.foundLrc} LRC, ${data.foundTtml} TTML)',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      'Reparadas: ${data.fixed} '
                      '(${data.fixedLrc} LRC, ${data.fixedTtml} TTML)',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    if (data.failed > 0) ...[
                      Text(
                        'Fallidas: ${data.failed} '
                        '(${data.failedLrc} LRC, ${data.failedTtml} TTML)',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                      if (data.lastFailure != null)
                        Text(
                          data.lastFailure!,
                          style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 11,
                          ),
                        ),
                    ],
                    if (data.currentSong.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        data.currentSong,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                )
              : Text(
                  _finishedMessage(data),
                  style: const TextStyle(color: Colors.white70),
                ),
          actions: [
            if (running)
              TextButton(
                onPressed: () {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  Navigator.of(context).pop();
                  messenger?.showSnackBar(
                    const SnackBar(
                      content: Text('La reparación continúa en segundo plano.'),
                    ),
                  );
                },
                child: const Text(
                  'Segundo plano',
                  style: TextStyle(color: Colors.white),
                ),
              )
            else
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Cerrar',
                  style: TextStyle(color: Colors.white),
                ),
              ),
          ],
        );
      },
    );
  }

  String _finishedMessage(LyricsRepairProgress progress) {
    final error = progress.error;
    if (error != null) return error;
    if (progress.found == 0) {
      return 'No se encontraron LRC ni TTML dañados.';
    }
    final base =
        'Se repararon ${progress.fixedLrc} de ${progress.foundLrc} LRC y '
        '${progress.fixedTtml} de ${progress.foundTtml} TTML dañados.';
    if (progress.failed == 0) return base;
    final failure = progress.lastFailure;
    return '$base\nFallidas: ${progress.failed}'
        '${failure != null ? '\n$failure' : ''}';
  }
}
