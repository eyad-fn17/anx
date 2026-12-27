import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/library_recommend.dart';
import 'package:anx_reader/service/open_library.dart';
import 'package:dio/dio.dart';

/// Similar books from hardcover.app, which ranks them for every title.
/// Uses the reader's own token, limited to reading the public catalog.
String get hardcoverToken => Prefs().prefs.getString('hardcoverToken') ?? '';

Future<void> saveHardcoverToken(String token) => Prefs().prefs.setString(
    'hardcoverToken', token.replaceFirst(RegExp(r'^\s*Bearer\s+'), '').trim());

// Waits and tries again when Hardcover says there were too many requests.
Future<Map<String, dynamic>> _query(
  String query,
  Map<String, dynamic> variables, [
  int attempt = 0,
]) async {
  try {
    return await _send(query, variables);
  } on DioException catch (e) {
    if (e.response?.statusCode != 429 || attempt >= 3) rethrow;
    await Future<void>.delayed(const Duration(seconds: 4));
    return _query(query, variables, attempt + 1);
  }
}

Future<Map<String, dynamic>> _send(
  String query,
  Map<String, dynamic> variables,
) async {
  final response = await Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    headers: {
      'authorization': 'Bearer $hardcoverToken',
      'user-agent': 'AnxReader personal build',
    },
  )).post<Map<String, dynamic>>(
    'https://api.hardcover.app/v1/graphql',
    data: {'query': query, 'variables': variables},
  );
  final data = response.data?['data'];
  if (data is! Map<String, dynamic>) {
    throw Exception('Hardcover: ${response.data?['errors']}');
  }
  return data;
}

/// The Hardcover entry for a book, preferring one that has similar books:
/// duplicates and new editions often have none.
Future<({int id, List<int> similar})?> _match(Book book) async {
  final (title, author) = searchTerms(book.title, book.author);
  final surname = author.split(' ').last.toLowerCase();
  ({int id, List<int> similar})? fallback;

  // With the author first, then by title alone in case the name differs.
  for (final q in {'$title $author'.trim(), title}) {
    final search = await _query(
      r'query($q: String!) { search(query: $q, query_type: "Book", per_page: 8) { ids } }',
      {'q': q},
    );
    final ids = [
      for (final id in (search['search']?['ids'] as List?) ?? const [])
        if (int.tryParse('$id') case final int value) value,
    ];
    if (ids.isEmpty) continue;
    final data = await _query(
      r'query($ids: [Int!]!) { books(where: {id: {_in: $ids}}) { id title users_count cached_contributors cached_similar_book_ids } }',
      {'ids': ids},
    );
    final rows = (data['books'] as List)
        .where((b) => surname.isNotEmpty
            ? '${b['cached_contributors']}'.toLowerCase().contains(surname)
            : '${b['title']}'.toLowerCase().contains(title.toLowerCase()))
        .toList()
      ..sort((a, b) => ((b['users_count'] as int?) ?? 0)
          .compareTo((a['users_count'] as int?) ?? 0));
    for (final row in rows) {
      final similar = [
        for (final id in (row['cached_similar_book_ids'] as List?) ?? const [])
          if (id is int) id,
      ];
      if (similar.isNotEmpty) return (id: row['id'] as int, similar: similar);
      fallback ??= (id: row['id'] as int, similar: const <int>[]);
    }
  }
  return fallback;
}

const _comicCategories = {4, 10};

/// Details for the given ids, kept in that order.
Future<List<(OnlineBook, int?)>> _details(List<int> ids) async {
  if (ids.isEmpty) return const [];
  final data = await _query(
    r'query($ids: [Int!]!) { books(where: {id: {_in: $ids}}) { id title book_category_id cached_contributors cached_image cached_tags } }',
    {'ids': ids},
  );
  final byId = {for (final b in data['books'] as List) b['id'] as int: b};

  return [
    for (final id in ids)
      if (byId[id] case final Map raw)
        (_toBook(raw), raw['book_category_id'] as int?),
  ];
}

OnlineBook _toBook(Map raw) {
  final people = raw['cached_contributors'];
  final authors = [
    if (people is List)
      for (final person in people.take(2))
        if (person is Map && person['author'] is Map)
          '${person['author']['name']}',
  ];
  final tags = raw['cached_tags'];
  final image = raw['cached_image'];
  return OnlineBook({
    'key': 'hc${raw['id']}',
    'title': raw['title'],
    'author_name': authors,
  })
    ..imageUrl = image is Map ? image['url'] as String? : null
    // Readers' mood tags: the "vibe" shown under each suggestion.
    ..shared = [
      if (tags is Map && tags['Mood'] is List)
        for (final mood in (tags['Mood'] as List).take(3))
          if (mood is Map) '${mood['tag']}',
    ];
}

bool _sameAuthor(String a, String b) {
  final first = knownAuthor(a).toLowerCase();
  return first.isNotEmpty && b.toLowerCase().contains(first);
}

Future<List<OnlineBook>> hardcoverSimilar(
  Book book,
  Iterable<String> ownedTitles,
) async {
  final owned = ownedTitles.toList();
  final match = await _match(book);
  if (match != null && match.similar.isNotEmpty) {
    final results = await _details([match.id, ...match.similar.take(60)]);
    if (results.isNotEmpty) {
      final wantComics = _comicCategories.contains(results.first.$2);
      final titles = {
        book.title.toLowerCase(),
        results.first.$1.title.toLowerCase(),
        ...owned.map((t) => t.toLowerCase()),
      };
      final picks = [
        for (final (other, category) in results.skip(1))
          if (_comicCategories.contains(category) == wantComics &&
              !_sameAuthor(searchTerms(book.title, book.author).$2,
                  other.author) &&
              titles.add(other.title.toLowerCase()))
            other,
      ].take(25).toList();
      if (picks.isNotEmpty) return picks;
    }
  }
  // Nothing ranked for this one, so fall back to shared genres.
  return [
    for (final guess in await recommendBooks(book, owned))
      guess..shared = ['Genre match', ...guess.shared.take(2)],
  ];
}

/// Books that are similar to the reader's favourites.
Future<List<OnlineBook>> hardcoverForLibrary(List<Book> library) =>
    recommendForLibrary(library, similar: hardcoverSimilar);

// Series lookups run over a whole library, so stay under the rate limit.
Future<Map<String, dynamic>> _paced(
  String query,
  Map<String, dynamic> variables,
) async {
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  return _query(query, variables);
}

/// The series a book belongs to, in reading order, without box sets or
/// duplicate editions. Null when Hardcover has none.
Future<({String name, List<({double no, String title})> books})?>
    hardcoverSeries(String title, String surname) async {
  final search = await _paced(
    r'query($q: String!) { search(query: $q, query_type: "Book", per_page: 5) { ids } }',
    {'q': '$title $surname'},
  );
  final ids = [
    for (final id in (search['search']?['ids'] as List?) ?? const [])
      if (int.tryParse('$id') case final int value) value,
  ];
  if (ids.isEmpty) return null;

  final found = await _paced(
    r'query($ids: [Int!]!) { books(where: {id: {_in: $ids}}) { id cached_contributors book_series { featured series { id } } } }',
    {'ids': ids},
  );
  final byId = {for (final b in found['books'] as List) b['id'] as int: b};
  int? seriesId;
  for (final id in ids) {
    final book = byId[id];
    // The search is fuzzy: only trust a book by the same author.
    if (book == null ||
        !'${book['cached_contributors']}'.toLowerCase().contains(surname)) {
      continue;
    }
    final entries = [...(book['book_series'] as List? ?? const [])]
      ..sort((a, b) => (b['featured'] == true ? 1 : 0)
          .compareTo(a['featured'] == true ? 1 : 0));
    if (entries.isNotEmpty) {
      seriesId = entries.first['series']?['id'] as int?;
      break;
    }
  }
  if (seriesId == null) return null;

  final data = await _paced(
    r'query($id: Int!) { series(where: {id: {_eq: $id}}) { name book_series(distinct_on: position, order_by: [{position: asc}, {book: {users_count: desc}}], where: {compilation: {_eq: false}, book: {canonical_id: {_is_null: true}, is_partial_book: {_eq: false}}}) { position book { title } } } }',
    {'id': seriesId},
  );
  final series = (data['series'] as List?)?.firstOrNull;
  if (series == null) return null;
  final books = [
    for (final entry in series['book_series'] as List)
      if (entry['position'] != null)
        (
          no: (entry['position'] as num).toDouble(),
          title: '${entry['book']['title']}',
        ),
  ];
  return books.isEmpty ? null : (name: '${series['name']}', books: books);
}
