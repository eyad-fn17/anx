import 'package:anx_reader/theme/anx_design.dart';
import 'package:anx_reader/widgets/bookshelf/book_caption.dart';
import 'package:anx_reader/page/book_detail.dart';
import 'package:anx_reader/widgets/bookshelf/book_panel.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/enums/book_sync_status.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/providers/sync_status.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/widgets/bookshelf/book_cover.dart';
import 'package:anx_reader/widgets/bookshelf/book_sync_status_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BookItem extends ConsumerWidget {
  const BookItem({
    super.key,
    required this.book,
    this.inShelf = false,
  });

  final Book book;

  /// On the library grid, holding shows the details panel.
  final bool inShelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> handleLongPress(BuildContext context) async {
      if (inShelf) {
        selectedBookId.value = book.id;
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BookDetail(book: book)),
      );
    }

    BookSyncStatusEnum bookSyncStatus =
        ref.watch(syncStatusProvider).whenOrNull(data: (data) {
              if (data.downloading.contains(book.id)) {
                return BookSyncStatusEnum.downloading;
              } else if (data.uploading.contains(book.id)) {
                return BookSyncStatusEnum.uploading;
              } else if (data.localOnly.contains(book.id)) {
                return BookSyncStatusEnum.localOnly;
              } else if (data.remoteOnly.contains(book.id)) {
                return BookSyncStatusEnum.remoteOnly;
              } else if (data.both.contains(book.id)) {
                return BookSyncStatusEnum.both;
              } else if (data.nonExistent.contains(book.id)) {
                return BookSyncStatusEnum.nonExistent;
              } else {
                return BookSyncStatusEnum.checking;
              }
            }) ??
            BookSyncStatusEnum.checking;

    return GestureDetector(
      onTap: () {
        selectedBookId.value = null;
        pushToReadingPage(ref, context, book);
      },
      onLongPress: () {
        handleLongPress(context);
      },
      onSecondaryTap: () {
        handleLongPress(context);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Hero(
              tag: book.coverFullPath,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AnxRadius.cover),
                  boxShadow: [
                    if (!Prefs().eInkMode)
                      const BoxShadow(
                        color: Color(0x29111532),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: BookCover(book: book),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          BookCaption(
            title: book.title,
            author: book.author,
            progress: book.readingPercentage,
            status: Prefs().webdavStatus
                ? BookSyncStatusIcon(syncStatus: bookSyncStatus)
                : null,
          ),
        ],
      ),
    );
  }
}
