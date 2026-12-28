import 'package:anx_reader/service/journal.dart';

/// Swaps whole words before text is spoken. [rules] hold `from` and `to`.
String applyPronunciations(String text, [List<Map<String, dynamic>>? rules]) {
  for (final rule in rules ?? Journal.pronunciations.read()) {
    final from = '${rule['from']}';
    if (from.isEmpty) continue;
    text = text.replaceAll(
      RegExp(
        '(?<![\\p{L}\\p{N}])${RegExp.escape(from)}(?![\\p{L}\\p{N}])',
        caseSensitive: false,
        unicode: true,
      ),
      '${rule['to']}',
    );
  }
  return text;
}
