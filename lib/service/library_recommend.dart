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

/// Books matching the genres that show up most in the library.
Future<List<OnlineBook>> recommendForLibrary(List<Book> library) async {
  // Look up only the books that say the most, to keep requests few.
  final ranked = [...library]..sort((a, b) =>
      tasteWeight(b.rating, b.readingPercentage)
          .abs()
          .compareTo(tasteWeight(a.rating, a.readingPercentage).abs()));

  final profile = <String, double>{};
  final liked = <(Book, Set<String>, double)>[];
  for (final book in ranked.take(10)) {
    final genres = await genresForBook(book);
    final weight = tasteWeight(book.rating, book.readingPercentage);
    for (final genre in genres) {
      profile[genre] = (profile[genre] ?? 0) + weight * genreWeight(genre);
    }
    if (weight > 0) liked.add((book, genres, weight));
  }
  liked.sort((a, b) => b.$3.compareTo(a.$3));

  final top = profile.keys.where((g) => profile[g]! > 0).toList()
    ..sort((a, b) => profile[b]!.compareTo(profile[a]!));
  if (top.isEmpty) return const [];

  final found = <OnlineBook>[
    for (final genre in top.take(3))
      ...await searchOpenLibrary(
          {'q': 'subject:"$genre"', 'sort': 'readinglog'},
          limit: 40),
  ];

  final titles = library.map((b) => b.title.toLowerCase()).toSet();
  final authors = library.map((b) => knownAuthor(b.author).toLowerCase()).toSet();
  final score = <OnlineBook, double>{};
  for (final other in found) {
    if (authors.contains(other.author.toLowerCase())) continue;
    if (!titles.add(other.title.toLowerCase())) continue;
    final genres = genresOf(other.subjects);
    // At least one telling genre in common, and no comics for prose readers.
    if (!genres.any((g) => genreWeight(g) > 0.5 && top.take(3).contains(g))) {
      continue;
    }
    if (isComic(other.subjects) && !top.contains('comics')) continue;
    score[other] = genres.fold(0, (sum, g) => sum + (profile[g] ?? 0));
    for (final (book, liking, _) in liked) {
      final common = liking.intersection(genres);
      if (common.isNotEmpty) {
        other.shared = ['Because of ${book.title}', ...common.take(2)];
        break;
      }
    }
  }

  final result = score.keys.where((b) => score[b]! > 0).toList()
    ..sort((a, b) => score[b]!.compareTo(score[a]!));
  final used = <String>{};
  return result
      .where((b) => used.add(b.author.toLowerCase()))
      .take(20)
      .toList();
}
