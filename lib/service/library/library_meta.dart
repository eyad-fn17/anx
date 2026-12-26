import 'dart:convert';

import 'package:anx_reader/config/shared_preference_provider.dart';

/// Extra library data. It stays on this device: there is no database change, so
/// WebDAV sync is unaffected.
class LibraryMeta {
  static Map<String, dynamic> _read(String key) {
    final raw = Prefs().prefs.getString(key);
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  static Future<void> _merge(String key, Map<String, dynamic> changes) {
    final data = _read(key)..addAll(changes);
    data.removeWhere((_, value) => value == null || value == false);
    return Prefs().prefs.setString(key, jsonEncode(data));
  }

  /// Per book, keyed by id: hidden, pinned, series, seriesNo, publisher,
  /// pubDate, shelves, editionOf, restorePct.
  static Map<String, dynamic> all() => _read('libraryMeta');

  static Map<String, dynamic> book(int id) =>
      (all()['$id'] as Map<String, dynamic>?) ?? {};

  static Future<void> setBook(int id, Map<String, dynamic> changes) {
    final entry = book(id)..addAll(changes);
    entry.removeWhere((_, v) => v == null || v == false || v == '');
    return _merge('libraryMeta', {'$id': entry.isEmpty ? null : entry});
  }

  /// favAuthors, shelves (saved filters) and series (known reading orders).
  static Map<String, dynamic> global() => _read('libraryGlobal');
  static Future<void> setGlobal(String key, Object? value) =>
      _merge('libraryGlobal', {key: value});

  static Set<String> get favAuthors => {
        ...?(global()['favAuthors'] as List?)?.cast<String>(),
      };

  // Characters: {name: [{kind, text, to, at}]}, where "at" is how far into
  // the book the entry was made. Later entries stay hidden.
  static Map<String, List<Map<String, dynamic>>> characters(int bookId) => {
        for (final e in _read('chars_$bookId').entries)
          e.key: (e.value as List).cast<Map<String, dynamic>>(),
      };

  static Future<void> setCharacter(
    int bookId,
    String name,
    List<Map<String, dynamic>>? entries,
  ) =>
      _merge('chars_$bookId', {name: entries});

  static Map<String, List<Map<String, dynamic>>> visibleCharacters(
    int bookId,
    double upTo,
  ) {
    final result = <String, List<Map<String, dynamic>>>{};
    characters(bookId).forEach((name, entries) {
      final seen =
          entries.where((e) => (e['at'] as num) <= upTo + 0.0005).toList();
      if (seen.isNotEmpty) result[name] = seen;
    });
    return result;
  }
}
