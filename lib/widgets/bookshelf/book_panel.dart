import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/page/book_detail.dart';
import 'package:anx_reader/providers/book_list.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/widgets/bookshelf/book_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The book whose details panel is open in the library.
final selectedBookId = ValueNotifier<int?>(null);

Offset? _pressedAt;

String _percent(Book book) => '${(book.readingPercentage * 100).round()}%';

/// After finishing a book in a folder, the next unread one in title order.
Book? _nextInSeries(List<Book> books, Book finished) {
  if (finished.groupId == 0) return null;
  String order(Book book) => book.title.toLowerCase().replaceAllMapped(
      RegExp(r'\d+'), (m) => m[0]!.padLeft(6, '0'));
  final later = books
      .where((b) =>
          b.groupId == finished.groupId &&
          b.readingPercentage == 0 &&
          order(b).compareTo(order(finished)) > 0)
      .toList()
    ..sort((a, b) => order(a).compareTo(order(b)));
  return later.isEmpty ? null : later.first;
}

Book? _resumeBook(List<Book> books) {
  final lastId = Prefs().prefs.getInt('lastReadBook');
  for (final book in books) {
    if (book.id != lastId) continue;
    if (book.readingPercentage < 0.98) return book;
    final next = _nextInSeries(books, book);
    if (next != null) return next;
  }
  final started = books
      .where((b) => b.readingPercentage > 0 && b.readingPercentage < 0.98)
      .toList()
    ..sort((a, b) => b.updateTime.compareTo(a.updateTime));
  return started.isEmpty ? null : started.first;
}

/// Adds "Continue reading" and the details panel around the library grid.
/// The panel sits at the side on wide screens and at the bottom on phones.
class BookshelfFrame extends ConsumerWidget {
  const BookshelfFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(bookListProvider).whenOrNull(
              data: (groups) => groups.expand((group) => group).toList(),
            ) ??
        <Book>[];

    void open(Book book) {
      pushToReadingPage(ref, context, book);
      selectedBookId.value = null;
    }

    return ValueListenableBuilder<int?>(
      valueListenable: selectedBookId,
      builder: (_, id, __) {
        Book? selected;
        for (final book in books) {
          if (book.id == id) selected = book;
        }
        final resume = _resumeBook(books);
        return PopScope(
          canPop: selected == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) selectedBookId.value = null;
          },
          child: LayoutBuilder(
            builder: (_, constraints) {
              // The panel floats over the grid, so nothing jumps around.
              return Stack(
                children: [
                  Positioned.fill(
                    child: Listener(
                      onPointerDown: (e) => _pressedAt =
                          selectedBookId.value == null ? e.position : null,
                      onPointerMove: (e) {
                        final start = _pressedAt;
                        if (start != null &&
                            (e.position - start).distance > 40) {
                          selectedBookId.value = null;
                        }
                      },
                      child: Column(
                        children: [
                          AnimatedSize(
                            duration: const Duration(milliseconds: 250),
                            child: resume == null
                                ? const SizedBox(width: double.infinity)
                                : _continueBar(context, resume, open),
                          ),
                          Expanded(child: child),
                        ],
                      ),
                    ),
                  ),
                  _DockedPanel(area: constraints.biggest, book: selected),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _continueBar(
    BuildContext context,
    Book book,
    void Function(Book) open,
  ) =>
      Card(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: ListTile(
          leading: SizedBox(
            width: 32,
            height: 48,
            child: BookCover(book: book, radius: 4),
          ),
          title: Text(
            book.readingPercentage == 0 ? 'Up next' : 'Continue reading',
            style: const TextStyle(fontSize: 12),
          ),
          subtitle: Text(
            '${book.title} · ${_percent(book)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.play_arrow),
          onTap: () => open(book),
        ),
      );
}

enum _Side { left, right, top, bottom }

/// The details panel. Drag its handle to snap it to any side of the screen.
class _DockedPanel extends StatefulWidget {
  const _DockedPanel({required this.area, required this.book});

  final Size area;
  final Book? book;

  @override
  State<_DockedPanel> createState() => _DockedPanelState();
}

class _DockedPanelState extends State<_DockedPanel> {
  _Side? _saved =
      _Side.values.asNameMap()[Prefs().prefs.getString('panelSide')];
  Offset _drag = Offset.zero;
  bool _dragging = false;

  // A drag or flick moves the panel to the side it was heading for.
  void _release(Velocity velocity) {
    final move = _drag + velocity.pixelsPerSecond * 0.15;
    setState(() {
      _dragging = false;
      _drag = Offset.zero;
      if (move.distance < 60) return;
      _saved = move.dx.abs() > move.dy.abs()
          ? (move.dx < 0 ? _Side.left : _Side.right)
          : (move.dy < 0 ? _Side.top : _Side.bottom);
      Prefs().prefs.setString('panelSide', _saved!.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    final wide = area.width >= 600;
    final side = _saved ?? (wide ? _Side.right : _Side.bottom);
    // Stay above the floating navigation bar on phones.
    final height =
        area.height - (wide ? 0 : MediaQuery.paddingOf(context).bottom + 70);
    final width = wide ? 380.0 : area.width * 0.85;
    final (rect, from) = switch (side) {
      _Side.left => (Rect.fromLTWH(0, 0, width, height), const Offset(-1, 0)),
      _Side.right => (
          Rect.fromLTWH(area.width - width, 0, width, height),
          const Offset(1, 0)
        ),
      _Side.top => (
          Rect.fromLTWH(0, 0, area.width, height * 0.72),
          const Offset(0, -1)
        ),
      _Side.bottom => (
          Rect.fromLTWH(0, height * 0.25, area.width, height * 0.75),
          const Offset(0, 1)
        ),
    };
    final book = widget.book;

    return AnimatedPositioned.fromRect(
      duration: _dragging ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      rect: rect.shift(_drag),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (panel, animation) => SlideTransition(
          position:
              Tween(begin: from, end: Offset.zero).animate(animation),
          child: FadeTransition(opacity: animation, child: panel),
        ),
        child: book == null
            ? const SizedBox.shrink()
            : KeyedSubtree(key: ValueKey(book.id), child: _card(book)),
      ),
    );
  }

  Widget _card(Book book) => Card(
        margin: const EdgeInsets.all(8),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            BookDetail(
              key: ValueKey(book.id),
              book: book,
              onClose: () => selectedBookId.value = null,
            ),
            // Handle along the top, clear of the close button.
            Positioned(
              top: 0,
              left: 64,
              right: 64,
              height: 48,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => setState(() => _dragging = true),
                onPanUpdate: (d) => setState(() => _drag += d.delta),
                onPanEnd: (d) => _release(d.velocity),
                onPanCancel: () => _release(Velocity.zero),
                child: const Center(child: Icon(Icons.drag_handle)),
              ),
            ),
          ],
        ),
      );
}
