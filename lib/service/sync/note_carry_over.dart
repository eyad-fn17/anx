import 'package:anx_reader/service/sync/sync_preview.dart';
import 'package:sqflite/sqflite.dart';

/// The tables that can be carried over, as read from one database.
typedef LibraryRows = ({Rows books, Rows notes, Rows times});

/// Recent local reading to apply on top of a downloaded database.
class CarryOver {
  final Rows added = [];
  final Rows updated = [];

  /// Books whose newer reading position is kept.
  final Rows positions = [];

  /// Reading-time rows to add (no id) or raise (with id).
  final Rows times = [];

  bool get hasChanges =>
      added.length + updated.length + positions.length + times.length > 0;

  /// Recent notes whose book isn't in the downloaded library.
  int skipped = 0;
}

String _bookKey(Map<String, Object?> b) {
  final md5 = '${b['file_md5'] ?? ''}';
  return md5.isNotEmpty ? md5 : '${b['title']}\x00${b['author']}';
}

Map<Object?, String> _keys(Rows books) => {
      for (final b in books)
        if (b['is_deleted'] != 1) b['id']: _bookKey(b),
    };

DateTime? _time(Map<String, Object?> note) =>
    DateTime.tryParse('${note['update_time']}');

/// Picks what was read or noted here after [since] (everything when this
/// device never synced). Older notes missing from the download were deleted
/// elsewhere, so they stay deleted. Deletions made here are not carried over.
CarryOver carryOver(
  LibraryRows local,
  LibraryRows remote, {
  required DateTime? since,
}) {
  final (books: localBooks, notes: localNotes, times: localTimes) = local;
  final (books: remoteBooks, notes: remoteNotes, times: remoteTimes) = remote;
  final here = _keys(localBooks);
  final there = _keys(remoteBooks);
  final bookIds = {for (final e in there.entries) e.value: e.key};
  String at(String book, Map<String, Object?> n) =>
      '$book\x00${n['type']}\x00${n['cfi']}';
  final existing = {
    for (final n in remoteNotes)
      if (there[n['book_id']] != null) at(there[n['book_id']]!, n): n,
  };

  final result = CarryOver();
  for (final note in localNotes) {
    final book = here[note['book_id']];
    final edited = _time(note);
    if (book == null ||
        (since != null && (edited == null || !edited.isAfter(since)))) {
      continue;
    }
    final match = existing[at(book, note)];
    final row = {...note, 'book_id': bookIds[book]}..remove('id');
    if (bookIds[book] == null) {
      result.skipped++;
    } else if (match == null) {
      result.added.add(row);
    } else if (edited != null &&
        (_time(match)?.isBefore(edited) ?? true) &&
        ['content', 'reader_note', 'color'].any((f) => match[f] != note[f])) {
      result.updated.add({...row, 'id': match['id']});
    }
  }
  _positions(result, localBooks, remoteBooks, here, bookIds, since);
  _times(result, localTimes, remoteTimes, here, there, bookIds, since);
  return result;
}

void _positions(
  CarryOver result,
  Rows localBooks,
  Rows remoteBooks,
  Map<Object?, String> here,
  Map<String, Object?> bookIds,
  DateTime? since,
) {
  final remoteById = {for (final b in remoteBooks) b['id']: b};
  for (final book in localBooks) {
    final id = bookIds[here[book['id']]];
    final edited = _time(book);
    final other = remoteById[id];
    final position = '${book['last_read_position'] ?? ''}';
    if (other == null ||
        edited == null ||
        position.isEmpty ||
        position == other['last_read_position'] ||
        (since != null && !edited.isAfter(since)) ||
        !(_time(other)?.isBefore(edited) ?? true)) {
      continue;
    }
    result.positions.add({
      'id': id,
      'last_read_position': position,
      'reading_percentage': book['reading_percentage'],
      'update_time': book['update_time'],
    });
  }
}

/// Totals are per book and day. Taking the larger one never counts time twice.
void _times(
  CarryOver result,
  Rows local,
  Rows remote,
  Map<Object?, String> here,
  Map<Object?, String> there,
  Map<String, Object?> bookIds,
  DateTime? since,
) {
  final sinceDay = since?.toLocal().toIso8601String().substring(0, 10);
  Map<(String, String), int> totals(Rows rows, Map<Object?, String> keys) {
    final sum = <(String, String), int>{};
    for (final r in rows) {
      final book = keys[r['book_id']];
      final day = '${r['date']}';
      if (book == null || day.length < 10) continue;
      final key = (book, day.substring(0, 10));
      sum[key] = (sum[key] ?? 0) + (r['reading_time'] as int? ?? 0);
    }
    return sum;
  }

  final theirs = totals(remote, there);
  for (final entry in totals(local, here).entries) {
    final (book, day) = entry.key;
    final id = bookIds[book];
    final extra = entry.value - (theirs[entry.key] ?? 0);
    if (id == null ||
        extra <= 0 ||
        (sinceDay != null && day.compareTo(sinceDay) < 0)) {
      continue;
    }
    final row = remote
        .where((r) => r['book_id'] == id && '${r['date']}'.startsWith(day))
        .firstOrNull;
    result.times.add(row == null
        ? {'book_id': id, 'date': day, 'reading_time': entry.value}
        : {'id': row['id'], 'reading_time': (row['reading_time'] as int) + extra});
  }
}

/// Writes [keep] into the downloaded database, all or nothing.
Future<void> applyCarryOver(Database db, CarryOver keep) =>
    db.transaction((txn) async {
      Future<void> change(String table, Map<String, Object?> row) =>
          txn.update(table, row, where: 'id = ?', whereArgs: [row['id']]);
      for (final row in keep.added) {
        await txn.insert('tb_notes', row);
      }
      for (final row in keep.updated) {
        await change('tb_notes', row);
      }
      for (final row in keep.positions) {
        await change('tb_books', row);
      }
      for (final row in keep.times) {
        row['id'] == null
            ? await txn.insert('tb_reading_time', row)
            : await change('tb_reading_time', row);
      }
    });
