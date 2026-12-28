/// CSV text for rows of date, title, author and seconds read.
String readingCsv(List<Map<String, Object?>> rows) {
  String cell(Object? value) {
    var text = '${value ?? ''}';
    // Stop spreadsheets from running a title as a formula.
    if (text.startsWith(RegExp(r'[=+\-@]'))) text = "'$text";
    return '"${text.replaceAll('"', '""')}"';
  }

  return [
    'date,title,author,seconds',
    for (final r in rows)
      [r['date'], r['title'], r['author'], r['reading_time']].map(cell).join(','),
  ].join('\r\n');
}
