import 'dart:io';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/dao/tag.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/page/book_website_page.dart';
import 'package:anx_reader/page/metadata_editor_page.dart';
import 'package:anx_reader/providers/book_list.dart';
import 'package:anx_reader/providers/sync.dart';
import 'package:anx_reader/providers/tags.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/service/library/library_logic.dart';
import 'package:anx_reader/service/library/library_meta.dart';
import 'package:anx_reader/service/library/series_lookup.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:anx_reader/widgets/bookshelf/epub_repair_dialog.dart';
import 'package:anx_reader/widgets/common/ask_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Filters, shelves, series, duplicates and bulk actions.
class LibraryManagerPage extends ConsumerStatefulWidget {
  const LibraryManagerPage({super.key});

  @override
  ConsumerState<LibraryManagerPage> createState() => _LibraryManagerState();
}

class _LibraryManagerState extends ConsumerState<LibraryManagerPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 4, vsync: this);
  Map<int, Book> _books = {};
  List<BookFacts> _facts = [];
  LibFilter _filter = LibFilter();
  final _selected = <int>{};
  bool _loading = true;
  String? _working;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final books = await bookDao.selectNotDeleteBooks();
    final tags = {for (final t in await tagDao.fetchAllTags()) t.id: t.name};
    final bookTags = await bookTagDao.bookIdToTagIds();
    final opened = {
      for (final row in await bookDao.rawQueryList(
        'SELECT book_id, MAX(date) AS d FROM tb_reading_time '
        'GROUP BY book_id',
        mapper: (r) => r,
      ))
        row['book_id'] as int?: DateTime.tryParse('${row['d']}'),
    };
    // Highlights that have no note written on them yet.
    final unfinished = {
      ...await bookDao.rawQueryList(
        "SELECT DISTINCT book_id FROM tb_notes WHERE type != 'bookmark' "
        "AND (reader_note IS NULL OR reader_note = '')",
        mapper: (r) => r['book_id'] as int?,
      ),
    };
    final meta = LibraryMeta.all();
    final favorites = LibraryMeta.favAuthors;
    final facts = [
      for (final b in books)
        () {
          final m = meta['${b.id}'] as Map<String, dynamic>? ?? {};
          final file = File(b.fileFullPath);
          return BookFacts(
            id: b.id,
            title: b.title,
            author: b.author,
            format: b.filePath.split('.').last.toLowerCase(),
            added: b.createTime,
            opened: opened[b.id],
            progress: b.readingPercentage,
            bytes: file.existsSync() ? file.lengthSync() : 0,
            md5: b.md5,
            tags: [
              for (final id in bookTags[b.id] ?? const <int>[])
                if (tags[id] != null) tags[id]!,
            ],
            shelves: (m['shelves'] as List?)?.cast<String>() ?? const [],
            series: m['series'] as String?,
            seriesNo: (m['seriesNo'] as num?)?.toDouble(),
            unfinishedNotes: unfinished.contains(b.id),
            favAuthor: favorites.contains(b.author),
            hidden: m['hidden'] == true,
            pinned: m['pinned'] == true,
          );
        }(),
    ];
    if (!mounted) return;
    setState(() {
      _books = {for (final b in books) b.id: b};
      _facts = facts;
      _selected.retainAll(_books.keys);
      _loading = false;
    });
  }

  Future<void> _reload() async {
    await ref.read(bookListProvider.notifier).refresh();
    await _load();
  }

  Future<void> _open(Book book) async {
    await pushToReadingPage(ref, context, book);
    await _load();
  }

  Future<void> _edit(Book book) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MetadataEditorPage(book: book)),
    );
    await _load();
  }

  Future<bool> _confirm(String question) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(question),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('OK'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _delete(List<Book> books) async {
    if (!await _confirm('Delete ${books.length} book(s) and their files?')) {
      return;
    }
    for (final book in books) {
      await bookDao.updateBook(book.copyWith(isDeleted: true));
      for (final path in [book.fileFullPath, book.coverFullPath]) {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      }
    }
    await _reload();
  }

  Future<void> _asEditions(List<Book> books) async {
    if (books.length < 2) return;
    // The copy read furthest is the one shown on the shelf.
    books.sort((a, b) => b.readingPercentage.compareTo(a.readingPercentage));
    final main = books.first.id;
    await LibraryMeta.setBook(main, {'editionOf': null});
    final meta = LibraryMeta.all();
    final ids = {for (final b in books) b.id};
    for (final id in _books.keys) {
      // Also move copies that already belonged to one of these books.
      final parent = (meta['$id'] as Map?)?['editionOf'];
      if (id != main && (ids.contains(id) || ids.contains(parent))) {
        await LibraryMeta.setBook(id, {'editionOf': main});
      }
    }
    AnxToast.show('Shown as one book. Tap it to choose an edition.');
    await _reload();
  }

  Future<void> _bulk(String action) async {
    final books = [for (final id in _selected) _books[id]!];
    switch (action) {
      case 'Move to shelf':
        final shelf = await askText(context, 'Shelf (empty removes; / nests)');
        if (shelf == null) return;
        for (final b in books) {
          await LibraryMeta.setBook(b.id, {
            'shelves': shelf.isEmpty ? null : [shelf],
          });
        }
      case 'Add tag':
        final name = await askText(context, 'Tag');
        if (name == null || name.isEmpty) return;
        final tagId = await tagDao.insertTag(name);
        for (final b in books) {
          await bookTagDao.addRelation(bookId: b.id, tagId: tagId);
        }
        ref.invalidate(tagListProvider);
      case 'Set author':
        final author = await askText(context, 'Author');
        if (author == null || author.isEmpty) return;
        for (final b in books) {
          await bookDao.updateBook(b.copyWith(author: author));
        }
      case 'Pin / unpin' || 'Hide / unhide':
        final key = action.startsWith('Pin') ? 'pinned' : 'hidden';
        final on = !books.every((b) => LibraryMeta.book(b.id)[key] == true);
        for (final b in books) {
          await LibraryMeta.setBook(b.id, {key: on});
        }
      case 'Download' || 'Remove local copy':
        if (!Prefs().webdavStatus) {
          AnxToast.show('Turn on WebDAV sync first.');
          return;
        }
        final sync = ref.read(syncProvider.notifier);
        for (final b in books) {
          action == 'Download'
              ? await sync.downloadBook(b)
              : await sync.releaseBook(b);
        }
      case 'Export':
        final files = [
          for (final b in books)
            if (File(b.fileFullPath).existsSync()) XFile(b.fileFullPath),
        ];
        if (files.isEmpty) return;
        final box = context.findRenderObject() as RenderBox;
        await SharePlus.instance.share(
          ShareParams(
            files: files,
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      case 'Merge as editions':
        await _asEditions(books);
      case 'Delete':
        await _delete(books);
    }
    _selected.clear();
    await _reload();
  }

  Future<void> _editFilter() async {
    final f = LibFilter.fromJson(_filter.toJson());
    Set<String> values(Iterable<String> all) => {'', ...all};
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          Widget choice(
            String label,
            String value,
            Set<String> options,
            void Function(String) onPick,
          ) =>
              DropdownButtonFormField<String>(
                initialValue: options.contains(value) ? value : '',
                decoration: InputDecoration(labelText: label),
                items: [
                  for (final o in options)
                    DropdownMenuItem(
                        value: o, child: Text(o.isEmpty ? 'Any' : o)),
                ],
                onChanged: (v) => onPick(v ?? ''),
              );
          Widget number(String label, num value, void Function(num) onSet) =>
              TextFormField(
                initialValue: value == 0 ? '' : '$value',
                decoration: InputDecoration(labelText: label),
                keyboardType: TextInputType.number,
                onChanged: (v) => onSet(num.tryParse(v) ?? 0),
              );
          Widget toggle(String label, bool value, void Function(bool) onSet) =>
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                value: value,
                onChanged: (v) => set(() => onSet(v)),
              );
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.75,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  choice(
                    'Status',
                    f.status == ReadStatus.any ? '' : f.status.name,
                    values(const ['unread', 'started', 'finished']),
                    (v) => f.status =
                        ReadStatus.values.asNameMap()[v] ?? ReadStatus.any,
                  ),
                  choice(
                    'Format',
                    f.format,
                    values(_facts.map((b) => b.format)),
                    (v) => f.format = v,
                  ),
                  choice(
                    'Shelf',
                    f.shelf,
                    values(_shelves()),
                    (v) => f.shelf = v,
                  ),
                  choice(
                    'Tag',
                    f.tag,
                    values(_facts.expand((b) => b.tags)),
                    (v) => f.tag = v,
                  ),
                  TextFormField(
                    initialValue: f.author,
                    decoration: const InputDecoration(labelText: 'Author'),
                    onChanged: (v) => f.author = v,
                  ),
                  number(
                    'Added within (days)',
                    f.addedWithin,
                    (v) => f.addedWithin = v.toInt(),
                  ),
                  number(
                    'Not opened for (days)',
                    f.notOpened,
                    (v) => f.notOpened = v.toInt(),
                  ),
                  number(
                    'Minimum size (MB)',
                    f.minMb,
                    (v) => f.minMb = v.toDouble(),
                  ),
                  number(
                    'Maximum size (MB)',
                    f.maxMb,
                    (v) => f.maxMb = v.toDouble(),
                  ),
                  toggle(
                    'Opened this year',
                    f.openedThisYear,
                    (v) => f.openedThisYear = v,
                  ),
                  toggle(
                    'Unfinished notes',
                    f.unfinishedNotes,
                    (v) => f.unfinishedNotes = v,
                  ),
                  toggle(
                    'Favorite authors only',
                    f.favOnly,
                    (v) => f.favOnly = v,
                  ),
                  toggle(
                    'Include hidden',
                    f.showHidden,
                    (v) => f.showHidden = v,
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'clear'),
                        child: const Text('Clear'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'save'),
                        child: const Text('Save as shelf'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, 'apply'),
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _filter = result == 'clear' ? LibFilter() : f);
    if (result != 'save') return;
    final name = await askText(context, 'Shelf name');
    if (name == null || name.isEmpty) return;
    await LibraryMeta.setGlobal('shelves', {..._saved(), name: f.toJson()});
    if (mounted) setState(() {});
  }

  Map<String, dynamic> _saved() =>
      (LibraryMeta.global()['shelves'] as Map<String, dynamic>?) ?? {};

  /// Every custom shelf, including the parents of nested ones.
  List<String> _shelves() => {
        for (final b in _facts)
          for (final s in b.shelves)
            for (var i = 0, parts = s.split('/'); i < parts.length; i++)
              parts.take(i + 1).join('/'),
      }.toList()
        ..sort();

  Widget _tile(BookFacts b, {Widget? trailing}) {
    final book = _books[b.id]!;
    return ListTile(
      selected: _selected.contains(b.id),
      leading: SizedBox(
        width: 40,
        child: _selected.contains(b.id)
            ? const Icon(Icons.check_circle)
            : Image.file(
                File(book.coverFullPath),
                errorBuilder: (_, __, ___) => const Icon(Icons.book),
              ),
      ),
      title: Text(
        '${b.pinned ? '📌 ' : ''}${b.title}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${b.author} · ${b.format.toUpperCase()} · '
        '${(b.progress * 100).round()}% · '
        '${(b.bytes / 1048576).toStringAsFixed(1)} MB · '
        'added ${b.added.toIso8601String().substring(0, 10)}'
        '${b.hidden ? ' · hidden' : ''}',
      ),
      onTap: () => _selected.isEmpty ? _open(book) : _toggle(b.id),
      onLongPress: () => _toggle(b.id),
      trailing: trailing ??
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _edit(book),
          ),
    );
  }

  void _toggle(int id) => setState(
        () => _selected.contains(id) ? _selected.remove(id) : _selected.add(id),
      );

  Widget _booksTab() {
    final shown = _filter.apply(_facts);
    return Column(
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: _editFilter,
              icon: const Icon(Icons.filter_list),
              label: Text('Filter (${shown.length})'),
            ),
            const Spacer(),
            DropdownButton<LibSort>(
              value: _filter.sort,
              items: [
                for (final s in LibSort.values)
                  DropdownMenuItem(value: s, child: Text(s.name)),
              ],
              onChanged: (s) => setState(() => _filter.sort = s!),
            ),
            IconButton(
              icon: Icon(
                _filter.asc ? Icons.arrow_upward : Icons.arrow_downward,
              ),
              onPressed: () => setState(() => _filter.asc = !_filter.asc),
            ),
          ],
        ),
        Expanded(
          child: ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) => _tile(shown[i]),
          ),
        ),
      ],
    );
  }

  Widget _shelvesTab() {
    Widget shelf(
      String label,
      LibFilter filter, {
      double indent = 0,
      Widget? trailing,
    }) =>
        ListTile(
          contentPadding: EdgeInsets.only(left: 16 + indent, right: 16),
          title: Text(label),
          subtitle: Text('${filter.apply(_facts).length} books'),
          trailing: trailing,
          onTap: () {
            setState(() => _filter = LibFilter.fromJson(filter.toJson()));
            _tabs.animateTo(0);
          },
        );
    return ListView(
      children: [
        for (final s in smartShelves().entries) shelf(s.key, s.value),
        const Divider(),
        for (final s in _saved().entries)
          shelf(
            s.key,
            LibFilter.fromJson(s.value as Map<String, dynamic>),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await LibraryMeta.setGlobal('shelves', _saved()..remove(s.key));
                if (mounted) setState(() {});
              },
            ),
          ),
        for (final path in _shelves())
          shelf(
            path.split('/').last,
            LibFilter(shelf: path),
            indent: 24.0 * (path.split('/').length - 1),
          ),
      ],
    );
  }

  /// Fills in series from the files, the titles and then Wikidata.
  Future<void> _findSeries() async {
    final known = {
      ...?(LibraryMeta.global()['series'] as Map<String, dynamic>?),
    };
    var failed = 0;
    // Saved orders are refreshed, once per series.
    final fresh = <String>{};
    for (final b in _facts) {
      final book = _books[b.id]!;
      if (b.series != null && fresh.contains(b.series)) continue;
      if (!mounted) return;
      setState(() => _working = b.title);
      var name = b.series;
      var no = b.seriesNo;
      if (name == null && b.format == 'epub' && b.bytes > 0) {
        final report = await inspectEpub(book.fileFullPath);
        name = report.series;
        no = report.seriesNo;
      }
      final parsed = name == null ? seriesFromTitle(b.title) : null;
      try {
        final found = await lookupSeries(b.title, b.author);
        if (found != null) {
          name ??= found.name;
          known[name] = [
            for (final x in found.books) [x.no, x.title],
          ];
          fresh.add(name);
          no ??= found.books
              .where((x) => sameTitle(x.title, b.title))
              .firstOrNull
              ?.no;
        }
      } catch (_) {
        failed++;
      }
      name ??= parsed?.$1;
      no ??= parsed?.$2;
      if (name != null) {
        await LibraryMeta.setBook(b.id, {'series': name, 'seriesNo': no});
      }
    }
    await LibraryMeta.setGlobal('series', known);
    if (failed > 0) AnxToast.show('$failed online lookup(s) failed.');
    if (!mounted) return;
    setState(() => _working = null);
    await _load();
    // The first book after the ones owned, for each series.
    final next = <String>[];
    String? wanted;
    for (final series in known.entries) {
      final mine = _facts.where((b) => b.series == series.key);
      if (mine.isEmpty) continue;
      final last =
          mine.map((b) => b.seriesNo ?? 0).reduce((a, b) => a > b ? a : b);
      for (final x in series.value as List) {
        final title = x[1] as String;
        if ((x[0] as num) > last &&
            !mine.any((b) => sameTitle(b.title, title))) {
          wanted ??= title;
          next.add('$title (${series.key})');
          break;
        }
      }
    }
    if (next.isNotEmpty &&
        mounted &&
        await _confirm('Next in your series:\n${next.join('\n')}\n\n'
            'Search your website for $wanted?')) {
      await _download(wanted);
    }
  }

  Future<void> _download([String? title]) async {
    if (title != null) return findOnMyWebsite(context, ref, title);
    final file = await Navigator.push<File>(
      context,
      MaterialPageRoute(builder: (_) => const BookWebsitePage()),
    );
    if (file != null && mounted) importBookList([file], context, ref);
  }

  Widget _seriesTab() {
    final owned = <String, List<BookFacts>>{};
    for (final b in _facts.where((b) => b.series != null)) {
      owned.putIfAbsent(b.series!, () => []).add(b);
    }
    final known = LibraryMeta.global()['series'] as Map<String, dynamic>? ?? {};
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.travel_explore),
          title: const Text('Find series and reading order'),
          subtitle: Text(_working ?? 'Sends titles and authors to Wikidata'),
          trailing: _working == null ? null : const CircularProgressIndicator(),
          onTap: _working == null ? _findSeries : null,
        ),
        for (final series in owned.entries)
          () {
            final mine = [...series.value]
              ..sort((a, b) => (a.seriesNo ?? 0).compareTo(b.seriesNo ?? 0));
            // Each entry of the reading order, with the owned copy if any.
            final rows = <(double?, String, BookFacts?)>[];
            final left = [...mine];
            for (final x in known[series.key] as List? ?? const []) {
              final no = (x[0] as num).toDouble();
              final title = x[1] as String;
              final match = left
                  .where(
                    (b) =>
                        b.seriesNo == no ||
                        sameTitle(b.title, title),
                  )
                  .firstOrNull;
              left.remove(match);
              rows.add((no, title, match));
            }
            rows.addAll([for (final b in left) (b.seriesNo, b.title, b)]);
            rows.sort((a, b) => (a.$1 ?? 0).compareTo(b.$1 ?? 0));
            bool isRead((double?, String, BookFacts?) r) =>
                r.$3?.status == ReadStatus.finished;
            final read = rows.where(isRead).length;
            final next = rows.where((r) => !isRead(r)).firstOrNull;
            return ExpansionTile(
              title: Text(series.key),
              subtitle: Text(
                '$read/${rows.length} read '
                '(${(read * 100 / rows.length).round()}%)'
                '${next == null ? '' : ' · next: ${next.$2}'}',
              ),
              children: [
                for (final row in rows)
                  ListTile(
                    leading: Icon(
                      isRead(row)
                          ? Icons.check_circle
                          : row.$3 == null
                              ? Icons.cloud_download_outlined
                              : Icons.circle_outlined,
                    ),
                    title: Text(row.$2),
                    subtitle: Text(
                      row.$3 == null
                          ? 'Not in library · tap to get it'
                          : isRead(row)
                              ? 'Read'
                              : '${(row.$3!.progress * 100).round()}%',
                    ),
                    onTap: () => row.$3 == null
                        ? _download(row.$2)
                        : _open(_books[row.$3!.id]!),
                  ),
              ],
            );
          }(),
      ],
    );
  }

  Widget _duplicatesTab() {
    final meta = LibraryMeta.all();
    final groups = findDuplicates([
      for (final b in _facts)
        if ((meta['${b.id}'] as Map?)?['editionOf'] == null) b,
    ]);
    if (groups.isEmpty) return const Center(child: Text('No duplicates.'));
    return ListView(
      children: [
        for (final group in groups)
          Card(
            child: Column(
              children: [
                for (final b in group)
                  _tile(
                    b,
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete([_books[b.id]!]),
                    ),
                  ),
                TextButton(
                  onPressed: () =>
                      _asEditions([for (final b in group) _books[b.id]!]),
                  child: const Text('Keep all as editions'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selected.isEmpty ? 'Manage library' : '${_selected.length} selected',
        ),
        actions: [
          if (_selected.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(_selected.clear),
            ),
            IconButton(
              icon: const Icon(Icons.select_all),
              onPressed: () => setState(
                () => _selected.addAll(_filter.apply(_facts).map((b) => b.id)),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: _bulk,
              itemBuilder: (_) => [
                for (final action in const [
                  'Move to shelf',
                  'Add tag',
                  'Set author',
                  'Pin / unpin',
                  'Hide / unhide',
                  'Download',
                  'Remove local copy',
                  'Export',
                  'Merge as editions',
                  'Delete',
                ])
                  PopupMenuItem(value: action, child: Text(action)),
              ],
            ),
          ],
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Books'),
            Tab(text: 'Shelves'),
            Tab(text: 'Series'),
            Tab(text: 'Duplicates'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                _booksTab(),
                _shelvesTab(),
                _seriesTab(),
                _duplicatesTab(),
              ],
            ),
    );
  }
}
