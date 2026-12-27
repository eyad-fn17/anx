import 'package:anx_reader/service/sync/sync_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches across different row ids and ignores deleted books', () {
    Map<String, Object?> book(int id, String md5, {int deleted = 0}) =>
        {'id': id, 'file_md5': md5, 'is_deleted': deleted};
    Map<String, Object?> note(int bookId, String text) =>
        {'book_id': bookId, 'cfi': 'c', 'content': text};

    final p = compareLibraries(
      localBooks: [book(1, 'a'), book(2, 'b'), book(3, 'x', deleted: 1)],
      localNotes: [note(1, 'same'), note(1, 'new here'), note(3, 'gone')],
      remoteBooks: [book(9, 'a'), book(8, 'c')],
      remoteNotes: [note(9, 'same'), note(8, 'new there')],
    );

    expect(
      [p.booksOnlyHere, p.notesOnlyHere, p.booksOnlyThere, p.notesOnlyThere],
      [1, 1, 1, 1],
    );
  });
}
