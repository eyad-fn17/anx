import 'package:anx_reader/service/sync/note_carry_over.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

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

    final keep = carryOver((
      books: [
        {'id': 1, 'file_md5': 'a'},
        {'id': 2, 'file_md5': 'only-here'},
      ],
      notes: [
        note(1, 1, 'new', 'added'),
        note(2, 1, 'old', 'deleted elsewhere', '2026-01-01T00:00:00'),
        note(3, 1, 'edit', 'mine'),
        note(4, 2, 'x', 'no book there'),
      ],
      times: <Map<String, Object?>>[],
    ), (
      books: [
        {'id': 7, 'file_md5': 'a'},
      ],
      notes: [note(9, 7, 'edit', 'theirs', '2026-02-15T00:00:00')],
      times: <Map<String, Object?>>[],
    ), since: DateTime(2026, 2));

    expect(keep.added.map((n) => (n['content'], n['book_id'], n['id'])),
        [('added', 7, null)]);
    expect(keep.updated.map((n) => (n['content'], n['id'])), [('mine', 9)]);
    expect(keep.skipped, 1);
  });

  test('writes newer positions and reading time into a real database',
      () async {
    final db =
        await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await db.execute('CREATE TABLE tb_books (id INTEGER PRIMARY KEY, '
        'file_md5 TEXT, last_read_position TEXT, reading_percentage REAL, '
        'update_time TEXT)');
    await db.execute('CREATE TABLE tb_notes (id INTEGER PRIMARY KEY)');
    await db.execute('CREATE TABLE tb_reading_time (id INTEGER PRIMARY KEY, '
        'book_id INTEGER, date TEXT, reading_time INTEGER)');
    await db.insert('tb_books', {
      'id': 7,
      'file_md5': 'a',
      'last_read_position': 'old',
      'update_time': '2026-02-10T00:00:00',
    });
    await db.insert('tb_reading_time',
        {'id': 1, 'book_id': 7, 'date': '2026-03-01', 'reading_time': 100});

    Map<String, Object?> time(String date, int seconds) =>
        {'book_id': 1, 'date': date, 'reading_time': seconds};
    final keep = carryOver((
      books: [
        {
          'id': 1,
          'file_md5': 'a',
          'last_read_position': 'new',
          'reading_percentage': 0.5,
          'update_time': '2026-03-01T00:00:00',
        },
      ],
      notes: <Map<String, Object?>>[],
      times: [
        time('2026-01-01', 999),
        time('2026-03-01', 160),
        time('2026-03-02', 30),
      ],
    ), (
      books: await db.query('tb_books'),
      notes: <Map<String, Object?>>[],
      times: await db.query('tb_reading_time'),
    ), since: DateTime(2026, 2, 20));
    await applyCarryOver(db, keep);

    final book = (await db.query('tb_books')).single;
    expect([book['last_read_position'], book['reading_percentage']],
        ['new', 0.5]);
    final times = await db.query('tb_reading_time', orderBy: 'date');
    expect(times.map((r) => (r['date'], r['reading_time'])),
        [('2026-03-01', 160), ('2026-03-02', 30)]);
  });
}
