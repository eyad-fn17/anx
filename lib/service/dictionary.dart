import 'package:dio/dio.dart';

/// The selection as a single word without punctuation, or null if it is not one.
String? dictionaryWord(String selection) {
  final word = selection.trim().replaceAll(
      RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
  if (word.isEmpty || word.length > 30 || word.contains(RegExp(r'\s'))) {
    return null;
  }
  return word;
}

class Definition {
  const Definition(this.partOfSpeech, this.meanings);

  final String partOfSpeech;
  final List<String> meanings;
}

String _plainText(String html) => html
    .replaceAll(RegExp(r'<style[^>]*>.*?</style>', dotAll: true), '')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&')
    .trim();

/// Looks a word up on Wiktionary. Returns an empty list if it has no entry.
Future<List<Definition>> lookUpWord(String word) async {
  final dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
    headers: {'User-Agent': 'AnxReader (github.com/Anxcye/anx-reader)'},
  ));

  // Entries are case sensitive: try lower case first, for sentence starts.
  for (final term in {word.toLowerCase(), word}) {
    try {
      final response = await dio.get<Map<String, dynamic>>(
        'https://en.wiktionary.org/api/rest_v1/page/definition/'
        '${Uri.encodeComponent(term)}',
      );
      final data = response.data;
      if (data == null || data.isEmpty) continue;
      final entries = (data['en'] ?? data.values.first) as List;
      return [
        for (final entry in entries)
          Definition(
            entry['partOfSpeech'] as String? ?? '',
            (entry['definitions'] as List)
                .map((d) => _plainText(d['definition'] as String? ?? ''))
                .where((text) => text.isNotEmpty)
                .take(4)
                .toList(),
          ),
      ];
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
    }
  }
  return const [];
}
