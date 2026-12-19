import 'dart:io';
import 'package:timelyr/utils/song_database.dart';
import 'package:timelyr/services/metadata_reader.dart';
import '../models/song.dart';
import 'dart:typed_data';
import 'dart:async';
import 'package:path/path.dart' as p;
import 'package:timelyr/services/kpoe_remote_service.dart';
import 'package:timelyr/services/local_isrc_reader.dart';
import 'package:timelyr/services/lrc_red_service.dart';

class FileService {
  static List<Song> librarySongs = [];
  static Set<String> indexedPaths = {}; // For O(1) lookups
  static int _activeScanId = 0;

  static void cancelActiveScan() {
    _activeScanId++;
  }

  static void setLibrarySongs(List<Song> songs) {
    librarySongs = songs;
    indexedPaths = songs.map((s) => s.path).toSet();
  }

  // Stream para notificar cambios en la librería (añadidos/actualizaciones)
  static final StreamController<void> libraryUpdateController =
      StreamController<void>.broadcast();

  static Future<void> scanMusicWithCallback(
    String rootPath, {
    required Function(String path, int scanned, int found) onScan,
  }) async {
    final int scanId = ++_activeScanId;
    final normalizedRoot = p.normalize(rootPath);

    // Usar MediaStore para escanear música rápidamente
    final List<dynamic> musicList = await MetadataReader.scanMusic(
      rootPath: normalizedRoot,
    );

    if (scanId != _activeScanId) {
      return;
    }

    List<Song> songs = [];
    final cached = await SongDatabase.load();
    final Map<String, Song> cachedByPath = {
      for (var s in cached) p.normalize(s.path): s,
    };

    for (int i = 0; i < musicList.length; i++) {
      if (scanId != _activeScanId) {
        return;
      }

      if (i % 50 == 0) {
        await Future<void>.delayed(Duration.zero);
      }

      final item = musicList[i] as Map<dynamic, dynamic>;
      final path = item['path'] as String?;

      if (path == null) continue;

      final normalizedPath = p.normalize(path);
      if (!p.isWithin(normalizedRoot, normalizedPath) &&
          normalizedPath != normalizedRoot) {
        continue;
      }

      // Si ya existe en caché, reutilizar la entrada
      if (cachedByPath.containsKey(normalizedPath)) {
        songs.add(cachedByPath[normalizedPath]!);
        onScan(path, i + 1, songs.length);
        continue;
      }

      final song = Song(
        path: normalizedPath,
        title: item['title'] as String? ?? normalizedPath.split('/').last,
        artist: item['artist'] as String? ?? '',
        album: item['album'] as String? ?? '',
        durationSeconds: ((item['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
        modifiedMs: DateTime.now().millisecondsSinceEpoch,
        size: 0,
      );

      songs.add(song);
      onScan(path, i + 1, songs.length);
    }

    if (scanId != _activeScanId) {
      return;
    }

    setLibrarySongs(songs);
    await SongDatabase.save(songs);
    libraryUpdateController.add(null);
  }

  static String _ttmlPathFor(String songPath) {
    final file = File(songPath);
    final dir = file.parent.path;
    final filename = p.basenameWithoutExtension(file.path);
    return "$dir/$filename.ttml";
  }

  static String _lrcPathFor(String songPath) {
    final file = File(songPath);
    final dir = file.parent.path;
    final filename = p.basenameWithoutExtension(file.path);
    return "$dir/$filename.lrc";
  }

  static bool _isValidTtml(String contents) {
    final trimmed = contents.trim();
    if (trimmed.length <= 100) return false;

    final lower = trimmed.toLowerCase();
    if (!lower.contains('<tt') || !lower.contains('</tt>')) return false;
    if (!lower.contains('<p') || !lower.contains('</p>')) return false;

    // Un TTML útil debe producir al menos una línea LRC con timing real.
    final lrc = KpoeRemoteService.convertTtmlToLrc(trimmed);
    if (lrc.trim().isEmpty) return false;

    final tsRe = RegExp(r'^\[(\d{2}:\d{2}\.\d{2})\]');
    final tsLines =
        lrc.split('\n').where((line) => tsRe.hasMatch(line)).toList();
    if (tsLines.isEmpty) return false;

    return !tsLines.every((line) => line.startsWith('[00:00.00]'));
  }

  /// Devuelve false si el timing del TTML claramente no encaja con la duración
  /// de la canción local (letra de otra versión o de otra canción).
  static bool isTtmlTimingCompatible(String ttml, int durationSeconds) {
    if (durationSeconds <= 0) return true;
    final tolerance = LrcRedService.durationToleranceSeconds(durationSeconds);
    final declared = KpoeRemoteService.ttmlDeclaredDurationSeconds(ttml);
    if (declared != null &&
        (declared - durationSeconds).abs() > tolerance + 1) {
      return false;
    }
    final maxSeconds = KpoeRemoteService.maxTtmlTimestampSeconds(ttml);
    if (maxSeconds == null || maxSeconds <= 0) return false;
    return maxSeconds <= durationSeconds + tolerance;
  }

  static Future<bool> _hasValidTtml(
    String songPath,
    int durationSeconds,
  ) async {
    final ttmlFile = File(_ttmlPathFor(songPath));
    if (!ttmlFile.existsSync()) return false;
    try {
      final contents = await ttmlFile.readAsString();
      return _isValidTtml(contents) &&
          isTtmlTimingCompatible(contents, durationSeconds);
    } catch (_) {
      return false;
    }
  }

  /// Devuelve true si existe un TTML para la canción pero está dañado.
  /// Un TTML ausente no se considera dañado.
  static Future<bool> isBadTtmlFile(
    String songPath, {
    int durationSeconds = 0,
  }) async {
    final ttmlFile = File(_ttmlPathFor(songPath));
    if (!await ttmlFile.exists()) return false;
    try {
      final contents = await ttmlFile.readAsString();
      return !_isValidTtml(contents) ||
          !isTtmlTimingCompatible(contents, durationSeconds);
    } catch (_) {
      return true;
    }
  }

  static Future<void> saveLRC(
    String songPath,
    String lyrics,
    Song song,
  ) async {
    final lrcFile = File(_lrcPathFor(songPath));
    await lrcFile.writeAsString(
      '$lyrics\n[ar:${song.artist.toString()}]\n[al:${song.album.toString()}]\n[ti:${song.title.toString()}]\n\n[by:TimeLyr]\n[source:LRCLib.net]',
    );
  }

  static Future<bool> _saveTTMLContent(
    String songPath,
    Song song,
    String ttmlContent, {
    bool requireSpans = true,
    bool addSpanSpaces = true,
  }) async {
    try {
      final ttmlPath = _ttmlPathFor(songPath);

      // Si ya existe un .ttml para esta canción, comprobar su integridad.
      // Si parece válido, no reintentar; si parece dañado, proceder a descargar.
      final existing = File(ttmlPath);
      if (existing.existsSync()) {
        try {
          final existingContent = await existing.readAsString();
          if (_isValidTtml(existingContent) &&
              isTtmlTimingCompatible(existingContent, song.durationSeconds)) {
            return true;
          }
          // Si no parece válido, continuar y reintentar la descarga (sobrescribir).
        } catch (_) {
          // Si no se puede leer, intentar descargar de nuevo.
        }
      }

      // No guardar como TTML si algún <p> no tiene <span> ni </span>.
      if (requireSpans &&
          KpoeRemoteService.hasParagraphWithoutAnySpan(ttmlContent)) {
        return false;
      }

      final ttmlFile = File(ttmlPath);
      // Añadir espacio a las palabras cuando hay separación entre spans.
      final normalized = addSpanSpaces
          ? KpoeRemoteService.agregarEspacioEntreSpans(ttmlContent)
          : ttmlContent;
      await ttmlFile.writeAsString(normalized);
      return true;
    } catch (e) {
      // Log error for debugging
      print('Error saving TTML: $e');
      return false;
    }
  }

  static Future<bool> saveTTMLForSong(String songPath, Song song) async {
    // Si ya hay un TTML válido, no hacer peticiones de red.
    if (await _hasValidTtml(songPath, song.durationSeconds)) {
      return true;
    }

    // Resolve an embedded ISRC once (cached) to fetch directly when available.
    final localIsrc = await LocalIsrcReader.read(songPath);

    // lrc.red es la fuente preferida de TTML.
    try {
      final lrcRedTtml = await LrcRedService.fetchTtmlForSong(
        title: song.title,
        artist: song.artist,
        album: song.album,
        durationSeconds: song.durationSeconds,
        isrc: localIsrc,
      );

      if (lrcRedTtml != null && lrcRedTtml.trim().isNotEmpty) {
        final normalized = KpoeRemoteService.normalizeTtml(lrcRedTtml);
        if (!isTtmlTimingCompatible(normalized, song.durationSeconds)) {
          print(
            'lrc.red TTML rejected: timing does not match song duration '
            '(${song.title})',
          );
        } else {
          final saved = await _saveTTMLContent(
            songPath,
            song,
            normalized,
            requireSpans: false,
            addSpanSpaces: true,
          );
          if (saved) {
            return true;
          }
        }
      }
    } catch (e) {
      print('lrc.red TTML error: $e');
    }

    // Fallback: Lyrics+ (KPoE).
    final ttml = await KpoeRemoteService.fetchFromKpoe(
      song.title,
      song.artist,
      album: song.album,
      duration: song.durationSeconds <= 0
          ? ''
          : song.durationSeconds.toString(),
    );

    if (ttml == null || ttml.trim().isEmpty) {
      return false;
    }

    final converted = KpoeRemoteService.convertKpoeJsonToTtml(
      ttml,
      title: song.title,
      artist: song.artist,
    );

    if (!isTtmlTimingCompatible(converted, song.durationSeconds)) {
      print(
        'Lyrics+ TTML rejected: timing does not match song duration '
        '(${song.title})',
      );
      return false;
    }

    return _saveTTMLContent(songPath, song, converted);
  }

  static Future<Uint8List?> loadArtwork(String path) async {
    try {
      final meta = await MetadataReader.getMetadata(path);
      return meta?['artwork'] as Uint8List?;
    } catch (_) {
      return null;
    }
  }
}
