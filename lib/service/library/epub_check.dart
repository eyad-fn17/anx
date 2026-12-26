/// EPUB inspection and simple repairs. No Flutter imports.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' show posix;

class EpubReport {
  final issues = <String>[];

  /// The rewritten file, when something could be repaired.
  Uint8List? repaired;
  int fixable = 0;
  String? series;
  double? seriesNo;

  void add(String message, {bool fix = false}) {
    if (fix) fixable++;
    if (issues.length < 40) issues.add(message);
  }
}

Map<String, String> _attrs(String tag) => {
      for (final m in RegExp(
        r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
      ).allMatches(tag))
        m[1]!: m[2] ?? m[3] ?? '',
    };

/// The archive path that [href] points to from a file in [dir].
String _resolve(String dir, String href) {
  var path = href.split('#').first.split('?').first;
  try {
    path = Uri.decodeComponent(path);
  } catch (_) {}
  return posix.normalize(posix.join(dir, path));
}

bool _isLocal(String href) =>
    href.isNotEmpty &&
    !href.startsWith('#') &&
    !RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(href);

EpubReport checkEpub(List<int> bytes) {
  final report = EpubReport();
  final Map<String, ArchiveFile> files;
  try {
    files = {
      for (final f in ZipDecoder().decodeBytes(bytes).files)
        if (f.isFile) f.name: f,
    };
  } catch (_) {
    report.add('The file is not a readable ZIP archive.');
    return report;
  }
  if (files.isEmpty) {
    report.add('The file is empty or not a ZIP archive.');
    return report;
  }
  String text(String name) =>
      utf8.decode(files[name]!.content as List<int>, allowMalformed: true);
  final changed = <String, String>{};

  const mime = 'application/epub+zip';
  if (files.keys.first != 'mimetype' || text('mimetype').trim() != mime) {
    report.add('Missing or misplaced mimetype entry.', fix: true);
  }

  const container = 'META-INF/container.xml';
  var opfPath = files.containsKey(container)
      ? RegExp(
          r'''full-path\s*=\s*["']([^"']+)''',
        ).firstMatch(text(container))?.group(1)
      : null;
  if (opfPath == null || !files.containsKey(opfPath)) {
    opfPath = files.keys.where((n) => n.endsWith('.opf')).firstOrNull;
    if (opfPath == null) {
      report.add('No package (OPF) file; this cannot be repaired.');
      return report;
    }
    report.add('Broken container.xml.', fix: true);
    changed[container] = '<?xml version="1.0"?>'
        '<container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="$opfPath" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>';
  }

  var opf = text(opfPath);
  final dir = posix.dirname(opfPath) == '.' ? '' : posix.dirname(opfPath);
  final items = {
    for (final m in RegExp(r'<(?:opf:)?item\b[^>]*>').allMatches(opf))
      _attrs(m[0]!)['id'] ?? '': (tag: m[0]!, attrs: _attrs(m[0]!)),
  };
  final spine = [
    for (final m in RegExp(r'<(?:opf:)?itemref\b[^>]*>').allMatches(opf))
      _attrs(m[0]!)['idref'] ?? '',
  ];
  final metas = [
    for (final m in RegExp(
      r'<(?:opf:)?meta\b[^>]*?(?:/>|>([^<]*)</(?:opf:)?meta>|>)',
    ).allMatches(opf))
      (attrs: _attrs(m[0]!), text: m[1]?.trim() ?? ''),
  ];

  // Series, as written by Calibre or by EPUB 3.
  String? meta(String name) =>
      metas.where((m) => m.attrs['name'] == name).firstOrNull?.attrs['content'];
  report.series = meta('calibre:series');
  report.seriesNo = double.tryParse(meta('calibre:series_index') ?? '');
  if (report.series == null) {
    final set = metas
        .where((m) => m.attrs['property'] == 'belongs-to-collection')
        .firstOrNull;
    if (set != null) {
      report.series = set.text;
      report.seriesNo = double.tryParse(
        metas
                .where(
                  (m) =>
                      m.attrs['refines'] == '#${set.attrs['id']}' &&
                      m.attrs['property'] == 'group-position',
                )
                .firstOrNull
                ?.text ??
            '',
      );
    }
  }

  String pathOf(Map<String, String> item) => _resolve(dir, item['href'] ?? '');

  for (final MapEntry(key: id, value: item) in items.entries) {
    final path = pathOf(item.attrs);
    if (files.containsKey(path)) continue;
    final type = item.attrs['media-type'] ?? '';
    final kind = type.startsWith('image/')
        ? 'image'
        : type.contains('font')
            ? 'font'
            : type.contains('html')
                ? 'chapter file'
                : 'file';
    // Removing a spine entry would move saved reading positions.
    final fix = !spine.contains(id);
    report.add('Missing $kind: $path', fix: fix);
    if (fix) opf = opf.replaceFirst(item.tag, '');
  }
  for (final id in spine.where((id) => !items.containsKey(id))) {
    report.add('Reading order lists an unknown chapter: $id');
  }

  bool has(Map<String, String> item) => files.containsKey(pathOf(item));
  bool isImage(Map<String, String> item) =>
      (item['media-type'] ?? '').startsWith('image/');
  final coverId = meta('cover');
  final hasCover = items.entries.any(
    (e) =>
        has(e.value.attrs) &&
        ((e.value.attrs['properties'] ?? '').contains('cover-image') ||
            e.key == coverId && isImage(e.value.attrs)),
  );
  if (!hasCover) {
    final guess = items.entries
        .where(
          (e) =>
              isImage(e.value.attrs) &&
              has(e.value.attrs) &&
              '${e.key} ${e.value.attrs['href']}'.toLowerCase().contains(
                    'cover',
                  ),
        )
        .firstOrNull;
    report.add('No cover is declared.', fix: guess != null);
    if (guess != null) {
      opf = opf.replaceFirst(
        RegExp(r'</(?:opf:)?metadata>'),
        '<meta name="cover" content="${guess.key}"/></metadata>',
      );
    }
  }
  if (opf != text(opfPath)) changed[opfPath] = opf;

  if (!items.values.any(
    (i) =>
        has(i.attrs) &&
        ((i.attrs['properties'] ?? '').split(' ').contains('nav') ||
            i.attrs['media-type'] == 'application/x-dtbncx+xml'),
  )) {
    report.add('No table of contents.');
  }

  final ids = <String, Set<String>>{};
  Set<String> idsOf(String path) => ids[path] ??= {
        for (final m in RegExp(
          r'''\b(?:xml:)?(?:id|name)\s*=\s*["']([^"']*)''',
        ).allMatches(text(path)))
          m[1]!,
      };

  for (final item in items.values) {
    final path = pathOf(item.attrs);
    if (!files.containsKey(path)) continue;
    final type = item.attrs['media-type'] ?? '';
    final base = posix.dirname(path) == '.' ? '' : posix.dirname(path);
    if (type == 'text/css') {
      for (final m in RegExp(
        r'''url\(\s*["']?([^"')]+)''',
      ).allMatches(text(path))) {
        final target = _resolve(base, m[1]!);
        if (_isLocal(m[1]!) && !files.containsKey(target)) {
          final font = RegExp(r'\.(ttf|otf|woff2?)$').hasMatch(target);
          report.add('Missing ${font ? 'font' : 'file'}: $target');
        }
      }
      continue;
    }
    final isNcx = type == 'application/x-dtbncx+xml';
    final isPage = type == 'application/xhtml+xml' || type == 'text/html';
    if (!isNcx && !isPage) continue;
    var page = text(path);
    if (isPage) {
      var valid = RegExp(r'<(\w+:)?(html|body)\b').hasMatch(page);
      try {
        final raw = files[path]!.content as List<int>;
        // UTF-16 is also allowed in EPUB.
        if (raw.length < 2 || (raw[0] != 0xff && raw[0] != 0xfe)) {
          utf8.decode(raw);
        }
      } catch (_) {
        valid = false;
      }
      if (!valid) {
        report.add('Invalid chapter file: $path');
        continue;
      }
    }
    final original = page;
    final isToc = isNcx || (item.attrs['properties'] ?? '').contains('nav');
    for (final m in RegExp(
      r'<(a|img|image|link|content)\b[^>]*>',
    ).allMatches(original)) {
      final attrs = _attrs(m[0]!);
      final href = attrs['href'] ?? attrs['src'] ?? attrs['xlink:href'] ?? '';
      if (!_isLocal(href) && !href.startsWith('#')) continue;
      final target = href.startsWith('#') ? path : _resolve(base, href);
      if (!files.containsKey(target)) {
        if (m[1] == 'img') {
          report.add('Missing image in $path: $href', fix: true);
          page = page.replaceFirst(
            RegExp('${RegExp.escape(m[0]!)}(\\s*</img>)?'),
            '',
          );
        } else {
          report.add('Broken ${isToc ? 'contents' : 'internal'} link: $href');
        }
      } else if (href.contains('#')) {
        final anchor = href.substring(href.indexOf('#') + 1);
        if (anchor.isNotEmpty &&
            RegExp(r'\.x?html?$').hasMatch(target) &&
            !idsOf(target).contains(anchor)) {
          report.add('Broken ${isToc ? 'contents' : 'internal'} anchor: $href');
        }
      }
    }
    if (page != original) changed[path] = page;
  }

  if (report.fixable > 0) {
    final out = Archive()
      ..addFile(
        ArchiveFile('mimetype', mime.length, utf8.encode(mime))
          ..compress = false,
      );
    for (final name in {...files.keys, ...changed.keys}) {
      if (name == 'mimetype') continue;
      final data = changed.containsKey(name)
          ? utf8.encode(changed[name]!)
          : files[name]!.content as List<int>;
      out.addFile(ArchiveFile(name, data.length, data));
    }
    report.repaired = Uint8List.fromList(ZipEncoder().encode(out)!);
  }
  return report;
}
