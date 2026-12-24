import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal seek-based reader for ISRC tags embedded in local audio files.
///
/// Supports:
/// - ID3v2.2 (`TRC`) and ID3v2.3/v2.4 (`TSRC`) tags at the start of a file
/// - FLAC `VORBIS_COMMENT` metadata blocks
/// - OGG Vorbis and Opus comment headers
/// - MP4/M4A `moov/udta/meta/ilst` freeform `----:...:ISRC` and `isrc`/`©isr`
class LocalIsrcReader {
  static const int _maxId3Frames = 4096;
  static const int _maxIsrcFrameBytes = 4096;
  static const int _maxFlacBlocks = 1024;
  static const int _maxVorbisCommentBytes = 2 * 1024 * 1024;
  static const int _maxVorbisComments = 10000;
  static const int _maxOggPages = 512;
  static const int _maxOggBytes = 4 * 1024 * 1024;
  static const int _maxOggPacketBytes = 4 * 1024 * 1024;
  static const int _maxMp4Boxes = 4096;
  static const int _maxMp4Depth = 6;
  static const int _maxMp4PayloadBytes = 64 * 1024;

  static final RegExp _isrcPattern = RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$');
  static final Map<String, String> _cache = <String, String>{};

  LocalIsrcReader._();

  /// Normalizes [value] to a standard 12-character ISRC or returns `''`.
  ///
  /// Trims, uppercases, and strips whitespace, hyphens, and any other
  /// non-alphanumeric character before validating the ISRC shape.
  static String normalize(String value) {
    final cleaned = value.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    if (!_isrcPattern.hasMatch(cleaned)) return '';
    return cleaned;
  }

  /// True only when both [expected] and [candidate] normalize to valid
  /// non-empty ISRCs and they are equal.
  static bool matches(String expected, String candidate) {
    final expectedIsrc = normalize(expected);
    if (expectedIsrc.isEmpty) return false;
    final candidateIsrc = normalize(candidate);
    if (candidateIsrc.isEmpty) return false;
    return expectedIsrc == candidateIsrc;
  }

  /// True only when both [expected] and [candidate] normalize to valid
  /// non-empty ISRCs and they differ. Unknown/empty ISRC is never a mismatch.
  static bool isMismatch(String expected, String candidate) {
    final expectedIsrc = normalize(expected);
    if (expectedIsrc.isEmpty) return false;
    final candidateIsrc = normalize(candidate);
    if (candidateIsrc.isEmpty) return false;
    return expectedIsrc != candidateIsrc;
  }

  /// Reads and normalizes the ISRC embedded in the audio file at [path].
  ///
  /// Returns `''` when the file is missing, malformed, unreadable, or carries
  /// no valid ISRC. Results, including empty ones, are cached per path for the
  /// process lifetime. This method never throws to callers.
  static Future<String> read(String path) async {
    if (path.isEmpty) return '';
    final cached = _cache[path];
    if (cached != null) return cached;

    var result = '';
    RandomAccessFile? raf;
    try {
      final file = File(path);
      if (await file.exists()) {
        raf = await file.open(mode: FileMode.read);
        final length = await raf.length();
        if (length >= 4) {
          final probeLength = length < 12 ? length : 12;
          final probe = await _readAt(raf, 0, probeLength);
          result = await _detectAndRead(raf, length, probe);
        }
      }
    } catch (_) {
      result = '';
    } finally {
      if (raf != null) {
        try {
          await raf.close();
        } catch (_) {
          // Ignore close errors; the read result is already determined.
        }
      }
    }

    result = normalize(result);
    _cache[path] = result;
    return result;
  }

  static Future<String> _detectAndRead(
    RandomAccessFile raf,
    int fileLength,
    Uint8List probe,
  ) async {
    if (_matchesAscii(probe, 0, 'ID3')) {
      return _readId3v2(raf, fileLength);
    }
    if (_matchesAscii(probe, 0, 'fLaC')) {
      return _readFlac(raf, fileLength);
    }
    if (_matchesAscii(probe, 0, 'OggS')) {
      return _readOgg(raf, fileLength);
    }
    if (_looksLikeMp4(probe)) {
      return _readMp4(raf, fileLength);
    }
    return '';
  }

  static bool _looksLikeMp4(Uint8List probe) {
    if (probe.length < 8) return false;
    const types = <String>{
      'ftyp',
      'moov',
      'mdat',
      'free',
      'wide',
      'skip',
      'styp',
      'moof',
    };
    return types.any((type) => _matchesAscii(probe, 4, type));
  }

  static Future<Uint8List> _readAt(
    RandomAccessFile raf,
    int offset,
    int length,
  ) async {
    if (length <= 0) return Uint8List(0);
    await raf.setPosition(offset);
    return raf.read(length);
  }

  static bool _matchesAscii(Uint8List data, int offset, String value) {
    if (offset < 0 || offset + value.length > data.length) return false;
    for (var i = 0; i < value.length; i++) {
      if (data[offset + i] != value.codeUnitAt(i)) return false;
    }
    return true;
  }

  static int _uint24be(Uint8List data, int offset) =>
      (data[offset] << 16) | (data[offset + 1] << 8) | data[offset + 2];

  static int _uint32be(Uint8List data, int offset) =>
      (data[offset] << 24) |
      (data[offset + 1] << 16) |
      (data[offset + 2] << 8) |
      data[offset + 3];

  static int _uint32le(Uint8List data, int offset) =>
      data[offset] |
      (data[offset + 1] << 8) |
      (data[offset + 2] << 16) |
      (data[offset + 3] << 24);

  static int? _synchsafeToInt(Uint8List data, int offset) {
    for (var i = 0; i < 4; i++) {
      if ((data[offset + i] & 0x80) != 0) return null;
    }
    return ((data[offset] & 0x7f) << 21) |
        ((data[offset + 1] & 0x7f) << 14) |
        ((data[offset + 2] & 0x7f) << 7) |
        (data[offset + 3] & 0x7f);
  }

  // ---------------------------------------------------------------------------
  // ID3v2
  // ---------------------------------------------------------------------------

  static Future<String> _readId3v2(RandomAccessFile raf, int fileLength) async {
    final header = await _readAt(raf, 0, 10);
    if (header.length < 10 || !_matchesAscii(header, 0, 'ID3')) return '';

    final major = header[3];
    if (major < 2 || major > 4) return '';
    final flags = header[5];
    final tagSize = _synchsafeToInt(header, 6);
    if (tagSize == null || tagSize <= 0) return '';

    final tagStart = 10;
    final tagEnd = tagStart + tagSize > fileLength
        ? fileLength
        : tagStart + tagSize;
    if (tagEnd <= tagStart) return '';

    var pos = tagStart;
    if ((flags & 0x40) != 0) {
      if (major == 2 || pos + 4 > tagEnd) return '';
      final ext = await _readAt(raf, pos, 4);
      if (ext.length < 4) return '';
      if (major == 3) {
        // ID3v2.3 extended header size excludes its own 4 bytes.
        final extSize = _uint32be(ext, 0);
        if (extSize > tagEnd - pos - 4) return '';
        pos += 4 + extSize;
      } else {
        // ID3v2.4 extended header size is synchsafe and includes itself.
        final extSize = _synchsafeToInt(ext, 0);
        if (extSize == null || extSize < 4 || extSize > tagEnd - pos) {
          return '';
        }
        pos += extSize;
      }
    }

    final frameHeaderLength = major == 2 ? 6 : 10;
    var frames = 0;
    while (pos + frameHeaderLength <= tagEnd && frames < _maxId3Frames) {
      frames++;
      final frameHeader = await _readAt(raf, pos, frameHeaderLength);
      if (frameHeader.length < frameHeaderLength) break;

      // Padding starts with a zero byte; stop scanning the tag.
      if (frameHeader[0] == 0) break;

      final idLength = major == 2 ? 3 : 4;
      if (!_isValidFrameId(frameHeader, idLength)) break;

      int frameSize;
      if (major == 2) {
        frameSize = _uint24be(frameHeader, 3);
      } else if (major == 3) {
        frameSize = _uint32be(frameHeader, 4);
      } else {
        final decoded = _synchsafeToInt(frameHeader, 4);
        if (decoded == null) break;
        frameSize = decoded;
      }

      if (frameSize <= 0) break;
      final dataStart = pos + frameHeaderLength;
      if (frameSize > tagEnd - dataStart) break;

      final isIsrc = major == 2
          ? _matchesAscii(frameHeader, 0, 'TRC')
          : _matchesAscii(frameHeader, 0, 'TSRC');
      if (isIsrc) {
        final readLength = frameSize > _maxIsrcFrameBytes
            ? _maxIsrcFrameBytes
            : frameSize;
        final payload = await _readAt(raf, dataStart, readLength);
        if (payload.isNotEmpty) {
          final isrc = normalize(_decodeId3Text(payload));
          if (isrc.isNotEmpty) return isrc;
        }
      }

      // Skip the frame payload without reading it (e.g. embedded artwork).
      pos = dataStart + frameSize;
    }

    return '';
  }

  static bool _isValidFrameId(Uint8List header, int length) {
    for (var i = 0; i < length; i++) {
      final c = header[i];
      final isUpper = c >= 0x41 && c <= 0x5a;
      final isDigit = c >= 0x30 && c <= 0x39;
      if (!isUpper && !isDigit) return false;
    }
    return true;
  }

  static String _decodeId3Text(Uint8List payload) {
    if (payload.isEmpty) return '';
    final encoding = payload[0];
    final bytes = payload.length > 1
        ? Uint8List.sublistView(payload, 1)
        : Uint8List(0);
    switch (encoding) {
      case 0:
        return latin1.decode(bytes);
      case 1:
        return _decodeUtf16(bytes, defaultBigEndian: false);
      case 2:
        return _decodeUtf16(bytes, defaultBigEndian: true);
      case 3:
        return utf8.decode(bytes, allowMalformed: true);
      default:
        return '';
    }
  }

  static String _decodeUtf16(
    Uint8List bytes, {
    required bool defaultBigEndian,
  }) {
    var start = 0;
    var bigEndian = defaultBigEndian;
    if (bytes.length >= 2) {
      if (bytes[0] == 0xff && bytes[1] == 0xfe) {
        bigEndian = false;
        start = 2;
      } else if (bytes[0] == 0xfe && bytes[1] == 0xff) {
        bigEndian = true;
        start = 2;
      }
    }

    final codeUnits = <int>[];
    for (var i = start; i + 1 < bytes.length; i += 2) {
      final unit = bigEndian
          ? (bytes[i] << 8) | bytes[i + 1]
          : bytes[i] | (bytes[i + 1] << 8);
      if (unit == 0) break;
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  // ---------------------------------------------------------------------------
  // FLAC and Vorbis comments
  // ---------------------------------------------------------------------------

  static Future<String> _readFlac(RandomAccessFile raf, int fileLength) async {
    var pos = 4;
    var blocks = 0;
    while (pos + 4 <= fileLength && blocks < _maxFlacBlocks) {
      blocks++;
      final header = await _readAt(raf, pos, 4);
      if (header.length < 4) break;

      final isLast = (header[0] & 0x80) != 0;
      final type = header[0] & 0x7f;
      final length = _uint24be(header, 1);
      final dataStart = pos + 4;
      if (length > fileLength - dataStart) break;

      if (type == 4 && length <= _maxVorbisCommentBytes) {
        final data = await _readAt(raf, dataStart, length);
        if (data.length < length) break;
        final isrc = normalize(_parseVorbisCommentIsrc(data));
        if (isrc.isNotEmpty) return isrc;
      }

      pos = dataStart + length;
      if (isLast) break;
    }
    return '';
  }

  static String _parseVorbisCommentIsrc(Uint8List data, {int offset = 0}) {
    final limit = data.length;
    var pos = offset;
    if (pos < 0 || pos + 4 > limit) return '';

    final vendorLength = _uint32le(data, pos);
    pos += 4;
    if (vendorLength > limit - pos) return '';
    pos += vendorLength;

    if (pos + 4 > limit) return '';
    final count = _uint32le(data, pos);
    pos += 4;
    if (count > _maxVorbisComments) return '';

    for (var i = 0; i < count; i++) {
      if (pos + 4 > limit) return '';
      final length = _uint32le(data, pos);
      pos += 4;
      if (length > limit - pos) return '';

      final entryBytes = Uint8List.sublistView(data, pos, pos + length);
      pos += length;
      final entry = utf8.decode(entryBytes, allowMalformed: true);
      final equals = entry.indexOf('=');
      if (equals <= 0) continue;

      final key = entry.substring(0, equals).trim().toUpperCase();
      if (key != 'ISRC') continue;

      final isrc = normalize(entry.substring(equals + 1));
      if (isrc.isNotEmpty) return isrc;
    }
    return '';
  }

  // ---------------------------------------------------------------------------
  // OGG Vorbis / Opus
  // ---------------------------------------------------------------------------

  static Future<String> _readOgg(RandomAccessFile raf, int fileLength) async {
    var pos = 0;
    var pages = 0;
    var packetIndex = 0;
    var totalBodyBytes = 0;
    final packet = BytesBuilder();

    while (pos + 27 <= fileLength && pages < _maxOggPages) {
      pages++;
      final header = await _readAt(raf, pos, 27);
      if (header.length < 27) break;
      if (!_matchesAscii(header, 0, 'OggS')) break;
      if (header[4] != 0) break; // Unsupported stream structure version.

      final segmentCount = header[26];
      final segmentOffset = pos + 27;
      final segments = await _readAt(raf, segmentOffset, segmentCount);
      if (segments.length < segmentCount) break;

      final bodyOffset = segmentOffset + segmentCount;
      var bodyLength = 0;
      for (final segment in segments) {
        bodyLength += segment;
      }
      if (bodyLength > fileLength - bodyOffset) break;
      if (totalBodyBytes + bodyLength > _maxOggBytes) return '';
      totalBodyBytes += bodyLength;

      final body = bodyLength == 0
          ? Uint8List(0)
          : await _readAt(raf, bodyOffset, bodyLength);
      if (body.length < bodyLength) break;

      var bodyPos = 0;
      for (final segmentLength in segments) {
        if (segmentLength > 0) {
          if (packet.length + segmentLength > _maxOggPacketBytes) return '';
          packet.add(
            Uint8List.sublistView(body, bodyPos, bodyPos + segmentLength),
          );
        }
        bodyPos += segmentLength;

        if (segmentLength < 255) {
          final completed = packet.takeBytes();
          if (packetIndex == 1) {
            return normalize(_parseOggCommentPacket(completed));
          }
          packetIndex++;
          if (packetIndex > 1) return '';
        }
      }

      pos = bodyOffset + bodyLength;
    }

    return '';
  }

  static String _parseOggCommentPacket(Uint8List packet) {
    if (packet.length >= 7 &&
        packet[0] == 0x03 &&
        _matchesAscii(packet, 1, 'vorbis')) {
      return _parseVorbisCommentIsrc(packet, offset: 7);
    }
    if (packet.length >= 8 && _matchesAscii(packet, 0, 'OpusTags')) {
      return _parseVorbisCommentIsrc(packet, offset: 8);
    }
    return '';
  }

  // ---------------------------------------------------------------------------
  // MP4 / M4A
  // ---------------------------------------------------------------------------

  static Future<String> _readMp4(RandomAccessFile raf, int fileLength) async {
    var pos = 0;
    var boxes = 0;
    while (pos + 8 <= fileLength && boxes < _maxMp4Boxes) {
      boxes++;
      final box = await _readBox(raf, pos, fileLength);
      if (box == null) break;

      if (_matchesType(box.type, 'moov')) {
        final found = await _searchMetadataContainers(
          raf,
          box.dataStart,
          box.end,
          0,
        );
        if (found.isNotEmpty) return found;
      }
      pos = box.end;
    }
    return '';
  }

  static Future<_Mp4Box?> _readBox(
    RandomAccessFile raf,
    int offset,
    int parentEnd,
  ) async {
    if (offset < 0 || parentEnd - offset < 8) return null;
    final header = await _readAt(raf, offset, 8);
    if (header.length < 8) return null;

    var size = _uint32be(header, 0);
    var headerSize = 8;
    if (size == 1) {
      if (parentEnd - offset < 16) return null;
      final extended = await _readAt(raf, offset + 8, 8);
      if (extended.length < 8) return null;
      if ((extended[0] & 0x80) != 0) return null;
      var parsedSize = 0;
      for (var i = 0; i < 8; i++) {
        parsedSize = parsedSize * 256 + extended[i];
      }
      size = parsedSize;
      headerSize = 16;
    } else if (size == 0) {
      size = parentEnd - offset;
    }

    if (size < headerSize) return null;
    if (size > parentEnd - offset) return null;

    return _Mp4Box(
      type: Uint8List.fromList(header.sublist(4, 8)),
      dataStart: offset + headerSize,
      end: offset + size,
    );
  }

  static bool _matchesType(Uint8List type, String ascii) =>
      _matchesAscii(type, 0, ascii);

  static Future<String> _searchMetadataContainers(
    RandomAccessFile raf,
    int start,
    int end,
    int depth,
  ) async {
    if (depth > _maxMp4Depth) return '';
    var pos = start;
    var boxes = 0;
    while (pos + 8 <= end && boxes < _maxMp4Boxes) {
      boxes++;
      final box = await _readBox(raf, pos, end);
      if (box == null) break;

      if (_matchesType(box.type, 'ilst')) {
        final found = await _readIlst(raf, box);
        if (found.isNotEmpty) return found;
      } else if (_matchesType(box.type, 'udta')) {
        final found = await _searchMetadataContainers(
          raf,
          box.dataStart,
          box.end,
          depth + 1,
        );
        if (found.isNotEmpty) return found;
      } else if (_matchesType(box.type, 'meta')) {
        // `meta` is a full box: 4 bytes of version/flags precede its children.
        if (box.end - box.dataStart > 4) {
          final found = await _searchMetadataContainers(
            raf,
            box.dataStart + 4,
            box.end,
            depth + 1,
          );
          if (found.isNotEmpty) return found;
        }
      }

      pos = box.end;
    }
    return '';
  }

  static Future<String> _readIlst(RandomAccessFile raf, _Mp4Box ilst) async {
    var pos = ilst.dataStart;
    var boxes = 0;
    while (pos + 8 <= ilst.end && boxes < _maxMp4Boxes) {
      boxes++;
      final item = await _readBox(raf, pos, ilst.end);
      if (item == null) break;

      if (_matchesType(item.type, '----')) {
        final found = await _readFreeformItem(raf, item);
        if (found.isNotEmpty) return found;
      } else if (_isIsrcItemType(item.type)) {
        final found = await _readDataChildValue(raf, item);
        if (found.isNotEmpty) return found;
      }

      pos = item.end;
    }
    return '';
  }

  static Future<String> _readFreeformItem(
    RandomAccessFile raf,
    _Mp4Box item,
  ) async {
    var name = '';
    final values = <String>[];
    var pos = item.dataStart;
    var boxes = 0;
    while (pos + 8 <= item.end && boxes < _maxMp4Boxes) {
      boxes++;
      final child = await _readBox(raf, pos, item.end);
      if (child == null) break;

      final length = child.end - child.dataStart;
      if (_matchesType(child.type, 'name')) {
        final data = await _readAt(raf, child.dataStart, _capPayload(length));
        if (data.length > 4) {
          name = _decodeMp4Text(Uint8List.sublistView(data, 4));
        }
      } else if (_matchesType(child.type, 'data')) {
        final data = await _readAt(raf, child.dataStart, _capPayload(length));
        if (data.length > 8) {
          values.add(_decodeMp4Text(Uint8List.sublistView(data, 8)));
        }
      }
      pos = child.end;
    }

    if (name.trim().toUpperCase() != 'ISRC') return '';
    for (final value in values) {
      final isrc = normalize(value);
      if (isrc.isNotEmpty) return isrc;
    }
    return '';
  }

  static Future<String> _readDataChildValue(
    RandomAccessFile raf,
    _Mp4Box item,
  ) async {
    var pos = item.dataStart;
    var boxes = 0;
    while (pos + 8 <= item.end && boxes < _maxMp4Boxes) {
      boxes++;
      final child = await _readBox(raf, pos, item.end);
      if (child == null) break;

      if (_matchesType(child.type, 'data')) {
        final length = child.end - child.dataStart;
        if (length > 8) {
          final data = await _readAt(raf, child.dataStart, _capPayload(length));
          if (data.length > 8) {
            final text = _decodeMp4Text(Uint8List.sublistView(data, 8));
            final isrc = normalize(text);
            if (isrc.isNotEmpty) return isrc;
          }
        }
      }
      pos = child.end;
    }
    return '';
  }

  static bool _isIsrcItemType(Uint8List type) {
    if (type.length != 4) return false;
    int lower(int byte) => byte >= 0x41 && byte <= 0x5a ? byte + 0x20 : byte;

    if (lower(type[0]) == 0x69 &&
        lower(type[1]) == 0x73 &&
        lower(type[2]) == 0x72 &&
        lower(type[3]) == 0x63) {
      return true;
    }
    return type[0] == 0xa9 &&
        lower(type[1]) == 0x69 &&
        lower(type[2]) == 0x73 &&
        lower(type[3]) == 0x72;
  }

  static int _capPayload(int length) =>
      length > _maxMp4PayloadBytes ? _maxMp4PayloadBytes : length;

  static String _decodeMp4Text(Uint8List bytes) {
    var end = bytes.length;
    while (end > 0 && bytes[end - 1] == 0) {
      end--;
    }
    if (end == 0) return '';
    return utf8
        .decode(Uint8List.sublistView(bytes, 0, end), allowMalformed: true)
        .trim();
  }
}

class _Mp4Box {
  final Uint8List type;
  final int dataStart;
  final int end;

  const _Mp4Box({
    required this.type,
    required this.dataStart,
    required this.end,
  });
}
