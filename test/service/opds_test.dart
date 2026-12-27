import 'package:anx_reader/service/opds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads folders, books and the next page; skips unsafe links', () {
    const rel = 'http://opds-spec.org/acquisition';
    final feed = parseOpds('''
<feed xmlns="http://www.w3.org/2005/Atom">
  <link rel="next" href="?page=2"/>
  <entry><title>Shelf</title>
    <link href="shelf" type="application/atom+xml;profile=opds-catalog"/>
  </entry>
  <entry><title>Book</title><author><name>Ann</name></author>
    <link rel="$rel" href="b.pdf" type="application/pdf"/>
    <link rel="$rel/open-access" href="/b.epub" type="application/epub+zip"/>
  </entry>
  <entry><title>Bad</title>
    <link rel="$rel" href="file:///x.epub" type="application/epub+zip"/>
  </entry>
</feed>''', Uri.parse('https://example.org/opds/root'));

    expect(feed.entries.map((e) => e.title), ['Shelf', 'Book']);
    expect('${feed.entries[0].feed}', 'https://example.org/opds/shelf');
    expect('${feed.entries[1].file}', 'https://example.org/b.epub');
    expect(feed.entries[1].ext, 'epub');
    expect(feed.entries[1].author, 'Ann');
    expect('${feed.next}', 'https://example.org/opds/root?page=2');
  });
}
