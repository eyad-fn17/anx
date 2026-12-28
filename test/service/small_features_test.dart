import 'dart:io';

import 'package:anx_reader/service/reading_csv.dart';
import 'package:anx_reader/service/tts/pronunciation.dart';
import 'package:anx_reader/service/zip_books.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pronunciation swaps whole words only', () {
    final rules = [
      {'from': 'Dr.', 'to': 'Doctor'},
      {'from': 'cat', 'to': 'kat'},
    ];
    expect(
      applyPronunciations('Dr. Cat saw a category', rules),
      'Doctor kat saw a category',
    );
  });

  test('CSV quotes text and defuses formulas', () {
    final csv = readingCsv([
      {'date': 'd', 'title': '=1+1', 'author': 'a "b"', 'reading_time': 5},
    ]);
    expect(csv, endsWith('"d","\'=1+1","a ""b""","5"'));
  });

  test('ZIP yields its books and cannot escape the folder', () async {
    final dir = await Directory.systemTemp.createTemp('zip');
    addTearDown(() => dir.delete(recursive: true));
    final archive = Archive()
      ..addFile(ArchiveFile('../../evil.epub', 1, [1]))
      ..addFile(ArchiveFile('notes.doc', 1, [1]));
    final zip = File('${dir.path}/a.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive)!);
    final bad = File('${dir.path}/b.zip')..writeAsStringSync('nope');
    final out = Directory('${dir.path}/out');

    final files = await expandZips([zip, bad], ['epub'], out);

    expect(files.map((f) => f.path), ['${out.path}/0/evil.epub', bad.path]);
  });
}
