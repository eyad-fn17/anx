import 'package:anx_reader/service/sync/sync_preview.dart';

/// Re-points saved entries that hold a book row id after the database has been
/// replaced. Books are matched by file hash, which is then kept in the entry.
List<Map<String, dynamic>> remapBookIds(
  List<Map<String, dynamic>> entries,
  Rows oldBooks,
  Rows newBooks,
) {
  final hashes = {for (final b in oldBooks) b['id']: b['file_md5']};
  final ids = {
    for (final b in newBooks)
      if (b['is_deleted'] != 1) b['file_md5']: b['id'],
  };
  return [
    for (final entry in entries)
      switch (entry['md5'] ?? hashes[entry['id']]) {
        null || '' => entry,
        // -1 matches no book until this one is in the library again.
        final md5 => {...entry, 'md5': md5, 'id': ids[md5] ?? -1},
      },
  ];
}
