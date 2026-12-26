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

Future<Map<String, dynamic>> _query(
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

Future<int?> _findId(Book book) async {
  final title = book.title.split(RegExp(r'[:(\[]')).first.trim();
  final data = await _query(
    r'query($q: String!) { search(query: $q, query_type: "Book", per_page: 1) { ids } }',
    {'q': '$title ${knownAuthor(book.author)}'.trim()},
  );
  final ids = data['search']?['ids'] as List?;
  return ids == null || ids.isEmpty ? null : int.tryParse('${ids.first}');
}

/// For each book id, the ids Hardcover ranks as most similar.
Future<Map<int, List<int>>> _similarIds(List<int> ids) async {
  final data = await _query(
    r'query($ids: [Int!]!) { books(where: {id: {_in: $ids}}) { id cached_similar_book_ids } }',
    {'ids': ids},
  );
  return {
    for (final book in data['books'] as List)
      book['id'] as int: [
        for (final id in (book['cached_similar_book_ids'] as List?) ?? const [])
          if (id is int) id,
      ],
  };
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
  final id = await _findId(book);
  if (id == null) return const [];
  final similar = (await _similarIds([id]))[id] ?? const [];
  final results = await _details([id, ...similar.take(60)]);
  if (results.isEmpty) return const [];

  final wantComics = _comicCategories.contains(results.first.$2);
  final titles = {
    book.title.toLowerCase(),
    results.first.$1.title.toLowerCase(),
    ...ownedTitles.map((t) => t.toLowerCase()),
  };
  return [
    for (final (other, category) in results.skip(1))
      if (_comicCategories.contains(category) == wantComics &&
          !_sameAuthor(book.author, other.author) &&
          titles.add(other.title.toLowerCase()))
        other,
  ].take(25).toList();
}

/// Books that rank as similar to several of the reader's favourites.
Future<List<OnlineBook>> hardcoverForLibrary(List<Book> library) async {
  double weight(Book b) => tasteWeight(b.rating, b.readingPercentage);
  final favourites = library.where((b) => weight(b) > 0).toList()
    ..sort((a, b) => weight(b).compareTo(weight(a)));

  final found = <int, Book>{};
  for (final book in favourites.take(5)) {
    final id = await _findId(book);
    if (id != null) found[id] = book;
  }
  if (found.isEmpty) return const [];

  final score = <int, double>{};
  final because = <int, String>{};
  final similar = await _similarIds(found.keys.toList());
  for (final entry in similar.entries) {
    final source = found[entry.key]!;
    for (var rank = 0; rank < entry.value.length; rank++) {
      final id = entry.value[rank];
      score[id] = (score[id] ?? 0) +
          weight(source) * (1 - rank / entry.value.length);
      because.putIfAbsent(id, () => source.title);
    }
  }
  final best = score.keys.where((id) => !found.containsKey(id)).toList()
    ..sort((a, b) => score[b]!.compareTo(score[a]!));

  final titles = library.map((b) => b.title.toLowerCase()).toSet();
  return [
    for (final (book, category) in await _details(best.take(60).toList()))
      if (!_comicCategories.contains(category) &&
          !library.any((b) => _sameAuthor(b.author, book.author)) &&
          titles.add(book.title.toLowerCase()))
        book
          ..shared = [
            'Because of ${because[int.parse(book.key.substring(2))]}',
            ...book.shared.take(2),
          ],
  ].take(25).toList();
}
