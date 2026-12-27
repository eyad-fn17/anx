/// What each copy of the library has that the other lacks.
class SyncPreview {
  const SyncPreview({
    required this.booksOnlyHere,
    required this.notesOnlyHere,
    required this.booksOnlyThere,
    required this.notesOnlyThere,
  });

  final int booksOnlyHere;
  final int notesOnlyHere;
  final int booksOnlyThere;
  final int notesOnlyThere;
}

typedef Rows = List<Map<String, Object?>>;

/// Compares rows of tb_books and tb_notes from two databases. Row ids differ
/// between devices, so books match by file hash (or title and author) and notes
/// by their contents. An edited note counts once on each side.
SyncPreview compareLibraries({
  required Rows localBooks,
  required Rows localNotes,
  required Rows remoteBooks,
  required Rows remoteNotes,
}) {
  (Set<String>, Set<String>) keys(Rows books, Rows notes) {
    final byId = <Object?, String>{};
    for (final b in books) {
      if (b['is_deleted'] == 1) continue;
      final md5 = '${b['file_md5'] ?? ''}';
      byId[b['id']] = md5.isNotEmpty ? md5 : '${b['title']}\x00${b['author']}';
    }
    return (
      byId.values.toSet(),
      {
        for (final n in notes)
          if (byId[n['book_id']] != null)
            [
              byId[n['book_id']],
              n['type'],
              n['cfi'],
              n['content'],
              n['reader_note'],
              n['color'],
            ].join('\x00'),
      },
    );
  }

  final (hereBooks, hereNotes) = keys(localBooks, localNotes);
  final (thereBooks, thereNotes) = keys(remoteBooks, remoteNotes);
  return SyncPreview(
    booksOnlyHere: hereBooks.difference(thereBooks).length,
    notesOnlyHere: hereNotes.difference(thereNotes).length,
    booksOnlyThere: thereBooks.difference(hereBooks).length,
    notesOnlyThere: thereNotes.difference(hereNotes).length,
  );
}
