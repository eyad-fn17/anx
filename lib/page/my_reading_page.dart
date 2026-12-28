import 'dart:convert';
import 'package:anx_reader/dao/database.dart';
import 'package:anx_reader/service/reading_csv.dart';
import 'package:anx_reader/utils/save_file_to_download.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:anx_reader/page/year_in_books_page.dart';
import 'package:anx_reader/page/book_website_page.dart';
import 'package:anx_reader/service/hardcover.dart';
import 'package:anx_reader/service/open_library.dart';
import 'package:anx_reader/service/library_recommend.dart';
import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/dao/reading_time.dart';
import 'package:anx_reader/service/my_lists.dart';
import 'package:anx_reader/widgets/book_detail/discover_sheets.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:anx_reader/widgets/journal_dialog.dart';
import 'package:flutter/material.dart';

/// Daily goal, saved words and books to read later.
class MyReadingPage extends ConsumerStatefulWidget {
  const MyReadingPage({super.key});

  @override
  ConsumerState<MyReadingPage> createState() => _MyReadingPageState();
}

class _MyReadingPageState extends ConsumerState<MyReadingPage> {
  late final Future<int> _today = readingTimeDao.selectReadingTimeToday();
  Future<List<OnlineBook>>? _forYou;

  Future<List<OnlineBook>> _recommend() async {
    final library = await bookDao.selectNotDeleteBooks();
    return hardcoverToken.isEmpty
        ? recommendForLibrary(library)
        : hardcoverForLibrary(library);
  }

  Widget _suggestions() {
    // Only goes online once asked.
    if (_forYou == null) {
      return Center(
        child: FilledButton.icon(
          onPressed: () => setState(() {
            _forYou = _recommend();
          }),
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Suggest books from my library'),
        ),
      );
    }
    return FutureBuilder<List<OnlineBook>>(
      future: _forYou,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final books = snapshot.data ?? const <OnlineBook>[];
        if (books.isEmpty) {
          return const Center(child: Text('No suggestions right now.'));
        }
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final book in books)
              RecommendationTile(key: ValueKey(book.key), book: book),
          ],
        );
      },
    );
  }

  Future<void> _editNote(String title, String entry) async {
    final date = entry.split(' · ').first;
    var note = entry.contains(' · ') ? entry.substring(date.length + 3) : '';
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: note,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Your thoughts'),
          onChanged: (value) => note = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (save != true) return;
    await finishLog.add(title, note.isEmpty ? date : '$date · $note');
    if (mounted) setState(() {});
  }

  // A copy is saved to Downloads about once a week.
  Widget _backupNote() {
    final last = Prefs().prefs.getString('lastBackup');
    return ListTile(
      leading: const Icon(Icons.backup_outlined),
      title: Text(last == null
          ? 'No backup yet'
          : 'Last backup: ${last.substring(0, 10)}'),
      subtitle: const Text('Saved to Downloads weekly (Android 10+).'),
    );
  }

  int _goal = Prefs().prefs.getInt('dailyGoalMinutes') ?? 20;

  void _changeGoal(int by) {
    setState(() => _goal = (_goal + by).clamp(5, 240));
    Prefs().prefs.setInt('dailyGoalMinutes', _goal);
  }

  late final Future<int> _week = readingTimeDao
      .selectReadingTimeOfWeek(DateTime.now())
      .then((days) => days.fold<int>(0, (a, b) => a + b));
  late final Future<int> _finished = booksFinishedIn(DateTime.now().year);
  int _weekGoal = Prefs().prefs.getInt('weeklyGoalMinutes') ?? 150;
  int _yearGoal = Prefs().prefs.getInt('yearlyGoalBooks') ?? 12;

  Widget _goalRow(
    Future<int> future,
    String Function(int value) label,
    int Function(int raw) convert,
    int goal,
    void Function(int by) change,
    int step,
  ) =>
      FutureBuilder<int>(
        future: future,
        builder: (context, snapshot) {
          final value = convert(snapshot.data ?? 0);
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label(value),
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                        value: (value / goal).clamp(0.0, 1.0)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Lower goal',
                icon: const Icon(Icons.remove),
                onPressed: () => change(-step),
              ),
              IconButton(
                tooltip: 'Raise goal',
                icon: const Icon(Icons.add),
                onPressed: () => change(step),
              ),
            ],
          );
        },
      );

  Widget _goalCard() => Card(
        margin: const EdgeInsets.all(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _goalRow(_today, (v) => 'Today: $v of $_goal minutes',
                  (s) => s ~/ 60, _goal, _changeGoal, 5),
              _goalRow(_week, (v) => 'This week: $v of $_weekGoal minutes',
                  (s) => s ~/ 60, _weekGoal, (by) {
                setState(
                    () => _weekGoal = (_weekGoal + by).clamp(15, 1680));
                Prefs().prefs.setInt('weeklyGoalMinutes', _weekGoal);
              }, 15),
              _goalRow(_finished, (v) => 'This year: $v of $_yearGoal books',
                  (n) => n, _yearGoal, (by) {
                setState(() => _yearGoal = (_yearGoal + by).clamp(1, 365));
                Prefs().prefs.setInt('yearlyGoalBooks', _yearGoal);
              }, 1),
            ],
          ),
        ),
      );

  Widget _list(
    SavedList list,
    String empty, {
    void Function(String, String)? onTap,
    bool canFind = false,
  }) {
    final items = list.items;
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final (title, subtitle) = items[i];
        return ListTile(
          title: Text(title),
          subtitle: Text(subtitle),
          onTap: onTap == null ? null : () => onTap(title, subtitle),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canFind)
                IconButton(
                  tooltip: 'Find on my website',
                  icon: const Icon(Icons.travel_explore),
                  onPressed: () => findOnMyWebsite(context, ref, title),
                ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await list.remove(title);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('My reading'),
            actions: [
              IconButton(
                tooltip: 'Export reading time (CSV)',
                icon: const Icon(Icons.file_download_outlined),
                onPressed: () async {
                  final db = await DBHelper().database;
                  final rows = await db.rawQuery(
                    'SELECT r.date, b.title, b.author, r.reading_time '
                    'FROM tb_reading_time r JOIN tb_books b ON b.id = r.book_id '
                    'ORDER BY r.date',
                  );
                  await saveFileToDownload(
                    bytes: utf8.encode(readingCsv(rows)),
                    fileName: 'reading-time.csv',
                    mimeType: 'text/csv',
                  );
                },
              ),
              IconButton(
                tooltip: 'Reading sessions',
                icon: const Icon(Icons.history),
                onPressed: () => showJournal(
                  context,
                  title: 'Reading sessions',
                  journal: Journal.sessions,
                  tile: (e) => ListTile(
                    title: Text('${e['title']}'),
                    subtitle: Text(journalTime(e['start'])),
                    trailing:
                        Text('${((e['seconds'] as int) / 60).ceil()} min'),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const YearInBooksPage()),
                ),
                icon: const Icon(Icons.insights),
                label: const Text('Year in books'),
              ),
            ],
          ),
          body: Column(
            children: [
              _goalCard(),
              _backupNote(),
              const TabBar(
                tabs: [
                  Tab(text: 'For you'),
                  Tab(text: 'Words'),
                  Tab(text: 'Later'),
                  Tab(text: 'Finished'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _suggestions(),
                    _list(savedWords, 'Words you look up appear here.'),
                    _list(wantToRead,
                        'Bookmark a book under Similar books to add it.',
                        onTap: openGoodreads,
                        canFind: true),
                    _list(finishLog, 'Books you finish appear here.',
                        onTap: _editNote),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
