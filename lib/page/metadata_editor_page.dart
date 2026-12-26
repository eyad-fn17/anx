import 'dart:io';
import 'dart:typed_data';

import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/providers/book_list.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/service/library/library_meta.dart';
import 'package:anx_reader/service/md5_service.dart';
import 'package:anx_reader/service/open_library.dart';
import 'package:anx_reader/utils/get_path/get_base_path.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:anx_reader/widgets/bookshelf/edition_picker.dart';
import 'package:anx_reader/widgets/bookshelf/epub_repair_dialog.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _fields = {
  'title': 'Title',
  'author': 'Author',
  'publisher': 'Publisher',
  'pubDate': 'Publication date',
  'series': 'Series',
  'seriesNo': 'Number in series',
  'shelves': 'Shelves (comma separated, use / to nest)',
  'description': 'Description',
};

class MetadataEditorPage extends ConsumerStatefulWidget {
  const MetadataEditorPage({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<MetadataEditorPage> createState() => _MetadataEditorState();
}

class _MetadataEditorState extends ConsumerState<MetadataEditorPage> {
  late final Map<String, TextEditingController> _text;
  List<int>? _cover;
  bool _busy = false;
  List<Book> _editions = const [];

  Book get book => widget.book;

  @override
  void initState() {
    super.initState();
    final meta = LibraryMeta.book(book.id);
    final values = {
      ...meta,
      'title': book.title,
      'author': book.author,
      'description': book.description,
      'shelves': (meta['shelves'] as List?)?.join(', '),
    };
    _text = {
      for (final key in _fields.keys)
        key: TextEditingController(text: '${values[key] ?? ''}'),
    };
    _loadEditions();
  }

  Future<void> _loadEditions() async {
    final editions = await editionsOf(book);
    if (mounted) setState(() => _editions = editions);
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _value(String key) => _text[key]!.text.trim();

  Future<void> _save() async {
    book.title = _value('title').isEmpty ? book.title : _value('title');
    book.author = _value('author');
    book.description = _value('description');
    if (_cover != null) {
      // A new name, so the old image is not served from the cache.
      final path = 'cover/meta-${book.id}-'
          '${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(getBasePath(path)).writeAsBytes(_cover!);
      book.coverPath = path;
    }
    await bookDao.updateBook(book);
    await LibraryMeta.setBook(book.id, {
      'publisher': _value('publisher'),
      'pubDate': _value('pubDate'),
      'series': _value('series'),
      'seriesNo': double.tryParse(_value('seriesNo')),
      'shelves': [
        for (final s in _value('shelves').split(','))
          if (s.trim().isNotEmpty) s.trim(),
      ],
    });
    await ref.read(bookListProvider.notifier).refresh();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pickCover() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: false,
    );
    final path = result?.files.first.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    if (mounted) setState(() => _cover = bytes);
  }

  Future<void> _lookup() async {
    setState(() => _busy = true);
    try {
      final author = knownAuthor(_value('author'));
      final results = await searchOpenLibrary({
        'title': _value('title'),
        if (author.isNotEmpty) 'author': author,
      }, limit: 10);
      if (!mounted) return;
      if (results.isEmpty) {
        AnxToast.show('Nothing found.');
        return;
      }
      final pick = await showDialog<OnlineBook>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Use metadata from'),
          children: [
            for (final r in results)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, r),
                child: Text('${r.title} · ${r.author} · ${r.year ?? ''}'),
              ),
          ],
        ),
      );
      if (pick == null) return;
      _text['title']!.text = pick.title;
      if (pick.author.isNotEmpty) _text['author']!.text = pick.author;
      if (pick.publisher != null) _text['publisher']!.text = pick.publisher!;
      if (pick.year != null) _text['pubDate']!.text = '${pick.year}';
      if (_value('description').isEmpty) {
        final work = await Dio().get<Map<String, dynamic>>(
          'https://openlibrary.org${pick.key}.json',
        );
        final d = work.data?['description'];
        _text['description']!.text = '${d is Map ? d['value'] : d ?? ''}';
      }
      if (pick.hasCover) _cover = await downloadCover(pick);
    } catch (e) {
      AnxToast.show('Lookup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final file = File(book.fileFullPath);
    if (!file.existsSync()) {
      AnxToast.show('Download the book first.');
      return;
    }
    if (await offerEpubRepair(file, quiet: false)) {
      final md5 = await MD5Service.calculateFileMd5(file.path);
      if (md5 != null) {
        book.md5 = md5;
        await bookDao.updateBookMd5(book.id, md5);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final favorites = LibraryMeta.favAuthors;
    final favorite = favorites.contains(book.author);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Book details'),
        actions: [IconButton(icon: const Icon(Icons.check), onPressed: _save)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          SizedBox(
            height: 160,
            child: _cover != null
                ? Image.memory(Uint8List.fromList(_cover!))
                : Image.file(
                    File(book.coverFullPath),
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.book, size: 64),
                  ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              ActionChip(
                label: const Text('Choose cover'),
                onPressed: _pickCover,
              ),
              ActionChip(
                label: const Text('Look up online'),
                onPressed: _busy ? null : _lookup,
              ),
              if (book.filePath.toLowerCase().endsWith('.epub'))
                ActionChip(label: const Text('Check EPUB'), onPressed: _check),
              FilterChip(
                label: const Text('Favorite author'),
                selected: favorite,
                onSelected: (on) async {
                  on
                      ? favorites.add(book.author)
                      : favorites.remove(book.author);
                  await LibraryMeta.setGlobal('favAuthors', favorites.toList());
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
          for (final field in _fields.entries)
            TextField(
              controller: _text[field.key],
              maxLines: field.key == 'description' ? 6 : 1,
              decoration: InputDecoration(labelText: field.value),
            ),
          if (_editions.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Other editions'),
            for (final edition in _editions)
              ListTile(
                title: Text(edition.title),
                subtitle: Text(edition.filePath.split('.').last.toUpperCase()),
                onTap: () => pushToReadingPage(ref, context, edition),
                trailing: IconButton(
                  icon: const Icon(Icons.link_off),
                  tooltip: 'Show separately',
                  onPressed: () async {
                    await LibraryMeta.setBook(edition.id, {'editionOf': null});
                    await ref.read(bookListProvider.notifier).refresh();
                    await _loadEditions();
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}
