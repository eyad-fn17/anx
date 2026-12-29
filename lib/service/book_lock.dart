import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:flutter/services.dart';

/// Books that need the phone's fingerprint or screen lock to open. Kept by file
/// hash, because row ids can differ between synced devices.
class BookLock {
  static const _channel = MethodChannel('anx/lock');

  static String _key(Book book) {
    final md5 = book.md5 ?? '';
    return md5.isNotEmpty ? md5 : 'id:${book.id}';
  }

  static bool isLocked(Book book) =>
      Journal.lockedBooks.read().any((e) => e['key'] == _key(book));

  /// For places that only know the row id.
  static Set<int> lockedIds() =>
      {for (final e in Journal.lockedBooks.read()) e['id'] as int};

  static Future<void> setLocked(Book book, bool locked) => locked
      ? Journal.lockedBooks
          .add({'key': _key(book), 'id': book.id}, unique: 'key')
      : Journal.lockedBooks.remove('key', _key(book));

  /// Asks Android to verify the user. False when cancelled or not possible.
  static Future<bool> unlock(String title) async {
    final ok =
        await _channel.invokeMethod<bool>('unlock', {'title': title});
    if (ok == null) {
      AnxToast.show('Set up a screen lock on this phone first');
    }
    return ok ?? false;
  }
}
