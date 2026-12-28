import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/open_library.dart';

/// How much a book says about the reader's taste. Stars are optional: an
/// unrated book counts once, and books actually read count for more.
double tasteWeight(double rating, double progress) {
  final stars = rating == 0
      ? 1.0
      : rating >= 3
          ? rating - 2
          : rating - 3;
  return stars * (0.5 + progress.clamp(0.0, 1.0));
}

Future<Set<String>> genresForBook(Book book) async {
  final key = 'genres_${book.md5 ?? book.id}';
  final cached = Prefs().prefs.getStringList(key);
  if (cached != null) return cached.toSet();

  final author = knownAuthor(book.author);
  final matches = await searchOpenLibrary({
    'title': book.title.split(RegExp(r'[:(\[]')).first.trim(),
    if (author.isNotEmpty) 'author': author,
  }, limit: 5);
  final genres = genresOf(matches.expand((m) => m.subjects));
  await Prefs().prefs.setStringList(key, genres.toList());
  return genres;
}

/// Suggestions for each favourite in turn, so that every one is represented.
Future<List<OnlineBook>> recommendForLibrary(
  List<Book> library, {
  Future<List<OnlineBook>> Function(Book, Iterable<String>) similar =
      recommendBooks,
}) async {
  double weight(Book b) => tasteWeight(b.rating, b.readingPercentage);
  final favourites = library.where((b) => weight(b) > 0).toList()
    ..sort((a, b) => weight(b).compareTo(weight(a)));
  final owned = library.map((b) => b.title).toList();
  final authors = library
      .map((b) => searchTerms(b.title, b.author).$2.toLowerCase())
      .where((a) => a.isNotEmpty)
      .toSet();

  final perBook = <(String, List<OnlineBook>)>[];
  var failures = 0;
  Future<(String, List<OnlineBook>)?> lookUp(Book book) async {
    try {
      final picks = (await similar(book, owned))
          .where((o) => !authors.any(o.author.toLowerCase().contains))
          .toList();
      return picks.isEmpty ? null : (book.title, picks);
    } catch (_) {
      failures++;
      return null;
    }
  }

  // Three at a time: quicker, without flooding the service.
  final chosen = favourites.take(6).toList();
  for (var i = 0; i < chosen.length; i += 3) {
    final found = await Future.wait(chosen.skip(i).take(3).map(lookUp));
    perBook.addAll(found.nonNulls);
  }
  if (perBook.isEmpty && failures > 0) throw Exception('Lookups failed');

  final seen = <String>{};
  final result = <OnlineBook>[];
  for (var round = 0;
      result.length < 30 && perBook.any((e) => round < e.$2.length);
      round++) {
    for (final (title, picks) in perBook) {
      if (round >= picks.length) continue;
      final pick = picks[round];
      if (seen.add(pick.title.toLowerCase())) {
        result.add(pick..shared = ['Because of $title', ...pick.shared.take(2)]);
      }
    }
  }
  return result;
}
