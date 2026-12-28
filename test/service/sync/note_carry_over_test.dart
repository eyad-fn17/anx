import 'package:anx_reader/service/sync/note_carry_over.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps recent edits only, remapped to the downloaded book ids', () {
    Map<String, Object?> note(int id, int book, String cfi, String text,
            [String time = '2026-03-01T00:00:00']) =>
        {
          'id': id,
          'book_id': book,
          'cfi': cfi,
          'type': 'highlight',
          'content': text,
          'update_time': time,
        };

    final keep = notesToKeep(
      localBooks: [
        {'id': 1, 'file_md5': 'a'},
        {'id': 2, 'file_md5': 'only-here'},
      ],
      localNotes: [
        note(1, 1, 'new', 'added'),
        note(2, 1, 'old', 'deleted elsewhere', '2026-01-01T00:00:00'),
        note(3, 1, 'edit', 'mine'),
        note(4, 2, 'x', 'no book there'),
      ],
      remoteBooks: [
        {'id': 7, 'file_md5': 'a'},
      ],
      remoteNotes: [note(9, 7, 'edit', 'theirs', '2026-02-15T00:00:00')],
      since: DateTime(2026, 2),
    );

    expect(keep.added.map((n) => (n['content'], n['book_id'], n['id'])),
        [('added', 7, null)]);
    expect(keep.updated.map((n) => (n['content'], n['id'])), [('mine', 9)]);
    expect(keep.skipped, 1);
  });
}
