import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/dao/reading_time.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/library_recommend.dart';
import 'package:anx_reader/service/my_lists.dart';
import 'package:anx_reader/widgets/bookshelf/book_cover.dart';
import 'package:flutter/material.dart';

class _Year {
  _Year(this.seconds, this.days, this.finished, this.read);

  final int seconds;
  final int days;
  final List<Book> finished;

  /// Books read this year, the most read first.
  final List<Book> read;
}

Future<int> booksFinishedIn(int year) async =>
    (await _loadYear(year)).finished.length;

Future<_Year> _loadYear(int year) async {
  final rows = await readingTimeDao.selectDailyByBook();
  final books = await bookDao.selectAllBooks();

  var seconds = 0;
  final days = <String>{};
  final perBook = <int, int>{};
  final lastRead = <int, String>{};
  for (final (bookId, date, time) in rows) {
    if (date.compareTo(lastRead[bookId] ?? '') > 0) lastRead[bookId] = date;
    if (!date.startsWith('$year')) continue;
    seconds += time;
    days.add(date);
    perBook[bookId] = (perBook[bookId] ?? 0) + time;
  }

  // Books finished before the log existed count on the last day they were read.
  final log = {for (final (title, note) in finishLog.items) title: note};
  final finished = books.where((book) {
    final date = log[book.title] ??
        (book.readingPercentage >= 0.98 ? lastRead[book.id] : null);
    return date?.startsWith('$year') ?? false;
  }).toList();

  final read = books.where((book) => perBook.containsKey(book.id)).toList()
    ..sort((a, b) => perBook[b.id]!.compareTo(perBook[a.id]!));
  return _Year(seconds, days.length, finished, read);
}

Future<List<MapEntry<String, int>>> _topGenres(_Year stats) async {
  final counts = <String, int>{};
  final seen = <int>{};
  final books = [...stats.finished, ...stats.read]
      .where((book) => seen.add(book.id))
      .take(15);
  for (final book in books) {
    for (final genre in await genresForBook(book)) {
      counts[genre] = (counts[genre] ?? 0) + 1;
    }
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return sorted.take(5).toList();
}

/// Books finished, hours read and top genres for one year.
class YearInBooksPage extends StatefulWidget {
  const YearInBooksPage({super.key});

  @override
  State<YearInBooksPage> createState() => _YearInBooksPageState();
}

class _YearInBooksPageState extends State<YearInBooksPage> {
  int _year = DateTime.now().year;
  late Future<_Year> _stats;
  late Future<List<MapEntry<String, int>>> _genres;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _stats = _loadYear(_year);
    _genres = _stats.then(_topGenres);
  }

  void _show(int year) => setState(() {
        _year = year;
        _load();
      });

  Widget _number(String value, String label) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
            child: Column(
              children: [
                Text(value, style: Theme.of(context).textTheme.headlineMedium),
                Text(label, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );

  Widget _genreBars() => FutureBuilder<List<MapEntry<String, int>>>(
        future: _genres,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final genres = snapshot.data ?? const <MapEntry<String, int>>[];
          if (genres.isEmpty) {
            return Text(snapshot.hasError
                ? 'Genres need an internet connection.'
                : 'No genres found yet.');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final genre in genres) ...[
                Text('${genre.key} · ${genre.value}'),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                    value: genre.value / genres.first.value),
                const SizedBox(height: 12),
              ],
            ],
          );
        },
      );

  Widget _body(_Year stats) {
    final theme = Theme.of(context).textTheme;
    final hours = stats.seconds / 3600;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            _number('${stats.finished.length}', 'books finished'),
            _number(hours.toStringAsFixed(hours < 10 ? 1 : 0), 'hours read'),
            _number('${stats.days}', 'days reading'),
          ],
        ),
        const SizedBox(height: 24),
        Text('Top genres', style: theme.titleLarge),
        const SizedBox(height: 12),
        _genreBars(),
        if (stats.read.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Most read', style: theme.titleLarge),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(
              width: 40,
              height: 60,
              child: BookCover(book: stats.read.first, radius: 4),
            ),
            title: Text(stats.read.first.title),
            subtitle: Text(stats.read.first.author),
          ),
        ],
        if (stats.finished.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Finished', style: theme.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final book in stats.finished)
                SizedBox(width: 70, height: 105, child: BookCover(book: book)),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('$_year in books'),
          actions: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _show(_year - 1),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed:
                  _year < DateTime.now().year ? () => _show(_year + 1) : null,
            ),
          ],
        ),
        body: FutureBuilder<_Year>(
          future: _stats,
          builder: (context, snapshot) => snapshot.hasData &&
                  snapshot.connectionState == ConnectionState.done
              ? _body(snapshot.data!)
              : const Center(child: CircularProgressIndicator()),
        ),
      );
}
