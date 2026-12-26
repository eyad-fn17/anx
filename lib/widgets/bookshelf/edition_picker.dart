import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/library/library_meta.dart';
import 'package:flutter/material.dart';

Future<List<Book>> editionsOf(Book book) async {
  final meta = LibraryMeta.all();
  final ids = [
    for (final e in meta.entries)
      if ((e.value as Map)['editionOf'] == book.id) int.parse(e.key),
  ];
  return bookDao.selectBooksByIds(ids);
}

/// Asks which copy to open when a book has several. Null when dismissed.
Future<Book?> pickEdition(BuildContext context, Book book) async {
  final others = await editionsOf(book);
  if (others.isEmpty || !context.mounted) return book;
  return showDialog<Book>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Choose edition'),
      children: [
        for (final b in [book, ...others])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, b),
            child: Text(
              '${b.filePath.split('.').last.toUpperCase()} · ${b.title} · '
              '${(b.readingPercentage * 100).round()}%',
            ),
          ),
      ],
    ),
  );
}
