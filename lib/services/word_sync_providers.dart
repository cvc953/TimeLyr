import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timelyr/services/kpoe_remote_service.dart';
import 'package:timelyr/services/local_isrc_reader.dart';
import 'package:timelyr/services/lrc_red_service.dart';
import 'package:timelyr/utils/lyrics_utils.dart' as lyrics_utils;

/// How a word-synced search result was fetched.
/// - [ttml]: a TTML document (saved as `.ttml`)
/// - [elrc]: "Enhanced LRC" with `<mm:ss.xx>` word tags and optional `[bg:...]`
///   background-vocal lines (converted to TTML before saving as `.ttml`)
enum WordSyncFormat { ttml, elrc }

class WordSyncResult {
  final String source;
  final WordSyncFormat format;
  final String content;
  final String isrc;

  const WordSyncResult({
    required this.source,
    required this.format,
    required this.content,
    this.isrc = '',
  });
}

class WordSyncQuery {
  final String title;
  final String artist;
  final String album;
  final int durationSec;
  final String isrc;

  const WordSyncQuery({
    required this.title,
    required this.artist,
    this.album = '',
    this.durationSec = 0,
    this.isrc = '',
  });
}

/// Lets callers distinguish "nothing found" from "no network".
class WordSyncStats {
  bool reachedServer = false;
}

class _ElrcToken {
  final int beginMs;
  final String rawText;
  final bool isEmpty;
  final bool hasLeadingSpace;
  final bool hasTrailingSpace;
  final String trimmedText;

  const _ElrcToken({
    required this.beginMs,
    required this.rawText,
    required this.isEmpty,
    required this.hasLeadingSpace,
    required this.hasTrailingSpace,
    required this.trimmedText,
  });
}

class _ElrcLine {
  final bool isBackground;
  final int? explicitBeginMs;
  final List<_ElrcToken> tokens;
  final String plainText;

  const _ElrcLine({
    required this.isBackground,
    required this.explicitBeginMs,
    required this.tokens,
    required this.plainText,
  });

  bool get hasWordTags => tokens.isNotEmpty;
}

/// Looks up word-synced lyrics across public services: LyricsPlus (KPoE),
/// lrc.red, Musixmatch (via Paxsenix), and BetterLyrics. Every provider fails
/// soft by returning `null`.
class WordSyncProviders {
  static const Duration _timeout = Duration(seconds: 10);
  static const int _defaultTailDurationMs = 3000;
  static const int _maxLineGapDurationMs = 10000;

  static const List<String> _kpoeHosts = [
    'lyricsplus.binimum.org',
    'lyricsplus.prjktla.workers.dev',
  ];

  static const Map<String, String> _headers = {
    'User-Agent': 'TimeLyr (lyrics downloader)',
    'Accept': 'application/json, text/plain, application/ttml+xml, */*',
  };

  static final RegExp _lineTsRe = RegExp(
    r'^\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\](.*)$',
  );
  static final RegExp _bgLineRe = RegExp(r'^\[bg:(.*)\]$', caseSensitive: false);
  static final RegExp _wordTagRe = RegExp(
    r'<(\d+):(\d{1,2})(?:[.:](\d{1,3}))?>',
  );

  /// True when [text] has line timestamps plus inline word timestamps
  /// (Enhanced LRC).
  static bool hasWordTags(String text) => lyrics_utils.hasWordTags(text);

  /// True when a TTML document contains at least one paragraph and word-level
  /// timed spans in every paragraph.
  static bool ttmlIsWordLevel(String ttml) {
    if (!RegExp(r'<p\b', caseSensitive: false).hasMatch(ttml)) {
      return false;
    }
    if (!RegExp(
      r'<span\b[^>]*\bbegin\s*=',
      caseSensitive: false,
    ).hasMatch(ttml)) {
      return false;
    }
    return !KpoeRemoteService.hasParagraphWithoutAnySpan(ttml);
  }

  /// Runs every provider in parallel for manual search and returns unique
  /// results.
  static Future<List<WordSyncResult>> search(
    WordSyncQuery q, {
    WordSyncStats? stats,
  }) async {
    final s = stats ?? WordSyncStats();
    final variants = _variants(q);
    final futures = <Future<WordSyncResult?>>[];
    for (var i = 0; i < variants.length; i++) {
      final variant = variants[i];
      futures.addAll([
        _lyricsPlus(variant, s),
        _lrcRed(variant, s, tryIsrc: i == 0),
        _musixmatch(variant, s),
        _betterLyrics(variant, s),
      ]);
    }
    final results = await Future.wait<WordSyncResult?>(futures);
    final seen = <String>{};
    final unique = <WordSyncResult>[];
    for (final r in results.whereType<WordSyncResult>()) {
      if (seen.add('${r.source}|${r.content}')) {
        unique.add(r);
      }
    }
    return unique;
  }

  /// The tags as given, then the cleaned title with each credited artist on
  /// its own. Songs by several artists are often indexed under only one.
  static List<WordSyncQuery> _variants(WordSyncQuery q) {
    final out = <WordSyncQuery>[q];
    final title = lyrics_utils.cleanTrackTitle(q.title);
    void add(String t, String artist) {
      final a = artist.trim();
      if (a.isEmpty) return;
      final candidate = WordSyncQuery(
        title: t,
        artist: a,
        album: q.album,
        durationSec: q.durationSec,
        isrc: q.isrc,
      );
      if (!out.any(
        (o) => o.title == candidate.title && o.artist == candidate.artist,
      )) {
        out.add(candidate);
      }
    }

    add(title, q.artist);
    final artists = q.artist.split(
      RegExp(
        r'\s*(?:,|;|/|&|\bfeat\.?|\bft\.?|\bfeaturing\b)\s*',
        caseSensitive: false,
      ),
    );
    if (artists.length > 1) {
      for (final a in artists) {
        add(title, a);
      }
    }
    return out.take(4).toList();
  }

  /// Tries providers sequentially and stops at the first hit.
  static Future<WordSyncResult?> fetchBest(
    WordSyncQuery q, {
    WordSyncStats? stats,
  }) async {
    final s = stats ?? WordSyncStats();
    for (final provider in <Future<WordSyncResult?> Function()>[
      () => _lyricsPlus(q, s),
      () => _lrcRed(q, s, tryIsrc: true),
      () => _musixmatch(q, s),
      () => _betterLyrics(q, s),
    ]) {
      final result = await provider();
      if (result != null) return result;
    }
    return null;
  }

  // ---------------------------------------------------------------- LyricsPlus

  static Future<WordSyncResult?> _lyricsPlus(
    WordSyncQuery q,
    WordSyncStats stats,
  ) async {
    for (final host in _kpoeHosts) {
      final uri = Uri.https(host, '/v2/lyrics/get', {
        'title': q.title,
        'artist': q.artist,
        if (q.durationSec > 0) 'duration': q.durationSec.toStringAsFixed(3),
        if (q.isrc.isNotEmpty) 'isrc': q.isrc,
      });
      try {
        final r = await http.get(uri, headers: _headers).timeout(_timeout);
        if (r.statusCode == 200 || r.statusCode == 404) {
          stats.reachedServer = true;
        }
        if (r.statusCode != 200) continue;
        final decodedJson = jsonDecode(utf8.decode(r.bodyBytes));
        final remoteIsrc = KpoeRemoteService.extractIsrcFromJson(decodedJson);
        if (LocalIsrcReader.isMismatch(q.isrc, remoteIsrc)) continue;
        final elrc = kpoeJsonToElrc(decodedJson);
        if (elrc != null) {
          return WordSyncResult(
            source: 'LyricsPlus',
            format: WordSyncFormat.elrc,
            content: elrc,
            isrc: remoteIsrc,
          );
        }
      } catch (_) {
        // try the next server
      }
    }
    return null;
  }

  /// Converts a LyricsPlus (KPoE) JSON payload into Enhanced LRC. Returns
  /// `null` unless the response has word- or syllable-level timing.
  static String? kpoeJsonToElrc(dynamic json) {
    if (json is! Map) return null;
    final type = (json['type'] ?? '').toString().toLowerCase();
    final wordLevel = type == 'word' || type == 'syllable';
    final lyrics = json['lyrics'];
    if (!wordLevel || lyrics is! List || lyrics.isEmpty) return null;

    final out = <String>[];
    var anyWord = false;
    for (final raw in lyrics) {
      if (raw is! Map) continue;
      final start = _asMs(raw['time']);
      final syl = raw['syllabus'];
      final syllabus = syl is List
          ? syl.whereType<Map>().toList()
          : <Map>[];

      if (syllabus.isNotEmpty) {
        var main = syllabus.where((s) => s['isBackground'] != true).toList();
        var background = syllabus
            .where((s) => s['isBackground'] == true)
            .toList();
        if (main.isEmpty) {
          main = syllabus;
          background = [];
        }
        out.add('[${_stamp(start)}]${_tagged(main)}');
        if (background.isNotEmpty) {
          out.add('[bg:${_tagged(background)}]');
        }
        anyWord = true;
      } else {
        final text = (raw['text'] ?? '').toString().trim();
        if (text.isNotEmpty) out.add('[${_stamp(start)}]$text');
      }
    }
    return anyWord ? out.join('\n') : null;
  }

  /// Converts Enhanced LRC (with optional `<mm:ss.xx>` word tags and `[bg:...]`
  /// background-vocal lines) into a TTML document. Returns an empty string if
  /// no timed lines are present.
  static String elrcToTtml(String elrc, {String? title, String? artist}) {
    final parsed = _parseElrcLines(elrc);
    if (parsed.isEmpty) return '';

    final beginTimes = List<int?>.filled(parsed.length, null);
    for (var i = 0; i < parsed.length; i++) {
      final line = parsed[i];
      if (line.explicitBeginMs != null) {
        beginTimes[i] = line.explicitBeginMs;
      } else if (line.tokens.isNotEmpty) {
        beginTimes[i] = line.tokens.first.beginMs;
      } else if (i > 0) {
        final prev = parsed[i - 1];
        if (prev.tokens.isNotEmpty) {
          beginTimes[i] = prev.tokens.last.beginMs;
        } else {
          beginTimes[i] = beginTimes[i - 1];
        }
      }
    }

    final validEntries = <int>[];
    for (var i = 0; i < parsed.length; i++) {
      final line = parsed[i];
      if (beginTimes[i] == null) continue;
      final hasContent = line.tokens.any((t) => !t.isEmpty) ||
          line.plainText.isNotEmpty;
      if (!hasContent) continue;
      validEntries.add(i);
    }
    if (validEntries.isEmpty) return '';

    final sb = StringBuffer();
    sb.writeln('<?xml version="1.0" encoding="utf-8"?>');
    sb.writeln(
      '<tt xmlns="http://www.w3.org/ns/ttml" '
      'xmlns:ttm="http://www.w3.org/ns/ttml#metadata">',
    );
    sb.writeln('  <head>');
    sb.writeln('    <metadata>');
    final cleanTitle = (title ?? '').trim();
    final cleanArtist = (artist ?? '').trim();
    if (cleanTitle.isNotEmpty || cleanArtist.isNotEmpty) {
      final label = cleanTitle.isNotEmpty && cleanArtist.isNotEmpty
          ? '$cleanTitle - $cleanArtist'
          : (cleanTitle.isNotEmpty ? cleanTitle : cleanArtist);
      sb.writeln('      <title>${_escapeXml(label)}</title>');
    }
    sb.writeln('    </metadata>');
    sb.writeln('  </head>');
    sb.writeln('  <body>');
    sb.writeln('    <div>');

    for (var pos = 0; pos < validEntries.length; pos++) {
      final idx = validEntries[pos];
      final line = parsed[idx];
      final lineBeginMs = beginTimes[idx]!;

      int? nextMainBeginMs;
      for (var nextPos = pos + 1; nextPos < validEntries.length; nextPos++) {
        final nextIdx = validEntries[nextPos];
        if (!parsed[nextIdx].isBackground) {
          nextMainBeginMs = beginTimes[nextIdx];
          break;
        }
      }

      int lineAnchorEndMs;
      if (line.hasWordTags) {
        final lastWordBegin = line.tokens.last.beginMs;
        final reference = lastWordBegin > lineBeginMs
            ? lastWordBegin
            : lineBeginMs;
        if (nextMainBeginMs != null && nextMainBeginMs > reference) {
          final gap = nextMainBeginMs - reference;
          lineAnchorEndMs = gap <= _maxLineGapDurationMs
              ? nextMainBeginMs
              : reference + _defaultTailDurationMs;
        } else {
          lineAnchorEndMs = reference + _defaultTailDurationMs;
        }
      } else {
        if (nextMainBeginMs != null && nextMainBeginMs > lineBeginMs) {
          final gap = nextMainBeginMs - lineBeginMs;
          lineAnchorEndMs = gap <= _maxLineGapDurationMs
              ? nextMainBeginMs
              : lineBeginMs + _defaultTailDurationMs;
        } else {
          lineAnchorEndMs = lineBeginMs + _defaultTailDurationMs;
        }
      }

      final roleAttr = line.isBackground ? ' ttm:role="x-bg"' : '';

      if (line.hasWordTags) {
        final inner = _renderWordSpans(line.tokens, lineAnchorEndMs);
        if (inner.isEmpty) continue;
        final lastTokenEnd = line.tokens.last.beginMs;
        final lineEndMs = lineAnchorEndMs >= lastTokenEnd
            ? lineAnchorEndMs
            : lastTokenEnd;
        sb.writeln(
          '      <p begin="${_stamp(lineBeginMs)}" '
          'end="${_stamp(lineEndMs)}"$roleAttr>$inner</p>',
        );
      } else {
        final escaped = _escapeXml(line.plainText);
        sb.writeln(
          '      <p begin="${_stamp(lineBeginMs)}" '
          'end="${_stamp(lineAnchorEndMs)}"$roleAttr>'
          '<span>$escaped</span></p>',
        );
      }
    }

    sb.writeln('    </div>');
    sb.writeln('  </body>');
    sb.writeln('</tt>');
    return sb.toString();
  }

  static List<_ElrcLine> _parseElrcLines(String elrc) {
    final lines = <_ElrcLine>[];
    for (final rawLine in LineSplitter.split(elrc)) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final bgMatch = _bgLineRe.firstMatch(trimmed);
      if (bgMatch != null) {
        final content = bgMatch.group(1) ?? '';
        final tokens = _parseWordTokens(content, null);
        final plain = content.replaceAll(_wordTagRe, '').trim();
        if (tokens.isEmpty && plain.isEmpty) continue;
        lines.add(
          _ElrcLine(
            isBackground: true,
            explicitBeginMs: tokens.isNotEmpty ? tokens.first.beginMs : null,
            tokens: tokens,
            plainText: plain,
          ),
        );
        continue;
      }

      final lineMatch = _lineTsRe.firstMatch(trimmed);
      if (lineMatch == null) continue;
      final beginMs = _parseTimestampParts(
        lineMatch.group(1)!,
        lineMatch.group(2)!,
        lineMatch.group(3),
      );
      final body = lineMatch.group(4) ?? '';
      final tokens = _parseWordTokens(body, beginMs);
      final plain = body.replaceAll(_wordTagRe, '').trim();
      if (tokens.isEmpty && plain.isEmpty) continue;
      lines.add(
        _ElrcLine(
          isBackground: false,
          explicitBeginMs: beginMs,
          tokens: tokens,
          plainText: plain,
        ),
      );
    }
    return lines;
  }

  static List<_ElrcToken> _parseWordTokens(String body, int? lineBeginMs) {
    final matches = _wordTagRe.allMatches(body).toList();
    if (matches.isEmpty) return const <_ElrcToken>[];

    final tokens = <_ElrcToken>[];
    final firstStart = matches.first.start;
    if (firstStart > 0 && lineBeginMs != null) {
      final prefix = body.substring(0, firstStart);
      if (prefix.trim().isNotEmpty) {
        tokens.add(_buildElrcToken(lineBeginMs, prefix));
      }
    }

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final beginMs = _parseTimestampParts(
        m.group(1)!,
        m.group(2)!,
        m.group(3),
      );
      final endIndex = i + 1 < matches.length
          ? matches[i + 1].start
          : body.length;
      final rawText = body.substring(m.end, endIndex);
      tokens.add(_buildElrcToken(beginMs, rawText));
    }
    return tokens;
  }

  static _ElrcToken _buildElrcToken(int beginMs, String rawText) {
    final trimmed = rawText.trim();
    return _ElrcToken(
      beginMs: beginMs,
      rawText: rawText,
      isEmpty: trimmed.isEmpty,
      hasLeadingSpace: rawText.isNotEmpty && RegExp(r'^\s').hasMatch(rawText),
      hasTrailingSpace: rawText.isNotEmpty && RegExp(r'\s$').hasMatch(rawText),
      trimmedText: trimmed,
    );
  }

  static String _renderWordSpans(List<_ElrcToken> tokens, int fallbackEndMs) {
    final sb = StringBuffer();
    var emittedCount = 0;
    var pendingSpace = false;

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.isEmpty) {
        if (emittedCount > 0 && token.rawText.isNotEmpty) {
          pendingSpace = true;
        }
        continue;
      }

      if (emittedCount > 0 && (pendingSpace || token.hasLeadingSpace)) {
        sb.write(' ');
      }

      final nextBeginMs = i + 1 < tokens.length
          ? tokens[i + 1].beginMs
          : fallbackEndMs;
      final endMs = nextBeginMs >= token.beginMs ? nextBeginMs : token.beginMs;

      sb.write(
        '<span begin="${_stamp(token.beginMs)}" end="${_stamp(endMs)}">'
        '${_escapeXml(token.trimmedText)}</span>',
      );
      emittedCount++;
      pendingSpace = token.hasTrailingSpace;
    }

    return sb.toString();
  }

  static int _parseTimestampParts(String minStr, String secStr, String? frac) {
    final min = int.tryParse(minStr) ?? 0;
    final sec = int.tryParse(secStr) ?? 0;
    final ms = frac != null ? int.tryParse(frac.padRight(3, '0')) ?? 0 : 0;
    return (min * 60000) + (sec * 1000) + ms;
  }

  static String _tagged(List<Map> syllables) => syllables
      .map((s) => '<${_stamp(_asMs(s['time']))}>${s['text'] ?? ''}')
      .join();

  static int _asMs(dynamic v) => v is num ? v.round() : 0;

  /// `mm:ss.cc` (centiseconds, widely supported across TTML/LRC players).
  static String _stamp(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final minutes = (safe ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
    final centis = ((safe % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$centis';
  }

  static String _escapeXml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  // ------------------------------------------------------------------- lrc.red

  static Future<WordSyncResult?> _lrcRed(
    WordSyncQuery q,
    WordSyncStats stats, {
    required bool tryIsrc,
  }) async {
    try {
      final expectedIsrc = LocalIsrcReader.normalize(q.isrc);
      if (expectedIsrc.isNotEmpty) {
        if (!tryIsrc) return null;
        final direct = await LrcRedService.fetchTtml(expectedIsrc);
        stats.reachedServer = true;
        if (direct != null && direct.contains('<tt')) {
          return WordSyncResult(
            source: 'lrc.red',
            format: WordSyncFormat.ttml,
            content: direct,
            isrc: expectedIsrc,
          );
        }
        return null;
      }

      final tracks = await LrcRedService.search(
        title: q.title,
        artist: q.artist,
        album: q.album,
      );
      stats.reachedServer = true;
      if (tracks.isEmpty) return null;

      final best = LrcRedService.selectBest(
        tracks,
        title: q.title,
        artist: q.artist,
        album: q.album,
        durationSeconds: q.durationSec,
      );
      if (best == null) return null;

      final ttml = await LrcRedService.fetchTtml(best.isrc);
      if (ttml == null || !ttml.contains('<tt')) return null;

      return WordSyncResult(
        source: 'lrc.red',
        format: WordSyncFormat.ttml,
        content: ttml,
        isrc: best.isrc,
      );
    } on LrcRedNetworkException {
      return null;
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------- Musixmatch (Paxsenix)

  static Future<WordSyncResult?> _musixmatch(
    WordSyncQuery q,
    WordSyncStats stats,
  ) async {
    try {
      final r = await http
          .get(
            Uri.https('lyrics.paxsenix.org', '/musixmatch/lyrics', {
              't': q.title,
              'a': q.artist,
              'type': 'word',
              'format': 'lrc',
              if (q.durationSec > 0) 'd': q.durationSec.toString(),
            }),
            headers: _headers,
          )
          .timeout(_timeout);
      if (r.statusCode == 200 || r.statusCode == 404) {
        stats.reachedServer = true;
      }
      if (r.statusCode != 200) return null;

      var text = utf8.decode(r.bodyBytes).trim();
      var remoteIsrc = '';
      if (text.startsWith('"')) {
        final decoded = jsonDecode(text);
        if (decoded is String) text = decoded;
        if (decoded is Map) {
          remoteIsrc = KpoeRemoteService.extractIsrcFromJson(decoded);
        }
      } else if (text.startsWith('{')) {
        final decoded = jsonDecode(text);
        text = '';
        if (decoded is Map) {
          remoteIsrc = KpoeRemoteService.extractIsrcFromJson(decoded);
          for (final key in const ['lyrics', 'lrc', 'text']) {
            final value = decoded[key];
            if (value is String && value.trim().isNotEmpty) {
              text = value;
              break;
            }
          }
        }
      }
      if (LocalIsrcReader.isMismatch(q.isrc, remoteIsrc)) return null;
      text = text.trim();
      if (!hasWordTags(text)) return null;
      return WordSyncResult(
        source: 'Musixmatch',
        format: WordSyncFormat.elrc,
        content: text,
        isrc: remoteIsrc,
      );
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------- BetterLyrics

  static Future<WordSyncResult?> _betterLyrics(
    WordSyncQuery q,
    WordSyncStats stats,
  ) async {
    try {
      final r = await http
          .get(
            Uri.https('lyrics-api.boidu.dev', '/getLyrics', {
              's': q.title.trim(),
              'a': q.artist.trim(),
              if (q.durationSec > 0) 'd': q.durationSec.toString(),
            }),
            headers: _headers,
          )
          .timeout(_timeout);
      if (r.statusCode == 200 || r.statusCode == 401 || r.statusCode == 404) {
        stats.reachedServer = true;
      }
      // Without an API key this service only answers songs it already has.
      if (r.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(r.bodyBytes));
      final remoteIsrc = decoded is Map
          ? KpoeRemoteService.extractIsrcFromJson(decoded)
          : '';
      if (LocalIsrcReader.isMismatch(q.isrc, remoteIsrc)) return null;
      final ttml = decoded is Map ? (decoded['ttml'] ?? '').toString() : '';
      if (!ttml.contains('<tt')) return null;
      return WordSyncResult(
        source: 'BetterLyrics',
        format: WordSyncFormat.ttml,
        content: ttml,
        isrc: remoteIsrc,
      );
    } catch (_) {
      return null;
    }
  }
}
