import 'package:anx_reader/service/book_lock.dart';
import 'dart:io';

import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/ai/tools/input/book_content_search_input.dart';
import 'package:anx_reader/service/ai/tools/repository/book_content_search_repository.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/utils/log/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Searches the text of every downloaded book, one at a time.
class LibrarySearchPage extends ConsumerStatefulWidget {
  const LibrarySearchPage({super.key, required this.query});

  final String query;

  @override
  ConsumerState<LibrarySearchPage> createState() => _LibrarySearchPageState();
}

class _LibrarySearchPageState extends ConsumerState<LibrarySearchPage> {
  final List<(Book, List<(String, Map)>)> _hits = [];
  int _done = 0;
  int _total = 0;
  int _skipped = 0;
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    // Zero idle time closes each book's hidden reader before the next opens.
    final repository = BookContentSearchRepository(
      sessionIdleTimeout: Duration.zero,
    );
    final books = await bookDao.selectNotDeleteBooks();
    if (!mounted) return;
    setState(() => _total = books.length);
    for (final book in books) {
      if (!mounted) return;
      try {
        if (BookLock.isLocked(book) ||
            !File(book.fileFullPath).existsSync()) {
          _skipped++;
        } else {
          final result = await repository.search(BookContentSearchInput(
            bookId: book.id,
            keyword: widget.query,
          ));
          final matches = [
            for (final chapter in result['results'] as List)
              for (final match in chapter['matches'] as List)
                ('${chapter['chapterTitle']}', match as Map),
          ];
          if (matches.isNotEmpty) _hits.add((book, matches));
          if (result['completed'] != true) _skipped++;
        }
      } catch (e) {
        AnxLog.warning('Library search failed for book ${book.id}: $e');
        _skipped++;
      }
      if (mounted) setState(() => _done++);
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final status = [
      _running ? 'Searching $_done of $_total' : 'Searched $_total books',
      '${_hits.length} with matches',
      if (_skipped > 0) '$_skipped skipped or incomplete',
    ].join(' · ');
    return Scaffold(
      appBar: AppBar(title: Text('“${widget.query}” in books')),
      body: Column(
        children: [
          if (_running)
            LinearProgressIndicator(
              value: _total == 0 ? null : _done / _total,
            ),
          Padding(padding: const EdgeInsets.all(12), child: Text(status)),
          Expanded(
            child: ListView(
              children: [
                for (final (book, matches) in _hits)
                  ExpansionTile(
                    title: Text(book.title),
                    subtitle: Text('${matches.length} passages shown'),
                    children: [
                      for (final (chapter, match) in matches)
                        ListTile(
                          title: Text(
                            '…${match['pre']} ${match['match']} ${match['post']}…',
                          ),
                          subtitle: Text(chapter),
                          onTap: () => pushToReadingPage(
                            ref,
                            context,
                            book,
                            cfi: '${match['cfi']}',
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
