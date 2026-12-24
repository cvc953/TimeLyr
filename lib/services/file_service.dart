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
import 'package:timelyr/services/word_sync_providers.dart';
import '../utils/permissions.dart';
import '../utils/ttml_miss_cache.dart';

/// Motivo por el que un TTML no se pudo guardar.
enum TtmlSaveFailure {
  permissionDenied,
  timingMismatch,
  untimed,
  notFound,
  network,
  invalidTtml,
  storage,
  isrcMismatch,
  isrcUnverified,
}

/// Resultado estructurado de un intento de guardar un TTML.
class TtmlSaveResult {
  final bool saved;
  final TtmlSaveFailure? failure;
  final String? message;

  const TtmlSaveResult._({required this.saved, this.failure, this.message});

  const TtmlSaveResult.success() : this._(saved: true);

  const TtmlSaveResult.failure(TtmlSaveFailure failure, String message)
    : this._(saved: false, failure: failure, message: message);
}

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

      final String itemGenre = (item['genre'] as String?)?.trim() ?? '';
      final int itemYear = (item['year'] as num?)?.toInt() ?? 0;

      // Si ya existe en caché, reutilizar la entrada
      if (cachedByPath.containsKey(normalizedPath)) {
        final cachedSong = cachedByPath[normalizedPath]!;
        // Las entradas de versiones anteriores no tienen género/año: completarlas.
        if ((cachedSong.genre.isEmpty && itemGenre.isNotEmpty) ||
            (cachedSong.year == 0 && itemYear > 0)) {
          songs.add(
            Song(
              path: cachedSong.path,
              title: cachedSong.title,
              artist: cachedSong.artist,
              album: cachedSong.album,
              durationSeconds: cachedSong.durationSeconds,
              genre: cachedSong.genre.isEmpty ? itemGenre : cachedSong.genre,
              year: cachedSong.year == 0 ? itemYear : cachedSong.year,
              modifiedMs: cachedSong.modifiedMs,
              size: cachedSong.size,
            ),
          );
        } else {
          songs.add(cachedSong);
        }
        onScan(path, i + 1, songs.length);
        continue;
      }

      final song = Song(
        path: normalizedPath,
        title: item['title'] as String? ?? normalizedPath.split('/').last,
        artist: item['artist'] as String? ?? '',
        album: item['album'] as String? ?? '',
        durationSeconds: ((item['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
        genre: itemGenre,
        year: itemYear,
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

  /// Devuelve false solo si el timing del TTML se extiende más allá de la
  /// duración de la canción local (letra de otra versión o de otra canción).
  ///
  /// Una letra que termina antes que el audio es válida: lrc.red y KPoE suelen
  /// declarar `body dur` hasta la última línea cantada, no hasta el final del
  /// track.
  static bool isTtmlTimingCompatible(String ttml, int durationSeconds) {
    if (durationSeconds <= 0) return true;
    final tolerance = LrcRedService.durationToleranceSeconds(durationSeconds);
    final declared = KpoeRemoteService.ttmlDeclaredDurationSeconds(ttml);
    if (declared != null && declared > durationSeconds + tolerance + 1) {
      return false;
    }
    final maxSeconds = KpoeRemoteService.maxTtmlTimestampSeconds(ttml);
    if (maxSeconds == null || maxSeconds <= 0) return false;
    return maxSeconds <= durationSeconds + tolerance;
  }

  static bool hasTtmlTiming(String ttml) {
    final maxSeconds = KpoeRemoteService.maxTtmlTimestampSeconds(ttml);
    return maxSeconds != null && maxSeconds > 0;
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

  static const String _permissionMessage =
      'Sin permiso para escribir. Activá "Acceso a todos los archivos".';

  static const String _isrcUnverifiedMessage =
      'No se pudo verificar el ISRC de la canción; no se descargó la letra.';

  static Future<void> saveLRC(
    String songPath,
    String lyrics,
    Song song,
  ) async {
    if (!await AppPermissions.hasStorageWriteAccess()) {
      throw FileSystemException(
        _permissionMessage,
        _lrcPathFor(songPath),
      );
    }
    final lrcFile = File(_lrcPathFor(songPath));
    await lrcFile.writeAsString(
      '$lyrics\n[ar:${song.artist.toString()}]\n[al:${song.album.toString()}]\n[ti:${song.title.toString()}]\n\n[by:TimeLyr]\n[source:LRCLib.net]',
    );
  }

  static Future<TtmlSaveResult> _saveTTMLContent(
    String songPath,
    Song song,
    String ttmlContent, {
    bool requireSpans = true,
    bool addSpanSpaces = true,
    bool overwrite = false,
  }) async {
    try {
      final ttmlPath = _ttmlPathFor(songPath);

      // Si ya existe un .ttml para esta canción, comprobar su integridad.
      // Si parece válido y no se pidió sobrescribir, no reintentar; si parece
      // dañado, proceder a descargar/sobrescribir.
      final existing = File(ttmlPath);
      if (!overwrite && existing.existsSync()) {
        try {
          final existingContent = await existing.readAsString();
          if (_isValidTtml(existingContent) &&
              isTtmlTimingCompatible(existingContent, song.durationSeconds)) {
            return const TtmlSaveResult.success();
          }
          // Si no parece válido, continuar y reintentar la descarga (sobrescribir).
        } catch (_) {
          // Si no se puede leer, intentar descargar de nuevo.
        }
      }

      // No guardar como TTML si algún <p> no tiene <span> ni </span>.
      if (requireSpans &&
          KpoeRemoteService.hasParagraphWithoutAnySpan(ttmlContent)) {
        return const TtmlSaveResult.failure(
          TtmlSaveFailure.invalidTtml,
          'El TTML descargado no es válido.',
        );
      }

      final ttmlFile = File(ttmlPath);
      // Añadir espacio a las palabras cuando hay separación entre spans.
      final normalized = addSpanSpaces
          ? KpoeRemoteService.agregarEspacioEntreSpans(ttmlContent)
          : ttmlContent;
      await ttmlFile.writeAsString(normalized);
      return const TtmlSaveResult.success();
    } on FileSystemException catch (e) {
      // Log error for debugging
      print('Error saving TTML: $e');
      final errorCode = e.osError?.errorCode;
      if (errorCode == 13 || errorCode == 1) {
        return const TtmlSaveResult.failure(
          TtmlSaveFailure.permissionDenied,
          _permissionMessage,
        );
      }
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.storage,
        'No se pudo guardar el TTML.',
      );
    } catch (e) {
      // Log error for debugging
      print('Error saving TTML: $e');
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.storage,
        'No se pudo guardar el TTML.',
      );
    }
  }

  static bool _isDefinitiveTtmlMiss(TtmlSaveResult result) {
    if (result.saved) return false;
    switch (result.failure) {
      case TtmlSaveFailure.notFound:
      case TtmlSaveFailure.untimed:
      case TtmlSaveFailure.timingMismatch:
      case TtmlSaveFailure.invalidTtml:
      case TtmlSaveFailure.isrcMismatch:
      case TtmlSaveFailure.isrcUnverified:
        return true;
      case TtmlSaveFailure.permissionDenied:
      case TtmlSaveFailure.network:
      case TtmlSaveFailure.storage:
      case null:
        return false;
    }
  }

  static Future<TtmlSaveResult> _finalizeTtmlResult(
    String songPath,
    TtmlSaveResult result,
  ) async {
    if (result.saved) {
      await TtmlMissCache.clear(songPath);
    } else if (_isDefinitiveTtmlMiss(result)) {
      await TtmlMissCache.recordMiss(songPath);
    }
    return result;
  }

  static Future<TtmlSaveResult> saveTTMLForSongResult(
    String songPath,
    Song song, {
    bool ignoreMissCache = false,
  }) async {
    // Si ya hay un TTML válido, no hacer peticiones de red.
    if (await _hasValidTtml(songPath, song.durationSeconds)) {
      return const TtmlSaveResult.success();
    }

    // Sin acceso de escritura no tiene sentido descargar: fallar rápido y
    // reportar el motivo en lugar de reintentar para siempre.
    if (!await AppPermissions.hasStorageWriteAccess()) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.permissionDenied,
        _permissionMessage,
      );
    }

    // En segundo plano, no repetir búsquedas que ya fallaron definitivamente.
    if (!ignoreMissCache && await TtmlMissCache.isMiss(songPath)) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.notFound,
        'No se encontró TTML en lrc.red ni en Lyrics+.',
      );
    }

    // Resolve an embedded ISRC once (cached) to fetch directly when available.
    final localIsrc = await LocalIsrcReader.read(songPath);
    if (localIsrc.isEmpty) {
      return _finalizeTtmlResult(
        songPath,
        const TtmlSaveResult.failure(
          TtmlSaveFailure.isrcUnverified,
          _isrcUnverifiedMessage,
        ),
      );
    }

    // lrc.red es la fuente preferida de TTML.
    final lrcRed = await _trySaveLrcRedTtml(songPath, song, localIsrc);
    if (lrcRed.saved) {
      await TtmlMissCache.clear(songPath);
      return const TtmlSaveResult.success();
    }
    final lrcRedFailure = lrcRed.failure;
    if (lrcRedFailure != null &&
        (lrcRedFailure.failure == TtmlSaveFailure.permissionDenied ||
            lrcRedFailure.failure == TtmlSaveFailure.storage)) {
      return lrcRedFailure;
    }

    // Fallback: Lyrics+ (KPoE).
    // KPoE v1 echoes a query `isrc` into untrusted metadata for non-lrc.red
    // results (e.g. QQ Music), so do not send the local ISRC here. Any KPoE
    // result must still expose the same valid ISRC before it is accepted.
    final ttml = await KpoeRemoteService.fetchFromKpoe(
      song.title,
      song.artist,
      album: song.album,
      duration: song.durationSeconds <= 0
          ? ''
          : song.durationSeconds.toString(),
    );

    if (ttml == null || ttml.trim().isEmpty) {
      return _finalizeTtmlResult(
        songPath,
        lrcRedFailure ??
            const TtmlSaveResult.failure(
              TtmlSaveFailure.notFound,
              'No se encontró TTML en lrc.red ni en Lyrics+.',
            ),
      );
    }

    final remoteIsrc = KpoeRemoteService.extractIsrc(ttml);
    if (!LocalIsrcReader.matches(localIsrc, remoteIsrc)) {
      if (LocalIsrcReader.isMismatch(localIsrc, remoteIsrc)) {
        print('Lyrics+ TTML rejected: ISRC mismatch (${song.title})');
        return _finalizeTtmlResult(
          songPath,
          const TtmlSaveResult.failure(
            TtmlSaveFailure.isrcMismatch,
            'La letra encontrada pertenece a otra grabación (ISRC distinto).',
          ),
        );
      }
      print('Lyrics+ TTML rejected: ISRC unverified (${song.title})');
      return _finalizeTtmlResult(
        songPath,
        const TtmlSaveResult.failure(
          TtmlSaveFailure.isrcUnverified,
          _isrcUnverifiedMessage,
        ),
      );
    }

    final converted = KpoeRemoteService.convertKpoeJsonToTtml(
      ttml,
      title: song.title,
      artist: song.artist,
    );

    if (!hasTtmlTiming(converted)) {
      print('Lyrics+ TTML rejected: no timing (${song.title})');
      return _finalizeTtmlResult(
        songPath,
        const TtmlSaveResult.failure(
          TtmlSaveFailure.untimed,
          'La letra disponible no está sincronizada.',
        ),
      );
    }

    if (!isTtmlTimingCompatible(converted, song.durationSeconds)) {
      print(
        'Lyrics+ TTML rejected: timing does not match song duration '
        '(${song.title})',
      );
      return _finalizeTtmlResult(
        songPath,
        const TtmlSaveResult.failure(
          TtmlSaveFailure.timingMismatch,
          'El TTML encontrado no coincide con la duración de la canción.',
        ),
      );
    }

    return _finalizeTtmlResult(
      songPath,
      await _saveTTMLContent(songPath, song, converted),
    );
  }

  /// Intenta obtener y guardar el TTML desde lrc.red.
  ///
  /// Devuelve `saved: true` si se guardó, un `failure` si falló, o ambos en
  /// `false`/`null` si lrc.red no tenía TTML para la canción.
  static Future<({bool saved, TtmlSaveResult? failure})> _trySaveLrcRedTtml(
    String songPath,
    Song song,
    String localIsrc,
  ) async {
    try {
      final lrcRedTtml = await LrcRedService.fetchTtmlForSong(
        title: song.title,
        artist: song.artist,
        album: song.album,
        durationSeconds: song.durationSeconds,
        isrc: localIsrc,
      );

      if (lrcRedTtml == null || lrcRedTtml.trim().isEmpty) {
        return (saved: false, failure: null);
      }

      final normalized = KpoeRemoteService.normalizeTtml(lrcRedTtml);
      if (!hasTtmlTiming(normalized)) {
        print('lrc.red TTML rejected: no timing (${song.title})');
        return (
          saved: false,
          failure: const TtmlSaveResult.failure(
            TtmlSaveFailure.untimed,
            'La letra disponible no está sincronizada.',
          ),
        );
      }
      if (!isTtmlTimingCompatible(normalized, song.durationSeconds)) {
        print(
          'lrc.red TTML rejected: timing does not match song duration '
          '(${song.title})',
        );
        return (
          saved: false,
          failure: const TtmlSaveResult.failure(
            TtmlSaveFailure.timingMismatch,
            'El TTML encontrado no coincide con la duración de la canción.',
          ),
        );
      }

      final result = await _saveTTMLContent(
        songPath,
        song,
        normalized,
        requireSpans: false,
        addSpanSpaces: true,
      );
      if (result.saved) return (saved: true, failure: null);
      return (saved: false, failure: result);
    } catch (e) {
      print('lrc.red TTML error: $e');
      return (
        saved: false,
        failure: TtmlSaveResult.failure(
          TtmlSaveFailure.network,
          e.toString(),
        ),
      );
    }
  }

  static Future<bool> saveTTMLForSong(
    String songPath,
    Song song, {
    bool ignoreMissCache = false,
  }) async =>
      (await saveTTMLForSongResult(
        songPath,
        song,
        ignoreMissCache: ignoreMissCache,
      )).saved;

  /// Busca letras sincronizadas por palabra/TTML en los proveedores manuales.
  static Future<List<WordSyncResult>> searchWordSynced({
    required String title,
    required String artist,
    String album = '',
    int durationSeconds = 0,
    String isrc = '',
    WordSyncStats? stats,
  }) {
    return WordSyncProviders.search(
      WordSyncQuery(
        title: title,
        artist: artist,
        album: album,
        durationSec: durationSeconds,
        isrc: isrc,
      ),
      stats: stats,
    );
  }

  /// Valida y guarda un resultado manual de TTML o Enhanced LRC como `.ttml`.
  /// Nunca escribe un archivo `.lrc` (reservado exclusivamente a LRCLib).
  static Future<TtmlSaveResult> saveManualTtml(
    String songPath,
    Song song,
    WordSyncResult result, {
    bool overwrite = false,
    Future<bool> Function()? permissionCheck,
  }) async {
    final hasPermission =
        await (permissionCheck ?? AppPermissions.hasStorageWriteAccess)();
    if (!hasPermission) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.permissionDenied,
        _permissionMessage,
      );
    }

    final localIsrc = await LocalIsrcReader.read(songPath);
    if (LocalIsrcReader.isMismatch(localIsrc, result.isrc)) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.isrcMismatch,
        'La letra seleccionada pertenece a otra grabación (ISRC distinto).',
      );
    }

    final rawTtml = result.format == WordSyncFormat.elrc
        ? WordSyncProviders.elrcToTtml(
            result.content,
            title: song.title,
            artist: song.artist,
          )
        : result.content;

    if (rawTtml.trim().isEmpty) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.untimed,
        'La letra seleccionada no contiene marcas de tiempo válidas.',
      );
    }

    final normalized = KpoeRemoteService.normalizeTtml(rawTtml);

    if (!hasTtmlTiming(normalized)) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.untimed,
        'La letra disponible no está sincronizada.',
      );
    }

    if (!_isValidTtml(normalized)) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.invalidTtml,
        'El TTML seleccionado no es válido.',
      );
    }

    if (!isTtmlTimingCompatible(normalized, song.durationSeconds)) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.timingMismatch,
        'El TTML seleccionado no coincide con la duración de la canción.',
      );
    }

    final ttmlFile = File(_ttmlPathFor(songPath));
    if (!overwrite && await ttmlFile.exists()) {
      return const TtmlSaveResult.failure(
        TtmlSaveFailure.storage,
        'Ya existe un archivo .ttml para esta canción.',
      );
    }

    final requireSpans = result.format == WordSyncFormat.elrc
        ? WordSyncProviders.hasWordTags(result.content)
        : false;

    final saveResult = await _saveTTMLContent(
      songPath,
      song,
      normalized,
      requireSpans: requireSpans,
      addSpanSpaces: true,
      overwrite: overwrite,
    );
    if (saveResult.saved) {
      await TtmlMissCache.clear(songPath);
    }
    return saveResult;
  }

  static Future<void> deleteTtmlForSong(String songPath) async {
    if (!await AppPermissions.hasStorageWriteAccess()) {
      throw FileSystemException(_permissionMessage, _ttmlPathFor(songPath));
    }
    final ttmlFile = File(_ttmlPathFor(songPath));
    if (await ttmlFile.exists()) {
      await ttmlFile.delete();
    }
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
