import 'dart:convert';

import 'package:anx_reader/config/shared_preference_provider.dart';

/// Small capped lists kept in preferences, newest first.
class Journal {
  const Journal(this.key, {this.limit = 100});

  static const aiBlockedBooks = Journal('aiBlockedBooks', limit: 1000);
  static const aiConsent = Journal('aiConsent');
  static const bookPresets = Journal('bookPresets', limit: 1000);
  static const globalStyle = Journal('globalStyle', limit: 1);
  static const pronunciations = Journal('pronunciations', limit: 500);
  static const lockedBooks = Journal('lockedBooks', limit: 1000);
  static const aiUsage = Journal('aiUsage');
  static const sync = Journal('syncHistory');
  static const sessions = Journal('readingSessions', limit: 500);
  static const searches = Journal('searchHistory', limit: 10);
  static const savedSearches = Journal('savedSearches', limit: 30);
  static const presets = Journal('readingPresets', limit: 30);

  final String key;
  final int limit;

  List<Map<String, dynamic>> read() {
    try {
      return (jsonDecode(Prefs().prefs.getString(key) ?? '[]') as List)
          .cast<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Puts [entry] first, dropping older entries with the same [unique] value.
  Future<void> add(Map<String, dynamic> entry, {String? unique}) => _write([
        entry,
        ...read().where((e) => unique == null || e[unique] != entry[unique]),
      ]);

  Future<void> remove(String field, Object? value) =>
      _write(read().where((e) => e[field] != value).toList());

  Future<void> replace(List<Map<String, dynamic>> entries) => _write(entries);

  Future<void> clear() => Prefs().prefs.remove(key);

  Future<void> _write(List<Map<String, dynamic>> list) =>
      Prefs().prefs.setString(key, jsonEncode(list.take(limit).toList()));
}
