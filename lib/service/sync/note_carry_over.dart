import 'package:anx_reader/service/sync/sync_preview.dart';

/// Local note edits to apply on top of a downloaded database.
class CarryOver {
  final Rows added = [];
  final Rows updated = [];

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

/// Picks the notes made or edited here after [since] (all of them when this
/// device never synced). Older ones missing from the download were deleted
/// elsewhere, so they stay deleted. Deletions made here are not carried over.
CarryOver notesToKeep({
  required Rows localBooks,
  required Rows localNotes,
  required Rows remoteBooks,
  required Rows remoteNotes,
  required DateTime? since,
}) {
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
  return result;
}
