import 'dart:io';

import 'package:archive/archive.dart';

const _maxBytes = 500 * 1024 * 1024;

/// Replaces each ZIP in [files] with the books inside it, written under [out].
/// A ZIP without books (or unreadable) is kept, so it is reported as
/// unsupported.
Future<List<File>> expandZips(
  List<File> files,
  List<String> allowed,
  Directory out,
) async {
  final result = <File>[];
  var folder = 0;
  for (final file in files) {
    final books = <File>[];
    if (file.path.toLowerCase().endsWith('.zip')) {
      try {
        var total = 0;
        final zip = ZipDecoder().decodeBytes(await file.readAsBytes());
        for (final entry in zip.files) {
          // Only the base name, so an entry can't write outside [out].
          final name = entry.name.split(RegExp(r'[/\\]')).last;
          if (!entry.isFile ||
              name.startsWith('.') ||
              !allowed.contains(name.split('.').last.toLowerCase())) {
            continue;
          }
          total += entry.size;
          if (total > _maxBytes) break;
          final target = File('${out.path}/${folder++}/$name');
          await target.create(recursive: true);
          await target.writeAsBytes(entry.content as List<int>);
          books.add(target);
        }
      } catch (_) {
        // Not a readable ZIP.
      }
    }
    result.addAll(books.isEmpty ? [file] : books);
  }
  return result;
}
