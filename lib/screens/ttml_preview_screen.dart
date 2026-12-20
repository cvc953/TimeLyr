import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:timelyr/services/file_service.dart';
import 'package:timelyr/services/kpoe_remote_service.dart';
import 'package:timelyr/services/word_sync_providers.dart';
import 'package:timelyr/theme/app_theme.dart';
import 'package:timelyr/utils/lyrics_utils.dart';

import '../models/song.dart';

/// Vista previa de un resultado TTML o Enhanced LRC encontrado en la búsqueda
/// manual. Devuelve `true` si se guardó el archivo `.ttml`.
class TtmlPreviewScreen extends StatefulWidget {
  final WordSyncResult result;
  final Song song;
  final String title;
  final String artist;

  const TtmlPreviewScreen({
    super.key,
    required this.result,
    required this.song,
    required this.title,
    required this.artist,
  });

  @override
  State<TtmlPreviewScreen> createState() => _TtmlPreviewScreenState();
}

class _TtmlPreviewScreenState extends State<TtmlPreviewScreen> {
  static final RegExp _paragraphRe = RegExp(
    r'<p\b[^>]*>([\s\S]*?)<\/p>',
    dotAll: true,
    caseSensitive: false,
  );
  static final RegExp _bgAttrRe = RegExp(
    r'''\bttm:role\s*=\s*["']x-bg["']''',
    caseSensitive: false,
  );
  static final RegExp _lrcPrefixRe = RegExp(r'^\[[^\]]*\]');

  bool _saving = false;

  bool get _isElrc => widget.result.format == WordSyncFormat.elrc;

  bool get _wordSynced => _isElrc
      ? WordSyncProviders.hasWordTags(widget.result.content)
      : WordSyncProviders.ttmlIsWordLevel(widget.result.content);

  String get _previewText {
    if (_isElrc) {
      return cleanLyricsForDisplay(widget.result.content);
    }

    final matches = _paragraphRe.allMatches(widget.result.content).toList();
    if (matches.isEmpty) {
      final lrc = KpoeRemoteService.convertTtmlToLrc(widget.result.content);
      return cleanLyricsForDisplay(lrc);
    }

    final out = <String>[];
    for (final m in matches) {
      final pBlock = m.group(0) ?? '';
      final isBg = _bgAttrRe.hasMatch(pBlock);
      final lrc = KpoeRemoteService.convertTtmlToLrc(pBlock);
      final text = lrc
          .split('\n')
          .map((line) => line.replaceFirst(_lrcPrefixRe, '').trim())
          .where((line) => line.isNotEmpty)
          .join(' ')
          .trim();
      if (text.isEmpty) continue;
      out.add(isBg ? '   ($text)' : text);
    }
    return out.join('\n').trim();
  }

  Future<void> _save() async {
    final file = File(widget.song.path);
    final base = p.basenameWithoutExtension(file.path);
    final target = File("${file.parent.path}/$base.ttml");

    if (target.existsSync()) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppTheme.backgroundAlt,
          title: const Text(
            "Reemplazar TTML existente",
            style: TextStyle(color: Colors.white),
          ),
          content: const Text(
            "Esta canción ya tiene un archivo .ttml. ¿Quieres reemplazarlo?",
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(
                "Cancelar",
                style: TextStyle(color: Colors.white70),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent),
              child: const Text(
                "Reemplazar",
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final result = await FileService.saveManualTtml(
        widget.song.path,
        widget.song,
        widget.result,
        overwrite: true,
      );

      if (!mounted) return;
      if (!result.saved) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message ?? "No se pudo guardar el TTML."),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("TTML guardado.")));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Error al guardar el TTML: $e"),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _previewText;
    final badgeColor = _wordSynced ? AppTheme.accent : Colors.orange;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.title, style: const TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.artist,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _wordSynced
                      ? "Sincronizada por palabra · ${widget.result.source}"
                      : "Sincronizada por línea · ${widget.result.source}",
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              if (!_wordSynced) ...[
                const SizedBox(height: 8),
                const Text(
                  "No contiene sincronización por palabra; se guardará como archivo .ttml.",
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  preview.isEmpty
                      ? "No hay vista previa disponible."
                      : preview,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.check, color: Colors.white),
                  label: const Text(
                    "Usar este TTML",
                    style: TextStyle(color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
