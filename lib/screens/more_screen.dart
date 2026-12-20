import 'dart:async';
import 'package:flutter/material.dart';
import 'package:timelyr/screens/about_screen.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/lyrics_repair_manager.dart';
import 'package:timelyr/services/lyrics_service.dart';
import 'package:timelyr/widgets/scan_music.dart';
import 'package:timelyr/widgets/select_directory.dart';
import '../services/backup_service.dart';
import '../services/notifications_settings.dart';
import '../utils/app_storage.dart';
import '../utils/permissions.dart';
import '../utils/ttml_miss_cache.dart';
import '../utils/view_settings.dart';
import '../widgets/color_picker_dialog.dart';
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

  Future<void> _pickAccent(VoidCallback refresh) async {
    final picked = await showColorPickerDialog(
      context,
      initial: AppTheme.accent,
      title: 'Color de acento',
    );
    if (picked != null) {
      await AppTheme.setAccentOverride(picked);
      refresh();
    }
  }

  Future<void> _editCustomTheme(VoidCallback refresh) async {
    final base = AppTheme.custom ?? AppTheme.current;
    var accent = base.accent;
    var background = base.background;
    var cards = base.backgroundAlt;
    final gradient = List<Color>.of(base.gradient);
    while (gradient.length < 3) {
      gradient.add(gradient.last);
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (innerContext, setInner) {
            Widget swatch(String label, Color color, ValueChanged<Color> set) {
              return ListTile(
                dense: true,
                leading: CircleAvatar(backgroundColor: color, radius: 14),
                title: Text(label, style: const TextStyle(color: Colors.white)),
                onTap: () async {
                  final picked = await showColorPickerDialog(
                    innerContext,
                    initial: color,
                    title: label,
                  );
                  if (picked != null) {
                    setInner(() => set(picked));
                  }
                },
              );
            }

            return AlertDialog(
              backgroundColor: AppTheme.background,
              title: const Text(
                'Tema personalizado',
                style: TextStyle(color: Colors.white),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          colors: gradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          'Vista previa',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    swatch('Acento', accent, (c) => accent = c),
                    swatch('Fondo', background, (c) => background = c),
                    swatch('Tarjetas', cards, (c) => cards = c),
                    swatch(
                      'Inicio del degradado',
                      gradient[0],
                      (c) => gradient[0] = c,
                    ),
                    swatch(
                      'Medio del degradado',
                      gradient[1],
                      (c) => gradient[1] = c,
                    ),
                    swatch(
                      'Fin del degradado',
                      gradient[2],
                      (c) => gradient[2] = c,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text(
                    'Cancelar',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accent,
                  ),
                  onPressed: () async {
                    await AppTheme.saveCustom(
                      background: background,
                      backgroundAlt: cards,
                      accent: accent,
                      gradient: List<Color>.of(gradient),
                    );
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                    refresh();
                  },
                  child: const Text(
                    'Guardar',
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

  void _showThemeDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void refresh() {
              setDialogState(() {});
              if (mounted) {
                setState(() {});
              }
            }

            Widget presetTile(AppThemePreset preset) {
              return ListTile(
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: preset.gradient),
                    border: Border.all(color: preset.accent, width: 3),
                  ),
                ),
                title: Text(
                  preset.name,
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: AppTheme.current.id == preset.id
                    ? Icon(Icons.check, color: AppTheme.accent)
                    : null,
                onTap: () async {
                  await AppTheme.setPreset(preset.id);
                  refresh();
                },
              );
            }

            final custom = AppTheme.custom;
            return AlertDialog(
              backgroundColor: AppTheme.background,
              title: const Text(
                'Tema',
                style: TextStyle(color: Colors.white),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.accent,
                        radius: 18,
                      ),
                      title: const Text(
                        'Color de acento',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        AppTheme.accentOverride == null
                            ? 'Sigue al tema'
                            : 'Personalizado',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                      trailing: AppTheme.accentOverride == null
                          ? null
                          : TextButton(
                              onPressed: () async {
                                await AppTheme.setAccentOverride(null);
                                refresh();
                              },
                              child: const Text(
                                'Restablecer',
                                style: TextStyle(color: Colors.white70),
                              ),
                            ),
                      onTap: () => _pickAccent(refresh),
                    ),
                    const Divider(color: Colors.white24),
                    for (final preset in AppTheme.presets) presetTile(preset),
                    if (custom != null) presetTile(custom),
                    ListTile(
                      leading: const Icon(Icons.tune, color: Colors.white),
                      title: Text(
                        custom == null
                            ? 'Crear tema personalizado…'
                            : 'Editar tema personalizado…',
                        style: const TextStyle(color: Colors.white),
                      ),
                      onTap: () => _editCustomTheme(refresh),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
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

  Future<void> _exportBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await BackupService.exportBackup();
      if (result == null) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Copia guardada (${result.lyricsCount} archivos de letra).',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo crear la copia de seguridad.'),
        ),
      );
    }
  }

  Future<void> _importBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await BackupService.importBackup();
      if (result == null) {
        return;
      }
      enableNotifications();
      loadWatcherPref();
      await ViewSettings.load();
      if (mounted) {
        setState(() {});
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Se restauraron ${result.restored} archivos de letra '
            '(${result.skipped} ya existían, '
            '${result.missing} sin canción coincidente).',
          ),
        ),
      );
    } on BackupFormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo importar la copia de seguridad.'),
        ),
      );
    }
  }

  Widget _categoryHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 4, left: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: AppTheme.accent,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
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
          _categoryHeader('Apariencia'),
          ListTile(
            leading: Icon(Icons.palette, color: Colors.white),
            title: Text('Tema', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              AppTheme.current.name,
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            onTap: _showThemeDialog,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: ViewSettings.artworkAccent,
            builder: (context, enabled, _) => SwitchListTile(
              secondary: const Icon(Icons.color_lens, color: Colors.white),
              title: const Text(
                'Acento desde la portada',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const Text(
                'La pantalla de letras toma sus colores de la portada del álbum',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
              value: enabled,
              activeThumbColor: AppTheme.accent,
              onChanged: (value) => ViewSettings.setArtworkAccent(value),
            ),
          ),
          _categoryHeader('Biblioteca'),
          ListTile(
            leading: Icon(Icons.sd_card, color: Colors.white),
            title: Text(
              'Almacenamiento',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () {
              showDialog(
                context: context,
                builder: (context) => SelectDirectory(),
              );
            },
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
          ValueListenableBuilder<bool>(
            valueListenable: ViewSettings.statusTags,
            builder: (context, enabled, _) => SwitchListTile(
              secondary: const Icon(Icons.sell, color: Colors.white),
              title: const Text(
                'Etiquetas de estado de letras',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const Text(
                'Mostrar Sincronizada por palabra, Sincronizada por línea o Sin descargar en cada canción',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
              value: enabled,
              activeThumbColor: AppTheme.accent,
              onChanged: (value) => ViewSettings.setStatusTags(value),
            ),
          ),
          _categoryHeader('Letras y descargas'),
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
                notificationsEnable = v;
                await NotificationSettings.setEnabled(v);
                setState(() {});
              },
            ),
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
            leading: Icon(Icons.refresh, color: Colors.white),
            title: Text(
              'Reintentar TTML faltantes',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Olvidá los TTML que no se encontraron para volver a buscarlos',
              style: TextStyle(color: Colors.white60, fontSize: 11),
            ),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              await TtmlMissCache.clearAll();
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Listo. Los TTML faltantes se buscarán de nuevo.'),
                ),
              );
            },
          ),
          _categoryHeader('Copia de seguridad'),
          ListTile(
            leading: Icon(Icons.upload_file, color: Colors.white),
            title: Text(
              'Exportar copia de seguridad',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Guardá tus letras y ajustes en un archivo',
              style: TextStyle(color: Colors.white60, fontSize: 11),
            ),
            onTap: _exportBackup,
          ),
          ListTile(
            leading: Icon(Icons.download, color: Colors.white),
            title: Text(
              'Importar copia de seguridad',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Restaurá letras y ajustes desde un archivo',
              style: TextStyle(color: Colors.white60, fontSize: 11),
            ),
            onTap: _importBackup,
          ),
          _categoryHeader('Acerca de'),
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
