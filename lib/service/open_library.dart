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

Future<List<OnlineBook>> searchOpenLibrary(
  Map<String, dynamic> query, {
  int limit = 20,
}) async {
  final response = await _dio.get<Map<String, dynamic>>(
    'https://openlibrary.org/search.json',
    queryParameters: {
      ...query,
      'limit': limit,
      'fields': 'key,title,author_name,cover_i,subject,'
          'first_publish_year,publisher',
    },
  );
  final docs = response.data?['docs'] as List? ?? const [];
  return docs.map((doc) => OnlineBook(doc as Map<String, dynamic>)).toList();
}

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

/// Books by other authors in the same genres, best matches first.
Future<List<OnlineBook>> recommendBooks(
  Book book,
  Iterable<String> ownedTitles,
) async {
  final author = knownAuthor(book.author);
  // Subtitles and series notes make the title search miss.
  final title = book.title.split(RegExp(r'[:(\[]')).first.trim();

  var matches = await searchOpenLibrary({
    'title': title,
    if (author.isNotEmpty) 'author': author,
  }, limit: 5);
  if (matches.isEmpty && author.isNotEmpty) {
    matches = await searchOpenLibrary({'title': title}, limit: 5);
  }
  if (matches.isEmpty) return const [];
  final source = matches.reduce(
      (a, b) => b.subjects.length > a.subjects.length ? b : a);
  final genres = genresOf(source.subjects);
  // Broad genres alone ("friendship", "adventure") say too little.
  final distinctive = genres.where((g) => !_broad.contains(g)).length;
  if (distinctive == 0) return const [];
  final comic = _isComic(source.subjects);

  final top = genres.take(3).toList();
  final queries = [
    // Books matching two genres at once are the closest in feel.
    if (top.length > 1) 'subject:"${top[0]}" subject:"${top[1]}"',
    for (final genre in top.take(2)) 'subject:"$genre"',
  ];
  final found = <OnlineBook>[
    for (final query in queries)
      ...await searchOpenLibrary({'q': query, 'sort': 'readinglog'},
          limit: 40),
  ];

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
    final close = other.shared.where((g) => !_broad.contains(g)).length;
    if (close < (distinctive > 1 ? 2 : 1)) continue;
    if (titles.add(other.title.toLowerCase())) candidates.add(other);
  }
  // Ties keep the search order, which is by popularity.
  final order = {
    for (var i = 0; i < candidates.length; i++) candidates[i]: i,
  };
  candidates.sort((a, b) {
    final byScore = _score(b.shared).compareTo(_score(a.shared));
    return byScore != 0 ? byScore : order[a]!.compareTo(order[b]!);
  });

  final used = <String>{};
  return candidates
      .where((b) => used.add(b.author.toLowerCase()))
      .take(20)
      .toList();
}
