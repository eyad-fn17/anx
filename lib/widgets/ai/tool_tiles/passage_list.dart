import 'dart:convert';

import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/page/reading_page.dart';
import 'package:anx_reader/service/book.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Passages found by the book search tool; tapping one opens it.
class PassageList extends ConsumerWidget {
  const PassageList({super.key, required this.output});

  final String output;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int bookId;
    final passages = <(String, Map)>[];
    try {
      final json = jsonDecode(output) as Map;
      final data = (json['data'] ?? json) as Map;
      bookId = data['bookId'] as int;
      for (final chapter in data['results'] as List) {
        for (final match in chapter['matches'] as List) {
          passages.add(('${chapter['chapterTitle']}', match as Map));
        }
      }
    } catch (_) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        for (final (chapter, match) in passages.take(10))
          ListTile(
            dense: true,
            leading: const Icon(Icons.format_quote),
            title: Text(
              '…${match['pre']} ${match['match']} ${match['post']}…',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(chapter),
            onTap: () async {
              final cfi = '${match['cfi']}';
              final player = epubPlayerKey.currentState;
              if (player != null && player.widget.book.id == bookId) {
                player.goToCfi(cfi);
                return;
              }
              final book = await bookDao.selectBookById(bookId);
              if (context.mounted) {
                await pushToReadingPage(ref, context, book, cfi: cfi);
              }
            },
          ),
      ],
    );
  }
}
