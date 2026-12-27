import 'package:xml/xml.dart';

class OpdsEntry {
  const OpdsEntry(this.title, this.author, {this.feed, this.file, this.ext});

  final String title;
  final String author;

  /// A sub-catalog to open.
  final Uri? feed;

  /// A downloadable book, with its file extension.
  final Uri? file;
  final String? ext;
}

const _types = {
  'application/epub+zip': 'epub',
  'application/x-mobipocket-ebook': 'mobi',
  'application/vnd.amazon.ebook': 'azw3',
  'application/x-mobi8-ebook': 'azw3',
  'application/x-fictionbook+xml': 'fb2',
  'application/pdf': 'pdf',
  'text/plain': 'txt',
};

/// Reads an OPDS 1.x Atom feed. Links are resolved against [base].
({List<OpdsEntry> entries, Uri? next}) parseOpds(String source, Uri base) {
  final root = XmlDocument.parse(source).rootElement;
  Iterable<XmlElement> children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName == name);
  String text(XmlElement e, String name) =>
      children(e, name).firstOrNull?.innerText.trim() ?? '';
  Uri? resolve(String? href) {
    if (href == null) return null;
    final uri = base.resolve(href);
    return uri.isScheme('http') || uri.isScheme('https') ? uri : null;
  }

  final entries = <OpdsEntry>[];
  for (final entry in children(root, 'entry')) {
    Uri? feed, file;
    String? ext;
    for (final link in children(entry, 'link')) {
      final rel = link.getAttribute('rel') ?? '';
      final type = (link.getAttribute('type') ?? '').split(';').first;
      final href = resolve(link.getAttribute('href'));
      if (rel.startsWith('http://opds-spec.org/acquisition')) {
        // Prefer EPUB when several formats are offered.
        if (_types[type] != null && (file == null || type.contains('epub'))) {
          file = href;
          ext = _types[type];
        }
      } else if (type == 'application/atom+xml') {
        feed ??= href;
      }
    }
    if (file == null && feed == null) continue;
    final author = children(entry, 'author').firstOrNull;
    entries.add(OpdsEntry(
      text(entry, 'title'),
      author == null ? '' : text(author, 'name'),
      feed: feed,
      file: file,
      ext: ext,
    ));
  }
  final next = children(root, 'link')
      .where((l) => l.getAttribute('rel') == 'next')
      .firstOrNull;
  return (entries: entries, next: resolve(next?.getAttribute('href')));
}
