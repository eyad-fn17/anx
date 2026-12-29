import 'package:anx_reader/service/book_lock.dart';
import 'package:anx_reader/main.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:flutter/material.dart';

/// Per-book AI blocking and one-time consent for each provider.
class AiPrivacy {
  /// The book in the reader, set by the reading page.
  static int? openBookId;

  static final Map<String, Future<bool>> _asking = {};
  static final Map<String, DateTime> _refused = {};

  static bool isBlocked(int? bookId) =>
      Journal.aiBlockedBooks.read().any((e) => e['id'] == bookId);

  /// Also hides locked books from the AI unless one is open in the reader.
  static bool hides(int? bookId) =>
      isBlocked(bookId) ||
      (bookId != openBookId && BookLock.lockedIds().contains(bookId));

  static Future<void> setBlocked(int bookId, bool blocked) => blocked
      ? Journal.aiBlockedBooks.add({'id': bookId}, unique: 'id')
      : Journal.aiBlockedBooks.remove('id', bookId);

  static Future<bool> consent(String provider) {
    if (Journal.aiConsent.read().any((e) => e['id'] == provider)) {
      return Future.value(true);
    }
    // Full-page translation sends many requests; ask once, not for each.
    final refused = _refused[provider];
    if (refused != null &&
        DateTime.now().difference(refused) < const Duration(seconds: 30)) {
      return Future.value(false);
    }
    return _asking[provider] ??=
        _ask(provider).whenComplete(() => _asking.remove(provider));
  }

  static Future<bool> _ask(String provider) async {
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send text to AI provider?'),
        content: Text(
          'Your messages, and any book text or notes the AI uses, will be '
          'sent to "$provider".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (ok != true) {
      _refused[provider] = DateTime.now();
      return false;
    }
    await Journal.aiConsent.add({'id': provider}, unique: 'id');
    return true;
  }
}
