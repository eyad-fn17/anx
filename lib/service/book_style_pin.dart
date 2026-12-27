import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book_style.dart';
import 'package:anx_reader/models/font_model.dart';
import 'package:anx_reader/models/read_theme.dart';
import 'package:anx_reader/service/journal.dart';

/// Lets one book use a reading preset without changing the other books.
/// The usual settings are saved while the book is open and put back after.
class BookStylePin {
  static Object? _owner;

  static Map<String, dynamic> current() => {
        'style': Prefs().bookStyle.toJson(),
        'theme': Prefs().readTheme.toJson(),
        'font': Prefs().font.toJson(),
      };

  static void _write(Map<String, dynamic> preset) {
    Prefs().saveBookStyleToPrefs(BookStyle.fromJson(preset['style'] as String));
    Prefs()
        .saveReadThemeToPrefs(ReadTheme.fromJson(preset['theme'] as String));
    Prefs().font = FontModel.fromJson(preset['font'] as String);
  }

  static String? pinned(int bookId) {
    for (final pin in Journal.bookPresets.read()) {
      if (pin['id'] == bookId) return pin['name'] as String;
    }
    return null;
  }

  /// Puts the usual settings back, also after the app was killed.
  static void restore() {
    final saved = Journal.globalStyle.read();
    if (saved.isEmpty) return;
    _write(saved.first);
    Journal.globalStyle.clear();
  }

  static void _apply(int bookId) {
    final name = pinned(bookId);
    for (final preset in Journal.presets.read()) {
      if (preset['name'] != name) continue;
      Journal.globalStyle.add(current());
      _write(preset);
      return;
    }
  }

  static void open(Object owner, int bookId) {
    _owner = owner;
    restore();
    _apply(bookId);
  }

  static void close(Object owner) {
    if (_owner == owner) restore();
  }

  /// Pins [name] to the open book, or unpins it when already pinned.
  static Future<void> toggle(int bookId, String name) async {
    final unpin = pinned(bookId) == name;
    restore();
    if (unpin) {
      await Journal.bookPresets.remove('id', bookId);
    } else {
      await Journal.bookPresets
          .add({'id': bookId, 'name': name}, unique: 'id');
      _apply(bookId);
    }
  }
}
