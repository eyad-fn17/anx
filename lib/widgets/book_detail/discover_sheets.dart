import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:anx_reader/page/book_website_page.dart';
import 'package:anx_reader/service/hardcover.dart';
import 'package:anx_reader/service/my_lists.dart';
import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/open_library.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

// The default mode stays inside the app on phones and tablets.
Future<void> openGoodreads(String title, String author) => launchUrl(
      Uri.https('www.goodreads.com', '/search', {'q': '$title $author'.trim()}),
    );

/// Lets the user search online and pick a cover.
Future<OnlineBook?> showCoverSearch(BuildContext context, Book book) =>
    showModalBottomSheet<OnlineBook>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CoverSearch(
          query: '${book.title} ${knownAuthor(book.author)}'.trim()),
    );

Future<void> showRecommendations(BuildContext context, Book book) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _Recommendations(book: book),
    );

Widget _sheet(BuildContext context, Widget child) => Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: child,
      ),
    );

Widget _results(
  Future<List<OnlineBook>> future,
  Widget Function(List<OnlineBook>) builder, {
  String empty = 'Nothing found.',
  String failed = 'Could not reach Open Library.',
}) =>
    FutureBuilder<List<OnlineBook>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text(failed, textAlign: TextAlign.center));
        }
        if (snapshot.data!.isEmpty) {
          return Center(child: Text(empty, textAlign: TextAlign.center));
        }
        return builder(snapshot.data!);
      },
    );

Widget _cover(OnlineBook book) => ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.network(
        book.coverUrl('M'),
        fit: BoxFit.cover,
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : const Center(child: CircularProgressIndicator()),
        errorBuilder: (_, __, ___) => const Icon(Icons.book),
      ),
    );

class _CoverSearch extends StatefulWidget {
  const _CoverSearch({required this.query});

  final String query;

  @override
  State<_CoverSearch> createState() => _CoverSearchState();
}

class _CoverSearchState extends State<_CoverSearch> {
  late Future<List<OnlineBook>> _future = _search(widget.query);

  Future<List<OnlineBook>> _search(String query) async =>
      (await searchOpenLibrary({'q': query}, limit: 30, subjects: false))
          .where((book) => book.coverId != null)
          .toList();

  @override
  Widget build(BuildContext context) => _sheet(
        context,
        Column(
          children: [
            TextFormField(
              initialValue: widget.query,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                labelText: 'Search covers (title, author or ISBN)',
                prefixIcon: Icon(Icons.search),
              ),
              onFieldSubmitted: (value) => setState(() {
                _future = _search(value.trim());
              }),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _results(
                _future,
                (books) => GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 120,
                    childAspectRatio: 0.65,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: books.length,
                  itemBuilder: (context, i) => InkWell(
                    onTap: () => Navigator.pop(context, books[i]),
                    child: _cover(books[i]),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

class _Recommendations extends StatefulWidget {
  const _Recommendations({required this.book});

  final Book book;

  @override
  State<_Recommendations> createState() => _RecommendationsState();
}

class _RecommendationsState extends State<_Recommendations> {
  late Future<List<OnlineBook>> _future = _load();

  Future<void> _connect() async {
    var token = '';
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect Hardcover'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Create a free token with only "read:catalog" ticked, '
                'then paste it here. Keep it private.'),
            TextButton(
              onPressed: () => launchUrl(
                  Uri.parse('https://hardcover.app/account/api/keys/new')),
              child: const Text('Get a token'),
            ),
            TextFormField(
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Token'),
              onChanged: (value) => token = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (save != true || token.trim().isEmpty) return;
    await saveHardcoverToken(token);
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  Future<List<OnlineBook>> _load() async {
    final owned = await bookDao.selectNotDeleteBooks();
    final titles = owned.map((book) => book.title);
    return hardcoverToken.isEmpty
        ? recommendBooks(widget.book, titles)
        : hardcoverSimilar(widget.book, titles);
  }

  @override
  Widget build(BuildContext context) => _sheet(
        context,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Similar books',
                style: Theme.of(context).textTheme.titleLarge),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hardcoverToken.isEmpty
                        ? 'Rough genre matches.'
                        : 'Ranked by Hardcover.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: _connect,
                  child: Text(hardcoverToken.isEmpty
                      ? 'Get better matches'
                      : 'Change token'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _results(
                _future,
                (books) => ListView.separated(
                  itemCount: books.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) =>
                      RecommendationTile(key: ValueKey(books[i].key), book: books[i]),
                ),
                empty: 'Nothing found. Check the title and author under Edit.',
              ),
            ),
          ],
        ),
      );
}

/// A suggested book: tap for Goodreads, or bookmark it for later.
class RecommendationTile extends ConsumerStatefulWidget {
  const RecommendationTile({super.key, required this.book});

  final OnlineBook book;

  @override
  ConsumerState<RecommendationTile> createState() =>
      _RecommendationTileState();
}

class _RecommendationTileState extends ConsumerState<RecommendationTile> {
  @override
  Widget build(BuildContext context) => _row(context, widget.book);

  Widget _row(BuildContext context, OnlineBook book) => InkWell(
        onTap: () => openGoodreads(book.title, book.author),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 84,
                child: !book.hasCover
                    ? const Icon(Icons.book)
                    : _cover(book),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.title,
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(book.author),
                    Text(
                      book.shared.take(3).join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Find on my website',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.travel_explore),
                onPressed: () => findOnMyWebsite(context, ref, book.title),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Want to read',
                icon: Icon(wantToRead.contains(book.title)
                    ? Icons.bookmark
                    : Icons.bookmark_border),
                onPressed: () async {
                  wantToRead.contains(book.title)
                      ? await wantToRead.remove(book.title)
                      : await wantToRead.add(book.title, book.author);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ),
      );
}
