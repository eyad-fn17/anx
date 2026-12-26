import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/utils/date/convert_seconds.dart';
import 'package:archive/archive.dart';

/// Words in a piece of XHTML. Chinese, Japanese and Korean are read by the
/// character, at roughly 0.6 of a word each.
int countWords(String html) {
  final text = html
      .replaceAll(
          RegExp(r'<(head|style|script)\b[^>]*>.*?</\1>',
              dotAll: true, caseSensitive: false),
          ' ')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'&#?\w+;'), ' ');
  final cjk = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]');
  final characters = cjk.allMatches(text).length;
  final words = RegExp(r"[\p{L}\p{M}\p{N}]+(['’][\p{L}\p{M}]+)*", unicode: true)
      .allMatches(text.replaceAll(cjk, ' '))
      .length;
  return words + (characters * 0.6).round();
}

/// Runs in the background so a long book does not freeze the screen.
Future<int> _countEpubWords(String path) => Isolate.run(() {
      final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      var total = 0;
      for (final file in archive.files) {
        final name = file.name.toLowerCase();
        if (file.isFile &&
            (name.endsWith('.xhtml') ||
                name.endsWith('.html') ||
                name.endsWith('.htm'))) {
          total += countWords(
              utf8.decode(file.content as List<int>, allowMalformed: true));
        }
      }
      return total;
    });

Future<int> _wordCount(Book book) async {
  if (!book.filePath.toLowerCase().endsWith('.epub')) return 0;
  final key = 'wordCount_${book.md5 ?? book.id}';
  final cached = Prefs().prefs.getInt(key);
  if (cached != null) return cached;
  try {
    final words = await _countEpubWords(book.fileFullPath);
    await Prefs().prefs.setInt(key, words);
    return words;
  } catch (_) {
    return 0;
  }
}

/// "About X to read" or "About X left", or null when there is no basis for it.
Future<String?> readingEstimate(Book book, int secondsSpent) async {
  final done = book.readingPercentage;
  if (done >= 0.98) return null;
  final words = await _wordCount(book);
  // Words per minute, learned from books already being read.
  var pace = Prefs().prefs.getDouble('readingPace') ?? 250;

  if (done > 0.05 && secondsSpent >= 600 && words > 0) {
    final measured = words * done / (secondsSpent / 60);
    // Ignore outliers, such as after skipping ahead.
    if (measured >= 80 && measured <= 600) {
      pace = measured;
      await Prefs().prefs.setDouble('readingPace', pace);
    }
  }

  final double seconds;
  if (words > 0) {
    seconds = words * (1 - done) / pace * 60;
  } else if (done > 0.05 && secondsSpent >= 300) {
    seconds = secondsSpent * (1 - done) / done;
  } else {
    return null;
  }
  final time = convertSeconds(seconds.round());
  return done < 0.01 ? 'About $time to read' : 'About $time left';
}
