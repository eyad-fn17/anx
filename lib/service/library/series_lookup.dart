import 'package:anx_reader/service/hardcover.dart';
import 'package:anx_reader/service/library/library_logic.dart';
import 'package:dio/dio.dart';

/// Ignores subtitles, brackets and a leading article when comparing titles.
String _titleKey(String title) => normalizeName(title.split(':').first)
    .replaceFirst(RegExp(r'^(the|a|an) '), '');

bool sameTitle(String a, String b) => _titleKey(a) == _titleKey(b);

/// Reading order from Hardcover when connected, otherwise from Wikidata.
/// Returns null when not found.
Future<({String name, List<({double no, String title})> books})?> lookupSeries(
  String title,
  String author,
) async {
  final clean = title
      .split(':')
      .first
      .replaceAll(RegExp(r'[(\[].*?[)\]]'), '')
      .replaceAll(RegExp(r'["\\\n]'), '')
      .replaceAll(
          RegExp(r'[,\-]\s*(book|vol(\.|ume)?)\s*\d+.*$', caseSensitive: false),
          '')
      .trim();
  final surname = normalizeName(author.split(',').first).split(' ').last;
  if (clean.isEmpty || surname.isEmpty) return null;
  if (hardcoverToken.isNotEmpty) {
    try {
      final series = await hardcoverSeries(clean, surname);
      if (series != null) return series;
    } catch (_) {
      // Fall back to Wikidata below.
    }
  }
  final response = await Dio().get<Map<String, dynamic>>(
    'https://query.wikidata.org/sparql',
    queryParameters: {
      'format': 'json',
      'query': '''
SELECT ?sLabel ?wLabel ?n ?aLabel WHERE {
  SERVICE wikibase:mwapi {
    bd:serviceParam wikibase:api "EntitySearch";
      wikibase:endpoint "www.wikidata.org";
      mwapi:search "$clean"; mwapi:language "en".
    ?b wikibase:apiOutputItem mwapi:item.
  }
  ?b wdt:P179 ?s; wdt:P50 ?a.
  ?w p:P179 ?y; wdt:P50 ?a. ?y ps:P179 ?s; pq:P1545 ?n.
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
} LIMIT 200''',
    },
    options: Options(
      headers: {'User-Agent': 'AnxReader (github.com/Anxcye/anx-reader)'},
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  final rows = (response.data?['results']?['bindings'] as List?) ?? const [];
  String? name;
  final books = <double, String>{};
  for (final row in rows) {
    String value(String key) => row[key]?['value'] as String? ?? '';
    if (!normalizeName(value('aLabel')).split(' ').contains(surname)) continue;
    name ??= value('sLabel');
    final no = double.tryParse(value('n'));
    if (no != null && value('sLabel') == name) books[no] = value('wLabel');
  }
  if (name == null || books.isEmpty) return null;
  return (
    name: name,
    books: [
      for (final no in books.keys.toList()..sort()) (no: no, title: books[no]!),
    ],
  );
}
