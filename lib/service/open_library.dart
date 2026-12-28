import 'dart:typed_data';

import 'package:anx_reader/models/book.dart';
import 'package:dio/dio.dart';

/// Book data from openlibrary.org (free, no API key).
class OnlineBook {
  OnlineBook(Map<String, dynamic> json)
      : key = json['key'] as String? ?? '',
        title = json['title'] as String? ?? '',
        author = (json['author_name'] as List?)?.join(', ') ?? '',
        coverId = json['cover_i'] as int?,
        year = json['first_publish_year'] as int?,
        publisher = (json['publisher'] as List?)?.firstOrNull as String?,
        subjects = (json['subject'] as List?)?.cast<String>() ?? const [];

  final String key;
  final String title;
  final String author;
  final int? coverId;
  final int? year;
  final String? publisher;
  final List<String> subjects;

  /// Genres shared with the book that recommendations were asked for.
  List<String> shared = const [];

  /// Set for books that do not come from Open Library.
  String? imageUrl;

  bool get hasCover => imageUrl != null || coverId != null;

  String coverUrl(String size) =>
      imageUrl ?? 'https://covers.openlibrary.org/b/id/$coverId-$size.jpg';
}

final _dio = Dio(BaseOptions(
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 20),
  headers: {'User-Agent': 'AnxReader (github.com/Anxcye/anx-reader)'},
));

// Raw results of this session's searches. Books are rebuilt on each use because
// callers change them.
final _cache = <String, List<dynamic>>{};

Future<List<OnlineBook>> searchOpenLibrary(
  Map<String, dynamic> query, {
  int limit = 20,
  bool subjects = true,
}) async {
  final key = '$query $limit $subjects';
  var docs = _cache[key];
  if (docs != null) return _books(docs);
  final response = await _dio.get<Map<String, dynamic>>(
    'https://openlibrary.org/search.json',
    queryParameters: {
      ...query,
      'limit': limit,
      'fields': 'key,title,author_name,cover_i,'
          '${subjects ? 'subject,' : ''}first_publish_year,publisher',
    },
  );
  docs = response.data?['docs'] as List? ?? const [];
  if (_cache.length >= 50) _cache.remove(_cache.keys.first);
  _cache[key] = docs;
  return _books(docs);
}

List<OnlineBook> _books(List<dynamic> docs) =>
    docs.map((doc) => OnlineBook(doc as Map<String, dynamic>)).toList();

Future<Uint8List> downloadCover(OnlineBook book) async {
  final response = await _dio.get<List<int>>(
    '${book.coverUrl('L')}?default=false',
    options: Options(responseType: ResponseType.bytes),
  );
  return Uint8List.fromList(response.data!);
}

String knownAuthor(String author) => author == 'Unknown' ? '' : author.trim();

// Genre or theme -> pattern found in Open Library subjects. The most telling
// ones come first, as they are used to search.
const _genres = {
  'allegories': r'\ballegor',
  'surrealism': r'\bsurreal',
  'existentialism': r'\bexistential',
  'psychological fiction': r'\bpsychological (fiction|thriller)',
  'dystopias': r'dystop',
  'vampires': r'\bvampires?\b',
  'dragons': r'\bdragons?\b',
  'time travel': r'\btime travel',
  'fairy tales': r'\bfairy ?tales?\b',
  'mythology': r'\bmytholog',
  'gothic': r'\bgothic\b',
  'satire': r'\bsatire\b',
  'spy stories': r'\bspy\b|\bspies\b|\bespionage\b',
  'detective and mystery stories': r'\bdetectives?\b|\bmyster(y|ies)\b',
  'horror': r'\bhorror\b',
  'science fiction': r'\bscience fiction\b',
  'fantasy': r'\bfantasy\b',
  'thrillers': r'\bthrillers?\b|\bsuspense\b',
  'romance': r'\bromance\b|\blove stories\b',
  'historical fiction': r'\bhistorical fiction\b',
  'magic': r'\bmagic\b',
  'survival': r'\bsurvival\b',
  'war stories': r'\bwar\b',
  'coming of age': r'\bcoming of age\b|\bbildungsroman',
  'humorous stories': r'\bhumou?r',
  'crime': r'\bcrimes?\b',
  'friendship': r'\bfriendship\b',
  'adventure stories': r'\badventures?\b',
  'biography': r'\bbiography\b|\bmemoirs?\b',
  'self-help': r'\bself-help\b|\bsuccess\b',
  'psychology': r'\bpsychology\b',
  'philosophy': r'\bphilosophy\b',
  'history': r'\bhistory\b(?! and criticism)',
  'business': r'\bbusiness\b',
  'young adult fiction': r'\byoung adult\b',
  'classics': r'\bclassics?\b',
};

// Too common to say much about a book on their own.
const _broad = {
  'adventure stories',
  'friendship',
  'young adult fiction',
  'classics',
};

Set<String> genresOf(Iterable<String> subjects) {
  final text =
      subjects.where((s) => !s.contains(':')).join('\n').toLowerCase();
  return {
    for (final genre in _genres.entries)
      if (RegExp(genre.value).hasMatch(text)) genre.key,
  };
}

bool _isComic(Iterable<String> subjects) => subjects.any(
    (s) => RegExp(r'comic|manga|graphic novel', caseSensitive: false)
        .hasMatch(s));

double genreWeight(String genre) => _broad.contains(genre) ? 0.5 : 1;

bool isComic(Iterable<String> subjects) => _isComic(subjects);

int _score(Iterable<String> genres) =>
    genres.fold(0, (sum, g) => sum + (_broad.contains(g) ? 1 : 2));

Set<String> _authors(String names) => names
    .toLowerCase()
    .split(RegExp(r'[,;&]'))
    .map((name) => name.trim())
    .where((name) => name.isNotEmpty)
    .toSet();

/// Title and author without the clutter that file names leave behind.
(String, String) searchTerms(String title, String author) {
  var who = knownAuthor(author).split(RegExp(r'[;&]| and ')).first.trim();
  final names = who.split(',').map((n) => n.trim()).toList();
  if (names.length > 1) {
    // "Last, First" is turned around; otherwise it is a list of authors.
    who = names.length == 2 && !names[0].contains(' ')
        ? '${names[1]} ${names[0]}'
        : names[0];
  }
  var what = title
      .replaceAll('_', ' ')
      .replaceAll(
          RegExp(r'\.(epub|pdf|mobi|azw3|txt)$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[(\[].*?[)\]]'), ' ');
  final pieces = what.split(' - ').where((p) => p.trim().isNotEmpty).toList();
  if (pieces.length > 1) {
    final surname = who.split(' ').last.toLowerCase();
    what = pieces.firstWhere(
        (p) => surname.isEmpty || !p.toLowerCase().contains(surname),
        orElse: () => pieces.first);
  }
  what = what.split(':').first.replaceAll(RegExp(r'\s+'), ' ').trim();
  return (what.isEmpty ? title.trim() : what, who);
}

/// Books by other authors in the same genres, best matches first.
Future<List<OnlineBook>> recommendBooks(
  Book book,
  Iterable<String> ownedTitles,
) async {
  final (title, author) = searchTerms(book.title, book.author);

  var matches = await searchOpenLibrary({
    'title': title,
    if (author.isNotEmpty) 'author': author,
  }, limit: 5);
  if (matches.isEmpty && author.isNotEmpty) {
    matches = await searchOpenLibrary({'title': title}, limit: 5);
  }
  if (matches.isEmpty) return const [];
  // Editions are tagged unevenly, so pool those by the same author.
  final surname = author.split(' ').last.toLowerCase();
  var same = matches
      .where((m) => m.author.toLowerCase().contains(surname))
      .toList();
  if (same.isEmpty) same = matches;
  final source = same.first;
  final subjects = [for (final match in same) ...match.subjects];
  final genres = genresOf(subjects);
  // Broad genres alone ("friendship", "adventure") say too little.
  final distinctive = genres.where((g) => !_broad.contains(g)).length;
  if (genres.isEmpty) return const [];
  final comic = _isComic(subjects);
  final required = distinctive > 1 ? 2 : 1;
  int closeness(OnlineBook b) =>
      b.shared.where((g) => !_broad.contains(g)).length;

  final top = genres.take(3).toList();
  final queries = [
    // Books matching two genres at once are the closest in feel.
    if (top.length > 1) 'subject:"${top[0]}" subject:"${top[1]}"',
    for (final genre in top.take(2)) 'subject:"$genre"',
  ];
  // Run together, and keep what arrives if one of them times out.
  Object? failure;
  final results = await Future.wait([
    for (final query in queries)
      searchOpenLibrary({'q': query, 'sort': 'readinglog'}, limit: 40)
          .catchError((Object e) {
        failure = e;
        return <OnlineBook>[];
      }),
  ]);
  final found = results.expand((r) => r).toList();
  if (found.isEmpty && failure != null) throw failure!;

  final titles = {
    title.toLowerCase(),
    book.title.toLowerCase(),
    ...ownedTitles.map((t) => t.toLowerCase()),
  };
  final excluded = {..._authors(author), ..._authors(source.author)};
  final candidates = <OnlineBook>[];
  for (final other in found) {
    if (_authors(other.author).any(excluded.contains)) continue;
    other.shared = genresOf(other.subjects).where(genres.contains).toList();
    if (_isComic(other.subjects) != comic) continue;
    // Weaker matches are kept, but sorted after the close ones.
    if (distinctive > 0 ? closeness(other) == 0 : other.shared.isEmpty) {
      continue;
    }
    if (titles.add(other.title.toLowerCase())) candidates.add(other);
  }
  // Ties keep the search order, which is by popularity.
  final order = {
    for (var i = 0; i < candidates.length; i++) candidates[i]: i,
  };
  candidates.sort((a, b) {
    final strongA = closeness(a) >= required ? 1 : 0;
    final strongB = closeness(b) >= required ? 1 : 0;
    if (strongA != strongB) return strongB - strongA;
    final byScore = _score(b.shared).compareTo(_score(a.shared));
    return byScore != 0 ? byScore : order[a]!.compareTo(order[b]!);
  });

  final used = <String>{};
  return candidates
      .where((b) => used.add(b.author.toLowerCase()))
      .take(20)
      .toList();
}
