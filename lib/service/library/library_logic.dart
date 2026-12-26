/// Library rules with no Flutter imports, so they can be tested with plain Dart.
library;

enum ReadStatus { any, unread, started, finished }

enum LibSort { title, author, added, opened, progress, size, series }

class BookFacts {
  BookFacts({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.added,
    this.opened,
    this.progress = 0,
    this.bytes = 0,
    this.md5,
    this.tags = const [],
    this.shelves = const [],
    this.series,
    this.seriesNo,
    this.unfinishedNotes = false,
    this.favAuthor = false,
    this.hidden = false,
    this.pinned = false,
  });

  final int id;
  final String title, author, format;
  final DateTime added;
  final DateTime? opened;
  final double progress;
  final int bytes;
  final String? md5, series;
  final double? seriesNo;
  final List<String> tags, shelves;
  final bool unfinishedNotes, favAuthor, hidden, pinned;

  ReadStatus get status => progress >= 0.98
      ? ReadStatus.finished
      : progress <= 0.02
          ? ReadStatus.unread
          : ReadStatus.started;
}

class LibFilter {
  LibFilter({
    this.status = ReadStatus.any,
    this.format = '',
    this.author = '',
    this.shelf = '',
    this.tag = '',
    this.addedWithin = 0,
    this.notOpened = 0,
    this.openedThisYear = false,
    this.minMb = 0,
    this.maxMb = 0,
    this.unfinishedNotes = false,
    this.favOnly = false,
    this.showHidden = false,
    this.sort = LibSort.added,
    this.asc = false,
  });

  ReadStatus status;
  String format, author, shelf, tag;

  /// Day and size limits; 0 means no limit.
  int addedWithin, notOpened;
  double minMb, maxMb;
  bool openedThisYear, unfinishedNotes, favOnly, showHidden;
  LibSort sort;
  bool asc;

  Map<String, dynamic> toJson() => {
        'status': status.name,
        'format': format,
        'author': author,
        'shelf': shelf,
        'tag': tag,
        'addedWithin': addedWithin,
        'notOpened': notOpened,
        'openedThisYear': openedThisYear,
        'minMb': minMb,
        'maxMb': maxMb,
        'unfinishedNotes': unfinishedNotes,
        'favOnly': favOnly,
        'showHidden': showHidden,
        'sort': sort.name,
        'asc': asc,
      };

  factory LibFilter.fromJson(Map<String, dynamic> j) => LibFilter(
        status: ReadStatus.values.asNameMap()[j['status']] ?? ReadStatus.any,
        format: j['format'] as String? ?? '',
        author: j['author'] as String? ?? '',
        shelf: j['shelf'] as String? ?? '',
        tag: j['tag'] as String? ?? '',
        addedWithin: j['addedWithin'] as int? ?? 0,
        notOpened: j['notOpened'] as int? ?? 0,
        openedThisYear: j['openedThisYear'] == true,
        minMb: (j['minMb'] as num?)?.toDouble() ?? 0,
        maxMb: (j['maxMb'] as num?)?.toDouble() ?? 0,
        unfinishedNotes: j['unfinishedNotes'] == true,
        favOnly: j['favOnly'] == true,
        showHidden: j['showHidden'] == true,
        sort: LibSort.values.asNameMap()[j['sort']] ?? LibSort.added,
        asc: j['asc'] == true,
      );

  bool matches(BookFacts b, DateTime now) {
    final mb = b.bytes / (1024 * 1024);
    return (showHidden || !b.hidden) &&
        (status == ReadStatus.any || b.status == status) &&
        (format.isEmpty || b.format == format) &&
        b.author.toLowerCase().contains(author.toLowerCase()) &&
        // A parent shelf includes its nested shelves.
        (shelf.isEmpty ||
            b.shelves.any((s) => s == shelf || s.startsWith('$shelf/'))) &&
        (tag.isEmpty || b.tags.contains(tag)) &&
        (addedWithin == 0 || now.difference(b.added).inDays <= addedWithin) &&
        (notOpened == 0 ||
            now.difference(b.opened ?? b.added).inDays >= notOpened) &&
        (!openedThisYear || b.opened?.year == now.year) &&
        (minMb == 0 || mb >= minMb) &&
        (maxMb == 0 || mb <= maxMb) &&
        (!unfinishedNotes || b.unfinishedNotes) &&
        (!favOnly || b.favAuthor);
  }

  /// Matching books in order, pinned ones first.
  List<BookFacts> apply(Iterable<BookFacts> books, {DateTime? now}) {
    final time = now ?? DateTime.now();
    int compare(BookFacts a, BookFacts b) => switch (sort) {
          LibSort.title =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          LibSort.author => a.author.toLowerCase().compareTo(
                b.author.toLowerCase(),
              ),
          LibSort.added => a.added.compareTo(b.added),
          LibSort.opened => (a.opened ?? DateTime(0)).compareTo(
              b.opened ?? DateTime(0),
            ),
          LibSort.progress => a.progress.compareTo(b.progress),
          LibSort.size => a.bytes.compareTo(b.bytes),
          LibSort.series => (a.series ?? '\uffff') == (b.series ?? '\uffff')
              ? (a.seriesNo ?? 0).compareTo(b.seriesNo ?? 0)
              : (a.series ?? '\uffff').compareTo(b.series ?? '\uffff'),
        };
    return books.where((b) => matches(b, time)).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return asc ? compare(a, b) : compare(b, a);
      });
  }
}

/// The built-in shelves. Each one opens as a filter that can be changed.
Map<String, LibFilter> smartShelves() => {
      'Started but abandoned':
          LibFilter(status: ReadStatus.started, notOpened: 30),
      'Not opened in 30 days': LibFilter(notOpened: 30),
      'Finished this year': LibFilter(
        status: ReadStatus.finished,
        openedThisYear: true,
      ),
      'Longest unread': LibFilter(
        status: ReadStatus.unread,
        sort: LibSort.added,
        asc: true,
      ),
      'Recently added': LibFilter(addedWithin: 30),
      'Unfinished notes': LibFilter(unfinishedNotes: true),
      'Favorite authors': LibFilter(favOnly: true, sort: LibSort.author),
    };

String normalizeName(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[(\[].*?[)\]]'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Books with the same file hash, or the same title and author.
List<List<BookFacts>> findDuplicates(List<BookFacts> books) {
  final parent = {for (final b in books) b.id: b.id};
  int root(int id) => parent[id] == id ? id : parent[id] = root(parent[id]!);
  final seen = <String, int>{};
  for (final b in books) {
    final title = normalizeName(b.title);
    for (final key in [
      if (b.md5 != null && b.md5!.isNotEmpty) 'h:${b.md5}',
      if (title.isNotEmpty) 't:$title|${normalizeName(b.author)}',
    ]) {
      final other = seen.putIfAbsent(key, () => b.id);
      parent[root(b.id)] = root(other);
    }
  }
  final groups = <int, List<BookFacts>>{};
  for (final b in books) {
    groups.putIfAbsent(root(b.id), () => []).add(b);
  }
  return groups.values.where((g) => g.length > 1).toList();
}

/// Reads "Title (Series #2)", "Book 2 of Series" or "Series, Vol. 2".
(String, double)? seriesFromTitle(String title) {
  const number = r'(\d+(?:\.\d+)?)';
  var m = RegExp(
    r'[(\[]\s*([^()\[\]]+?)[,:]?\s*(?:#|book\s|vol(?:\.|ume)?\s*)\s*' +
        number +
        r'\s*[)\]]',
    caseSensitive: false,
  ).firstMatch(title);
  if (m != null) return (m[1]!.trim(), double.parse(m[2]!));
  m = RegExp(
    r'\bbook\s+' + number + r'\s+of\s+(?:the\s+)?([^()\[\]:]+)',
    caseSensitive: false,
  ).firstMatch(title);
  if (m != null) return (m[2]!.trim(), double.parse(m[1]!));
  m = RegExp(
    r'^(.+?)[,:\-]\s*(?:book|vol(?:\.|ume)?)\s*' + number,
    caseSensitive: false,
  ).firstMatch(title);
  if (m != null) return (m[1]!.trim(), double.parse(m[2]!));
  return null;
}
