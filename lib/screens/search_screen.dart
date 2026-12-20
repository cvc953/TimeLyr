import 'package:flutter/material.dart';
import 'package:timelyr/models/lyric_result.dart';
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/local_isrc_reader.dart';
import 'package:timelyr/services/lrclib_service.dart';
import 'package:timelyr/services/word_sync_providers.dart';
import 'package:timelyr/widgets/gradient_background.dart';
import 'lyric_preview_screen.dart';
import 'ttml_preview_screen.dart';
import '../models/song.dart';
import 'package:timelyr/theme/app_theme.dart';

enum SearchMode { lrc, ttml }

class SearchScreen extends StatefulWidget {
  final String initialTitle;
  final String initialArtist;
  final String initialAlbum;
  final Song song;
  const SearchScreen({
    super.key,
    this.initialTitle = "",
    this.initialArtist = "",
    this.initialAlbum = "",
    required this.song,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController titleController = TextEditingController();
  final TextEditingController albumController = TextEditingController();
  final TextEditingController artistController = TextEditingController();

  bool isSearching = false;
  //String? _lyric;
  String? _error;
  List<LyricResult> results = [];
  SearchMode _mode = SearchMode.lrc;
  List<WordSyncResult> _wordResults = [];
  String _ttmlTitle = '';
  String _ttmlArtist = '';

  @override
  void initState() {
    super.initState();
    titleController.text = widget.initialTitle;
    albumController.text = widget.initialAlbum;
    artistController.text = widget.initialArtist;
  }

  @override
  void dispose() {
    titleController.dispose();
    albumController.dispose();
    artistController.dispose();
    super.dispose();
  }

  Future<void> _onSearchTtml(String title, String artist, String album) async {
    if (title.isEmpty || artist.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Ingresa título y artista para buscar TTML."),
        ),
      );
      return;
    }

    setState(() {
      isSearching = true;
      results = [];
      _wordResults = [];
      _error = null;
    });

    try {
      // Solo usar la duración y el ISRC locales cuando coinciden con la canción.
      final sameAsSong =
          title == widget.initialTitle.trim() &&
          artist == widget.initialArtist.trim();
      final isrc = sameAsSong
          ? await LocalIsrcReader.read(widget.song.path)
          : '';
      final stats = WordSyncStats();

      final found = await FileService.searchWordSynced(
        title: title,
        artist: artist,
        album: album,
        durationSeconds: sameAsSong ? widget.song.durationSeconds : 0,
        isrc: isrc,
        stats: stats,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        if (found.isEmpty) {
          _error = stats.reachedServer
              ? "No se encontraron letras TTML para los criterios dados."
              : "No se pudo conectar con los servidores de letras. Revisa tu conexión e inténtalo de nuevo.";
        } else {
          _wordResults = found;
          _ttmlTitle = title;
          _ttmlArtist = artist;
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error =
            "Ocurrió un error durante la búsqueda. Revisa tu conexión e inténtalo de nuevo.";
      });
    } finally {
      if (mounted) {
        setState(() {
          isSearching = false;
        });
      }
    }
  }

  Future<void> _onSearch() async {
    if (isSearching) {
      return;
    }
    final title = titleController.text.trim();
    final artist = artistController.text.trim();
    final album = albumController.text.trim();

    if (_mode == SearchMode.ttml) {
      await _onSearchTtml(title, artist, album);
      return;
    }

    if (title.isEmpty && artist.isEmpty && album.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Por favor ingrese al menos un campo para buscar."),
        ),
      );
      return;
    }
    setState(() {
      isSearching = true;
      results = [];
      _wordResults = [];
      _error = null;
    });

    try {
      final lrcList = await LRCLibService.getManualLyrics(
        artist: artist,
        title: title,
        album: album,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        if (lrcList.isEmpty) {
          _error = "No se encontraron letras para los criterios dados.";
        } else {
          results = lrcList;
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _error =
            "Ocurrió un error durante la búsqueda. Verificá tu conexión e intentá de nuevo.";
      });
    } finally {
      if (mounted) {
        setState(() {
          isSearching = false;
        });
      }
    }
  }

  String formatDuration(double seconds) {
    final int total = seconds.floor();
    final int minutes = total ~/ 60;
    final int remaining = total % 60;

    return "$minutes:${remaining.toString().padLeft(2, '0')}";
  }

  bool _isResultWordSynced(WordSyncResult result) =>
      result.format == WordSyncFormat.elrc
      ? WordSyncProviders.hasWordTags(result.content)
      : WordSyncProviders.ttmlIsWordLevel(result.content);

  @override
  Widget build(BuildContext context) {
    return GradientBackground(
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            "Busqueda Manual",
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),

        body: ListView(
          children: [
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: SegmentedButton<SearchMode>(
                segments: const [
                  ButtonSegment<SearchMode>(
                    value: SearchMode.lrc,
                    label: Text("LRC"),
                    icon: Icon(Icons.lyrics),
                  ),
                  ButtonSegment<SearchMode>(
                    value: SearchMode.ttml,
                    label: Text("TTML"),
                    icon: Icon(Icons.graphic_eq),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) {
                  setState(() {
                    _mode = selection.first;
                    results = [];
                    _wordResults = [];
                    _error = null;
                  });
                },
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  selectedForegroundColor: Colors.white,
                  selectedBackgroundColor: AppTheme.accent.withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: TextField(
                controller: titleController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _onSearch(),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: "Titulo",
                  hintStyle: const TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: Colors.white12,
                  prefixIcon: const Icon(Icons.music_note, color: Colors.white),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: TextField(
                controller: artistController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _onSearch(),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: "Artista",
                  hintStyle: const TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: Colors.white12,
                  prefixIcon: const Icon(Icons.person, color: Colors.white),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: TextField(
                controller: albumController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _onSearch(),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: "Album",
                  hintStyle: const TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: Colors.white12,
                  prefixIcon: const Icon(Icons.album, color: Colors.white),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: ElevatedButton(
                onPressed: isSearching ? null : _onSearch,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.accent,
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 20,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
                child: isSearching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        "Buscar",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
            if (!isSearching && results.isNotEmpty)
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: results.length,
                itemBuilder: (context, i) {
                  final item = results[i];

                  return Card(
                    color: Colors.white10,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
                      title: Text(
                        item.title.isNotEmpty ? item.title : "Sin título",
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        "${item.artist} • ${item.album.isNotEmpty ? item.album : 'Sin álbum'} • ${formatDuration(item.durationSeconds)}",

                        style: const TextStyle(color: Colors.white70),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: Colors.white,
                      ),
                      onTap: () async {
                        final selected = await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LyricPreviewScreen(
                              result: item,
                              song: widget.song,
                            ),
                          ),
                        );
                        if (selected != null && context.mounted) {
                          Navigator.pop(context, selected);
                        }
                      },
                    ),
                  );
                },
              ),
            if (!isSearching && _wordResults.isNotEmpty)
              for (final wordResult in _wordResults)
                Builder(
                  builder: (context) {
                    final wordSynced = _isResultWordSynced(wordResult);
                    final badgeColor =
                        wordSynced ? AppTheme.accent : Colors.orange;
                    final formatLabel = wordResult.format == WordSyncFormat.ttml
                        ? 'TTML'
                        : 'Enhanced LRC → TTML';

                    return Card(
                      color: Colors.white10,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 6,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                wordResult.source,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    wordSynced
                                        ? Icons.graphic_eq
                                        : Icons.subject,
                                    color: Colors.white,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    wordSynced ? "Por palabra" : "Por línea",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          "$_ttmlTitle • $_ttmlArtist • $formatLabel",
                          style: const TextStyle(color: Colors.white70),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: Colors.white,
                        ),
                        onTap: () async {
                          final saved = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TtmlPreviewScreen(
                                result: wordResult,
                                song: widget.song,
                                title: _ttmlTitle,
                                artist: _ttmlArtist,
                              ),
                            ),
                          );
                          if (saved == true && context.mounted) {
                            Navigator.pop(context, true);
                          }
                        },
                      ),
                    );
                  },
                ),
            if (!isSearching &&
                results.isEmpty &&
                _wordResults.isEmpty &&
                _error != null)
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 20,
                ),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
