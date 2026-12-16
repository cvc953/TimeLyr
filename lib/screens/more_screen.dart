import 'dart:async';
import 'package:flutter/material.dart';
import 'package:timelyr/screens/about_screen.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/lyrics_service.dart';
import 'package:timelyr/widgets/scan_music.dart';
import 'package:timelyr/widgets/select_directory.dart';
import '../services/notifications_settings.dart';
import '../utils/app_storage.dart';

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

  void _fixBadLyrics(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        int fixedLrc = 0;
        int fixedTtml = 0;
        int totalLrc = 0;
        int totalTtml = 0;
        bool finished = false;
        String currentSong = '';
        String? error;
        bool started = false;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (!started) {
              started = true;
              Future.microtask(() async {
                try {
                  final result = await LyricsService.fixBadLyricsFiles(
                    FileService.librarySongs,
                    onProgress: (i, totalSongs, title) {
                      if (!ctx.mounted) return;
                      setDialogState(() {
                        currentSong = title;
                      });
                    },
                  );
                  if (!ctx.mounted) return;
                  setDialogState(() {
                    fixedLrc = result.fixedLrc;
                    fixedTtml = result.fixedTtml;
                    totalLrc = result.totalLrc;
                    totalTtml = result.totalTtml;
                    finished = true;
                  });
                } catch (_) {
                  if (!ctx.mounted) return;
                  setDialogState(() {
                    error = 'No se pudieron reparar las letras dañadas.';
                    finished = true;
                  });
                }
              });
            }

            final int totalIssues = totalLrc + totalTtml;
            final String title = !finished
                ? (totalIssues == 0
                      ? 'Buscando letras dañadas...'
                      : 'Reparando...')
                : error != null
                ? 'Error al reparar'
                : 'Reparación completa';
            final String message =
                error ??
                (totalIssues == 0
                    ? 'No se encontraron LRC ni TTML dañados.'
                    : 'Se repararon $fixedLrc de $totalLrc LRC y '
                          '$fixedTtml de $totalTtml TTML dañados.');

            return AlertDialog(
              backgroundColor: const Color(0xFF0D1B2A),
              title: Text(
                title,
                style: const TextStyle(color: Colors.white),
              ),
              content: !finished
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const LinearProgressIndicator(
                          color: Colors.blueAccent,
                          backgroundColor: Colors.white24,
                        ),
                        if (currentSong.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            currentSong,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    )
                  : Text(
                      message,
                      style: const TextStyle(color: Colors.white70),
                    ),
              actions: [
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
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1B2A),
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
              activeThumbColor: Colors.blueAccent,
              activeTrackColor: Colors.blueAccent.withValues(alpha: 0.25),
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
              activeThumbColor: Colors.blueAccent,
              activeTrackColor: Colors.blueAccent.withValues(alpha: 0.25),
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
          ListTile(
            leading: Icon(Icons.healing, color: Colors.orangeAccent),
            title: Text(
              'Reparar letras dañadas',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Re-descarga LRC y TTML con datos incorrectos',
              style: TextStyle(color: Colors.white60, fontSize: 11),
            ),
            onTap: () => _fixBadLyrics(context),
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
