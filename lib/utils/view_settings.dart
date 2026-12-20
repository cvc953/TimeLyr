import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small view options that screens listen to (More screen).
class ViewSettings {
  static const String _artworkAccentKey = 'artwork_accent_enabled';
  static const String _statusTagsKey = 'status_tags_enabled';

  /// Whether the lyrics screen takes its accent color from the album artwork.
  static final ValueNotifier<bool> artworkAccent = ValueNotifier<bool>(true);

  /// Show the Word-synced / Line-synced / Not downloaded tag on each song.
  static final ValueNotifier<bool> statusTags = ValueNotifier<bool>(true);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      artworkAccent.value = prefs.getBool(_artworkAccentKey) ?? true;
      statusTags.value = prefs.getBool(_statusTagsKey) ?? true;
    } catch (_) {}
  }

  static Future<void> _saveBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  static Future<void> setArtworkAccent(bool enabled) async {
    artworkAccent.value = enabled;
    await _saveBool(_artworkAccentKey, enabled);
  }

  static Future<void> setStatusTags(bool enabled) async {
    statusTags.value = enabled;
    await _saveBool(_statusTagsKey, enabled);
  }
}
