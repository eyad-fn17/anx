import 'package:anx_reader/service/sync/remap_book_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('follows the book, not the row id, and remembers missing books', () {
    Map<String, Object?> book(int id, String md5) =>
        {'id': id, 'file_md5': md5};
    final first = remapBookIds(
      [
        {'id': 1},
        {'id': 2},
      ],
      [book(1, 'a'), book(2, 'b')],
      [book(1, 'other'), book(5, 'a')],
    );
    expect(first.map((e) => e['id']), [5, -1]);

    final back = remapBookIds(first, [], [book(9, 'b'), book(5, 'a')]);
    expect(back.map((e) => e['id']), [5, 9]);
  });
}
