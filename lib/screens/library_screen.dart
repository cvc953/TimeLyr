import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:timelyr/utils/artwork_cache.dart';
import '../widgets/gradient_background.dart';
import '../services/file_service.dart';
import '../services/metadata_reader.dart';
import '../services/lyrics_service.dart';
import '../utils/lyrics_utils.dart';
import '../models/song.dart';
import 'lyrics_viewer.dart';
import 'dart:typed_data';
import '../services/download_manager.dart';
import '../services/local_notification_service.dart';
import '../services/notifications_settings.dart';
import 'package:path/path.dart' as p;
import 'package:timelyr/theme/app_theme.dart';
import 'package:timelyr/utils/view_settings.dart';
import 'package:timelyr/widgets/alphabet_scroller.dart';

enum LyricFilter { all, noLyrics, lrcOnly, ttmlReady }

enum SongLyricState { noLyrics, lrcOnly, ttmlReady }

class _LyricStatus {
  final bool hasLrc;
  final bool hasTtml;
  final bool wordSyncedLrc;

  const _LyricStatus({
    required this.hasLrc,
    required this.hasTtml,
    this.wordSyncedLrc = false,
  });
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<Song> allSongs = [];
  List<Song> filteredSongs = [];
  bool downloadingAll = false;
  Set<String> downloadingSongs = {};
  final Set<String> _downloadingTtml = {};
  final Map<String, Uint8List?> artworkCache = {};
  final Set<String> _artworkLoading = {};
  final Map<String, _LyricStatus> _lyricStatusByPath = {};
  final Map<String, String> _searchBlobByPath = {};
  final dm = DownloadManager.instance;
  double ttmlProgress = 0.0;
  LyricFilter _lyricFilter = LyricFilter.all;
  String? _albumFilter;
  String? _artistFilter;
  String? _genreFilter;
  int? _yearFilter;
  static const double _rowExtent = 105.0; // fixed row height: exact letter jumps
  final Map<String, int> _letterFirstIndex = {};
  String? _bubbleLetter;
  Timer? _bubbleTimer;
  String _searchQuery = '';
  Timer? _searchDebounce;
  int _lyricStatusRefreshRequestId = 0;

  @override
  void dispose() {
    _librarySub?.cancel();
    _searchDebounce?.cancel();
    _bubbleTimer?.cancel();
    ViewSettings.statusTags.removeListener(_onViewSettingsChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    allSongs = FileService.librarySongs;
    filteredSongs = List.from(allSongs);
    filteredSongs.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    _rebuildLetterIndex();
    ViewSettings.statusTags.addListener(_onViewSettingsChanged);
    _refreshSearchCache(allSongs);
    unawaited(_refreshLyricStatusCache(allSongs, reapplyFilters: true));
    // Escuchar cambios en la librería (p. ej. watcher en background)
    _librarySub = FileService.libraryUpdateController.stream.listen((_) {
      allSongs = FileService.librarySongs;
      _refreshSearchCache(allSongs);
      _applyFilters();
      unawaited(_refreshLyricStatusCache(allSongs, reapplyFilters: true));
    });
  }

  StreamSubscription<void>? _librarySub;

  SongLyricState _songLyricState(_LyricStatus status) {
    if (status.hasTtml || status.wordSyncedLrc) {
      return SongLyricState.ttmlReady;
    }
    if (status.hasLrc) {
      return SongLyricState.lrcOnly;
    }
    return SongLyricState.noLyrics;
  }

  Future<_LyricStatus> _buildLyricStatus(Song song) async {
    final file = File(song.path);
    final filename = p.basenameWithoutExtension(file.path);
    final lrcFile = File("${file.parent.path}/$filename.lrc");
    final ttmlFile = File("${file.parent.path}/$filename.ttml");

    final hasLrc = await lrcFile.exists();
    final wordSyncedLrc = hasLrc && await _lrcHasWordTags(lrcFile);

    return _LyricStatus(
      hasLrc: hasLrc,
      hasTtml: await ttmlFile.exists(),
      wordSyncedLrc: wordSyncedLrc,
    );
  }

  /// True for "Enhanced LRC" (word-timed) files: <mm:ss.xx> tags near the top.
  Future<bool> _lrcHasWordTags(File file) async {
    try {
      final handle = await file.open();
      try {
        final bytes = await handle.read(4096);
        return hasWordTags(String.fromCharCodes(bytes));
      } finally {
        await handle.close();
      }
    } catch (_) {
      return false;
    }
  }

  void _refreshSearchCache(List<Song> songs) {
    _searchBlobByPath.clear();
    for (final song in songs) {
      _searchBlobByPath[song.path] =
          "${song.title} ${getPrimaryArtist(song.artist)} ${song.album} "
                  "${song.genre} ${song.year > 0 ? song.year : ''}"
              .toLowerCase();
    }
  }

  Future<void> _refreshLyricStatusCache(
    List<Song> songs, {
    bool reapplyFilters = false,
  }) async {
    final requestId = ++_lyricStatusRefreshRequestId;
    final statusEntries = await Future.wait(
      songs.map((song) async {
        final status = await _buildLyricStatus(song);
        return MapEntry(song.path, status);
      }),
    );

    if (!mounted || requestId != _lyricStatusRefreshRequestId) {
      return;
    }

    _lyricStatusByPath
      ..clear()
      ..addEntries(statusEntries);

    if (reapplyFilters) {
      _applyFilters();
    }
  }

  Future<void> _queueArtworkLoad(Song song) async {
    if (artworkCache.containsKey(song.path) ||
        _artworkLoading.contains(song.path)) {
      return;
    }

    _artworkLoading.add(song.path);

    try {
      // Primero intentar desde el caché de disco
      Uint8List? artwork = await ArtworkCache.load(song.path);

      if (artwork == null) {
        // Extraer del archivo de audio directamente
        final metadata = await MetadataReader.getMetadata(song.path);
        if (metadata != null && metadata['artwork'] is Uint8List) {
          artwork = metadata['artwork'] as Uint8List;
          // Guardar en caché de disco para la próxima vez
          await ArtworkCache.save(song.path, artwork);
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        artworkCache[song.path] = artwork;
      });
    } catch (e) {
      // Silenciar errores individuales para no bloquear la carga
      if (!mounted) {
        return;
      }

      setState(() {
        artworkCache[song.path] = null;
      });
    } finally {
      _artworkLoading.remove(song.path);
    }
  }

  void filterSongs(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || _searchQuery == query) {
        return;
      }

      _searchQuery = query;
      _applyFilters();
    });
  }

  void _applyFilters() {
    final normalizedQuery = _searchQuery.toLowerCase();
    setState(() {
      filteredSongs = allSongs.where((song) {
        final lyricStatus =
            _lyricStatusByPath[song.path] ??
            const _LyricStatus(hasLrc: false, hasTtml: false);

        final searchBlob = _searchBlobByPath[song.path] ?? '';
        final bool matchesQuery =
            normalizedQuery.isEmpty || searchBlob.contains(normalizedQuery);

        bool matchesLyricFilter = true;
        final songState = _songLyricState(lyricStatus);
        switch (_lyricFilter) {
          case LyricFilter.ttmlReady:
            matchesLyricFilter = songState == SongLyricState.ttmlReady;
            break;
          case LyricFilter.lrcOnly:
            matchesLyricFilter = songState == SongLyricState.lrcOnly;
            break;
          case LyricFilter.noLyrics:
            matchesLyricFilter = songState == SongLyricState.noLyrics;
            break;
          case LyricFilter.all:
            matchesLyricFilter = true;
            break;
        }

        if (_albumFilter != null && song.album.trim() != _albumFilter) {
          return false;
        }
        if (_artistFilter != null &&
            getPrimaryArtist(song.artist).trim() != _artistFilter) {
          return false;
        }
        if (_genreFilter != null && song.genre != _genreFilter) {
          return false;
        }
        if (_yearFilter != null && song.year != _yearFilter) {
          return false;
        }

        return matchesQuery && matchesLyricFilter;
      }).toList()
        ..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      _rebuildLetterIndex();
    });
  }

  void _onViewSettingsChanged() {
    if (!mounted) return;
    _applyFilters();
  }

  static String _bucketOf(String title) {
    final t = title.trim();
    if (t.isEmpty) return '#';
    final c = t[0].toUpperCase();
    return RegExp(r'^[A-Z]$').hasMatch(c) ? c : '#';
  }

  void _rebuildLetterIndex() {
    _letterFirstIndex.clear();
    for (var i = 0; i < filteredSongs.length; i++) {
      _letterFirstIndex.putIfAbsent(_bucketOf(filteredSongs[i].title), () => i);
    }
  }

  Future<void> _refreshLibrary() async {
    allSongs = FileService.librarySongs;
    _refreshSearchCache(allSongs);
    _applyFilters();
    await _refreshLyricStatusCache(allSongs, reapplyFilters: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Biblioteca actualizada.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _jumpToLetter(String letter) {
    if (filteredSongs.isEmpty) return;
    final letters = AlphabetScroller.letters;
    int? index;
    for (var i = letters.indexOf(letter); i < letters.length; i++) {
      index = _letterFirstIndex[letters[i]];
      if (index != null) break;
    }
    index ??= filteredSongs.length - 1;

    final controller = PrimaryScrollController.of(context);
    if (controller.hasClients) {
      final target = (index * _rowExtent).clamp(
        0.0,
        controller.position.maxScrollExtent,
      );
      controller.jumpTo(target);
    }
    _bubbleTimer?.cancel();
    setState(() => _bubbleLetter = letter);
  }

  void _hideBubbleSoon() {
    _bubbleTimer?.cancel();
    _bubbleTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _bubbleLetter = null);
    });
  }

  Future<void> downloadOne(Song song) async {
    if (downloadingSongs.contains(song.path) ||
        _downloadingTtml.contains(song.path)) {
      return;
    }

    setState(() {
      downloadingSongs.add(song.path);
    });

    final result = await LyricsService.downloadAndSaveResult(song);

    setState(() {
      downloadingSongs.remove(song.path);
    });

    if (!result.saved) {
      if (!mounted) {
        return;
      }
      final message =
          result.failure == LyricsFetchFailure.network ||
              result.failure == LyricsFetchFailure.permissionDenied
          ? (result.message ??
                "Error técnico al descargar letras. Verificá tu conexión e intentá de nuevo.")
          : "No se encontró letra para ${song.title}";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      return;
    }

    _lyricStatusByPath[song.path] = await _buildLyricStatus(song);
    _applyFilters();
  }

  Future<void> _downloadTtmlOnly(Song song) async {
    if (_downloadingTtml.contains(song.path) ||
        downloadingSongs.contains(song.path) ||
        dm.isRunning) {
      return;
    }

    setState(() {
      _downloadingTtml.add(song.path);
    });

    bool saved = false;
    try {
      saved = await FileService.saveTTMLForSong(
        song.path,
        song,
        ignoreMissCache: true,
      );
    } catch (_) {
      saved = false;
    } finally {
      if (mounted) {
        setState(() {
          _downloadingTtml.remove(song.path);
        });
      } else {
        _downloadingTtml.remove(song.path);
      }
    }

    _lyricStatusByPath[song.path] = await _buildLyricStatus(song);
    if (!mounted) return;
    _applyFilters();

    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("No se encontró TTML para ${song.title}")),
      );
    }
  }

  Future<void> downloadPool(List<Song> songs, int poolSize) async {
    final pending = List<Song>.from(songs);

    // tareas activas
    final active = <Future>[];

    // contador para actualizar progreso
    int completed = 0;

    Future<void> startTask(Song song) async {
      setState(() {
        downloadingSongs.add(song.path);
      });

      await LyricsService.downloadAndSave(song);

      setState(() {
        downloadingSongs.remove(song.path);
      });

      completed++;

      setState(() {
        dm.progress = completed / songs.length;
      });
    }

    while (pending.isNotEmpty || active.isNotEmpty) {
      // Llenar el pool con máximo poolSize descargas
      while (pending.isNotEmpty && active.length < poolSize) {
        final song = pending.removeAt(0);
        final task = startTask(song);
        active.add(task);

        // Cuando termine → eliminar del pool
        task.whenComplete(() {
          active.remove(task);
        });
      }

      // Esperar 20ms entre ciclos (suave y eficiente)
      await Future.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> downloadAll() async {
    if (downloadingAll) return;

    setState(() {
      downloadingAll = true;
    });

    final listToDownload = filteredSongs.isNotEmpty ? filteredSongs : allSongs;

    // Separar canciones sin LRC (para descargar LRC + TTML) y canciones
    // que ya tienen LRC (para solo intentar descargar/guardar el TTML).
    final listWithoutLrc = listToDownload.where((song) {
      final status =
          _lyricStatusByPath[song.path] ??
          const _LyricStatus(hasLrc: false, hasTtml: false);
      return !status.hasLrc;
    }).toList();
    final listWithLrc = listToDownload.where((song) {
      final status =
          _lyricStatusByPath[song.path] ??
          const _LyricStatus(hasLrc: false, hasTtml: false);
      return status.hasLrc;
    }).toList();

    final totalToDownload = listToDownload.length;
    final notification = LocalNotificationService();
    bool notificationsEnabled = false;
    try {
      notificationsEnabled = await NotificationSettings.isEnabled();
    } catch (_) {
      notificationsEnabled = false;
    }

    Future<void> showProgress(int completed) async {
      if (!notificationsEnabled || totalToDownload == 0) return;
      try {
        await notification.showNotification(
          id: 1,
          progress: completed,
          max: totalToDownload,
        );
      } catch (_) {
        // Un fallo de notificación no debe interrumpir las descargas.
      }
    }

    Future<void> notificationUpdates = Future<void>.value();

    void queueProgress(int completed) {
      if (!notificationsEnabled || totalToDownload == 0) return;
      notificationUpdates = notificationUpdates.then(
        (_) => showProgress(completed),
      );
    }

    // Mostrar la notificación una sola vez al iniciar las descargas.
    if (notificationsEnabled && totalToDownload > 0) {
      try {
        await notification.showNotification(
          id: 1,
          progress: 0,
          max: totalToDownload,
        );
      } catch (_) {
        notificationsEnabled = false;
      }
    }

    // Progreso TTML
    int ttmlCompleted = 0;
    final totalTtml = listWithLrc.length;

    // Escuchar progreso de la descarga de LRC para la barra de la UI.
    final progressSub = DownloadManager().progressStream.listen((p) {
      if (!mounted) return;
      setState(() => dm.progress = p);
    });

    // Descarga LRC (y TTML) para las canciones que no tienen LRC.
    await DownloadManager().downloadAll(
      listWithoutLrc,
      onProgress: (completed, _) => queueProgress(completed),
    );

    // Para las canciones que ya tienen LRC, intentar descargar/guardar solo el TTML.
    try {
      final futures = listWithLrc.map((s) async {
        final result = await FileService.saveTTMLForSong(
          s.path,
          s,
          ignoreMissCache: true,
        );
        ttmlCompleted++;
        if (mounted && totalTtml > 0) {
          setState(() {
            ttmlProgress = ttmlCompleted / totalTtml;
          });
        }
        queueProgress(listWithoutLrc.length + ttmlCompleted);
        return result;
      });
      await Future.wait(futures);
    } catch (_) {}

    await progressSub.cancel();
    await notificationUpdates;
    await showProgress(totalToDownload);

    setState(() {
      downloadingAll = false;
      dm.progress = 0;
    });

    final statusEntries = await Future.wait(
      listToDownload.map((song) async {
        final status = await _buildLyricStatus(song);
        return MapEntry(song.path, status);
      }),
    );
    for (final entry in statusEntries) {
      _lyricStatusByPath[entry.key] = entry.value;
    }
    _applyFilters();

    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Descarga completa.")));
  }

  @override
  Widget build(BuildContext context) {
    return GradientBackground(
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            "Biblioteca",
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        floatingActionButton: floatingActionButton(dm),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  searchBar(),
                  filterBotton(),
                  advancedFiltersButton(),
                  refreshButton(),
                ],
              ),
            ),
            progressbar(dm),
            expandedlist(),
          ],
        ), //progressbar(dm),
      ),
    );
  }

  Widget filterBotton() {
    return IconButton(
      icon: Icon(
        _lyricFilter == LyricFilter.all
            ? Icons.filter_list
            : _lyricFilter == LyricFilter.ttmlReady
            ? Icons.check_circle
            : _lyricFilter == LyricFilter.lrcOnly
            ? Icons.library_music
            : Icons.music_off,
        color: Colors.white,
      ),
      onPressed: () {
        filtermenu();
      },
    );
  }

  bool get _hasAdvancedFilters =>
      _albumFilter != null ||
      _artistFilter != null ||
      _genreFilter != null ||
      _yearFilter != null;

  Widget advancedFiltersButton() {
    return IconButton(
      tooltip: 'Filtros',
      icon: Icon(
        Icons.tune,
        color: _hasAdvancedFilters ? AppTheme.accent : Colors.white,
      ),
      onPressed: _showAdvancedFilters,
    );
  }

  Widget refreshButton() {
    return IconButton(
      tooltip: 'Actualizar',
      icon: const Icon(Icons.refresh, color: Colors.white),
      onPressed: _refreshLibrary,
    );
  }

  Widget _filterDropdown<T>({
    required String label,
    required T? value,
    required List<T> items,
    required String Function(T) text,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          DropdownButton<T?>(
            isExpanded: true,
            value: value,
            dropdownColor: AppTheme.backgroundAlt,
            iconEnabledColor: Colors.white70,
            underline: Container(height: 1, color: Colors.white24),
            style: const TextStyle(color: Colors.white),
            items: [
              DropdownMenuItem<T?>(
                value: null,
                child: const Text('Todos'),
              ),
              ...items.map(
                (item) => DropdownMenuItem<T?>(
                  value: item,
                  child: Text(text(item), overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Future<void> _showAdvancedFilters() async {
    final albums = <String>{};
    final artists = <String>{};
    final genres = <String>{};
    final years = <int>{};
    for (final song in allSongs) {
      final album = song.album.trim();
      if (album.isNotEmpty) albums.add(album);
      final artist = getPrimaryArtist(song.artist).trim();
      if (artist.isNotEmpty) artists.add(artist);
      if (song.genre.isNotEmpty) genres.add(song.genre);
      if (song.year > 0) years.add(song.year);
    }
    final albumList = albums.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final artistList = artists.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final genreList = genres.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final yearList = years.toList()..sort((a, b) => b.compareTo(a));

    String? album = _albumFilter;
    String? artist = _artistFilter;
    String? genre = _genreFilter;
    int? year = _yearFilter;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Filtros',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setSheetState(() {
                            album = null;
                            artist = null;
                            genre = null;
                            year = null;
                          }),
                          child: const Text(
                            'Limpiar',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ],
                    ),
                    _filterDropdown<String>(
                      label: 'Álbum',
                      value: album,
                      items: albumList,
                      text: (v) => v,
                      onChanged: (v) => setSheetState(() => album = v),
                    ),
                    _filterDropdown<String>(
                      label: 'Artista',
                      value: artist,
                      items: artistList,
                      text: (v) => v,
                      onChanged: (v) => setSheetState(() => artist = v),
                    ),
                    _filterDropdown<String>(
                      label: 'Género',
                      value: genre,
                      items: genreList,
                      text: (v) => v,
                      onChanged: (v) => setSheetState(() => genre = v),
                    ),
                    _filterDropdown<int>(
                      label: 'Año',
                      value: year,
                      items: yearList,
                      text: (v) => v.toString(),
                      onChanged: (v) => setSheetState(() => year = v),
                    ),
                    if (genreList.isEmpty && yearList.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Aún no hay datos de género o año. Usá Más > Escanear música para cargarlos.',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accent,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Aplicar'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (!mounted) {
      return;
    }
    _albumFilter = album;
    _artistFilter = artist;
    _genreFilter = genre;
    _yearFilter = year;
    _applyFilters();
  }

  Widget floatingActionButton(DownloadManager dm) {
    return FloatingActionButton(
      onPressed: dm.isRunning ? null : downloadAll,
      backgroundColor: AppTheme.accent,
      child: Icon(
        dm.isRunning ? Icons.downloading : Icons.download,
        color: Colors.white,
      ),
    );
  }

  Widget searchBar() {
    return Expanded(
      flex: 3,
      child: TextField(
        onChanged: filterSongs,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: "Buscar canción, artista, álbum, género o año...",
          hintStyle: const TextStyle(color: Colors.white54),
          filled: true,
          fillColor: Colors.white12,
          prefixIcon: const Icon(Icons.search, color: Colors.white70),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
        ),
      ),
    );
  }

  void filtermenu() {
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width - 80,
        kToolbarHeight + 8,
        0,
        0,
      ),
      color: AppTheme.background,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      items: [
        PopupMenuItem<LyricFilter>(
          value: LyricFilter.all,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text("Todas", style: TextStyle(color: Colors.white)),
          ),
        ),
        PopupMenuItem<LyricFilter>(
          value: LyricFilter.ttmlReady,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              "Sincronizada por palabra",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
        PopupMenuItem<LyricFilter>(
          value: LyricFilter.lrcOnly,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              "Sincronizada por línea",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
        PopupMenuItem<LyricFilter>(
          value: LyricFilter.noLyrics,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              "Sin descargar",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    ).then((LyricFilter? selectedFilter) {
      if (selectedFilter != null && selectedFilter != _lyricFilter) {
        _lyricFilter = selectedFilter;
        // Refiltrar con el mismo query para aplicar el nuevo filtro
        _applyFilters();
      }
    });
  }

  Widget progressbar(DownloadManager dm) {
    return Column(
      children: [
        // BUSCADOR

        // PROGRESO GLOBAL
        if (dm.isRunning)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(
              value: dm.progress,
              color: Colors.greenAccent,
              backgroundColor: Colors.white24,
              borderRadius: BorderRadius.circular(10),
            ),
          ),

        const SizedBox(height: 5),

        // LISTA FILTRADA
      ],
    );
  }

  Widget expandedlist() {
    return Expanded(
      child: filteredSongs.isEmpty
          ? const Center(
              child: Text(
                "No se encontraron canciones.",
                style: TextStyle(color: Colors.white70),
              ),
            )
          : Stack(
              children: [
                songlist(),
                Positioned(
                  right: 2,
                  top: 0,
                  bottom: 0,
                  child: AlphabetScroller(
                    onLetter: _jumpToLetter,
                    onEnd: _hideBubbleSoon,
                  ),
                ),
                if (_bubbleLetter != null)
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        _bubbleLetter!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget scrollbar() {
    final primary = PrimaryScrollController.of(context);

    return Scrollbar(
      controller: primary,
      //controller: _scrollController,
      thumbVisibility: true,
      thickness: 7,
      interactive: true,
      radius: Radius.circular(10),
      child: RepaintBoundary(child: songlist()),
    );
  }

  Widget songlist() {
    final primary = PrimaryScrollController.of(context);

    return ListView.builder(
      //controller: _scrollController,
      controller: primary,
      physics: const BouncingScrollPhysics(),
      itemCount: filteredSongs.length,
      itemExtent: _rowExtent,
      padding: const EdgeInsets.only(right: 18),
      itemBuilder: (_, i) {
        final song = filteredSongs[i];

        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => LyricsViewer(song: song)),
            );
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(18),
            ),
            child: songitem(song),
          ),
        );
      },
    );
  }

  Widget songitem(Song filteredSongs) {
    final song = filteredSongs;
    final lyricStatus =
        _lyricStatusByPath[song.path] ??
        const _LyricStatus(hasLrc: false, hasTtml: false);
    final songState = _songLyricState(lyricStatus);
    unawaited(_queueArtworkLoad(song));

    return Row(
      children: [
        // Portada
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          //Hero(
          //tag: song.path,
          child: artworkCache[song.path] != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    artworkCache[song.path]!,
                    height: 65,
                    width: 65,
                    fit: BoxFit.cover,
                  ),
                )
              : Container(
                  height: 65,
                  width: 65,
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.music_note,
                    color: Colors.white70,
                    size: 32,
                  ),
                ),
          //),
        ),

        const SizedBox(width: 14),

        // Título y Artista
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "${song.artist} • ${song.album}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  height: 1.1,
                ),
              ),
              if (ViewSettings.statusTags.value) ...[
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildLyricStateChip(songState),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(width: 12),

        // Estado por tipo: LRC y TTML. Si falta uno, se muestra su descarga.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildLyricTypeIcon(
              present: lyricStatus.hasLrc,
              icon: Icons.lyrics,
              color: Colors.amberAccent,
              label: 'LRC',
              downloading:
                  downloadingSongs.contains(song.path) || dm.isRunning,
              onDownload: () => downloadOne(song),
            ),
            _buildLyricTypeIcon(
              present: lyricStatus.hasTtml,
              icon: Icons.subtitles,
              color: Colors.greenAccent,
              label: 'TTML',
              downloading:
                  downloadingSongs.contains(song.path) ||
                  _downloadingTtml.contains(song.path) ||
                  dm.isRunning,
              onDownload: () => _downloadTtmlOnly(song),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLyricTypeIcon({
    required bool present,
    required IconData icon,
    required Color color,
    required String label,
    required bool downloading,
    required VoidCallback onDownload,
  }) {
    if (present) {
      return SizedBox(
        width: 32,
        height: 32,
        child: Center(
          child: Tooltip(
            message: '$label descargado',
            child: Icon(icon, color: color, size: 24),
          ),
        ),
      );
    }

    if (downloading) {
      return const SizedBox(
        width: 32,
        height: 32,
        child: Padding(
          padding: EdgeInsets.all(5),
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: Colors.white,
          ),
        ),
      );
    }

    return SizedBox(
      width: 32,
      height: 32,
      child: IconButton(
        onPressed: onDownload,
        tooltip: 'Descargar $label',
        padding: EdgeInsets.zero,
        iconSize: 24,
        icon: const Icon(Icons.download, color: Colors.white70),
      ),
    );
  }

  Widget _buildLyricStateChip(SongLyricState state) {
    switch (state) {
      case SongLyricState.ttmlReady:
        return _stateChip(
          label: 'Sincronizada por palabra',
          color: Colors.greenAccent,
        );
      case SongLyricState.lrcOnly:
        return _stateChip(
          label: 'Sincronizada por línea',
          color: Colors.amberAccent,
        );
      case SongLyricState.noLyrics:
        return _stateChip(
          label: 'Sin descargar',
          color: Colors.white60,
        );
    }
  }

  Widget _stateChip({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 10,
          height: 1.1,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
