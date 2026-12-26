import 'dart:convert';

import 'package:anx_reader/config/shared_preference_provider.dart';

/// Small lists kept on this device: each entry has a title and a subtitle.
class SavedList {
  const SavedList(this._key);

  final String _key;

  List<(String, String)> get items => [
        for (final raw in Prefs().prefs.getStringList(_key) ?? const <String>[])
          (jsonDecode(raw)[0] as String, jsonDecode(raw)[1] as String),
      ];

  bool contains(String title) => items.any((item) => item.$1 == title);

  /// Puts the entry first, replacing one with the same title.
  Future<void> add(String title, String subtitle) => _save([
        (title, subtitle),
        ...items.where((item) => item.$1 != title),
      ]);

  Future<void> remove(String title) =>
      _save(items.where((item) => item.$1 != title).toList());

  Future<void> _save(List<(String, String)> list) =>
      Prefs().prefs.setStringList(_key, [
        for (final item in list.take(500)) jsonEncode([item.$1, item.$2]),
      ]);
}

const savedWords = SavedList('savedWords');
const finishLog = SavedList('finishLog');

/// Records the day a book was finished, once.
Future<void> logFinished(String title) async {
  if (finishLog.contains(title)) return;
  await finishLog.add(title, DateTime.now().toIso8601String().substring(0, 10));
}
const wantToRead = SavedList('wantToRead');
