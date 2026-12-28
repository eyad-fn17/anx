import 'dart:convert';
import 'dart:io';

import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:anx_reader/service/opds.dart';
import 'package:anx_reader/utils/get_path/get_temp_dir.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Signs in only to the catalog's own server, never to other download hosts.
Options _auth(Map<String, dynamic> catalog, Uri target) {
  final home = Uri.parse(catalog['url'] as String);
  final user = catalog['user'] as String? ?? '';
  return Options(
    responseType: ResponseType.plain,
    headers: {
      if (user.isNotEmpty && target.origin == home.origin)
        'Authorization':
            'Basic ${base64Encode(utf8.encode('$user:${catalog['pass']}'))}',
    },
  );
}

/// The saved catalogs.
class OpdsPage extends ConsumerStatefulWidget {
  const OpdsPage({super.key});

  @override
  ConsumerState<OpdsPage> createState() => _OpdsPageState();
}

class _OpdsPageState extends ConsumerState<OpdsPage> {
  Future<void> _fromLink() async {
    final field = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Download a book from a link'),
        content: TextField(
          controller: field,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…/book.epub'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (url == null) return;
    final uri = Uri.tryParse(url);
    final name = uri == null || uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last.split('/').last;
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        ![...allowBookExtensions, 'zip']
            .contains(name.split('.').last.toLowerCase())) {
      AnxToast.show('Use a link that ends in a book or ZIP file name');
      return;
    }
    try {
      AnxToast.show('Downloading…');
      final dir = await (await getAnxTempDir()).createTemp('link');
      final file = File('${dir.path}/$name');
      await Dio().downloadUri(uri, file.path);
      if (mounted) await importBookList([file], context, ref);
    } catch (_) {
      AnxToast.show('Download failed');
    }
  }

  Future<void> _add() async {
    final fields = {
      for (final label in ['Name', 'Address', 'Username', 'Password'])
        label: TextEditingController(),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add catalog'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final f in fields.entries)
                TextField(
                  controller: f.value,
                  obscureText: f.key == 'Password',
                  decoration: InputDecoration(labelText: f.key),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final url = fields['Address']!.text.trim();
    final uri = Uri.tryParse(url);
    if (ok == true) {
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        AnxToast.show('Enter an address starting with http:// or https://');
      } else {
        final name = fields['Name']!.text.trim();
        await Journal.catalogs.add({
          'name': name.isEmpty ? uri.host : name,
          'url': url,
          'user': fields['Username']!.text.trim(),
          'pass': fields['Password']!.text,
        }, unique: 'url');
      }
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Catalogs'),
        actions: [
          IconButton(
            tooltip: 'Download from a link',
            icon: const Icon(Icons.link),
            onPressed: _fromLink,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _add,
        child: const Icon(Icons.add),
      ),
      body: ListView(
        children: [
          for (final c in Journal.catalogs.read())
            ListTile(
              leading: const Icon(Icons.public),
              title: Text('${c['name']}'),
              subtitle: Text('${c['url']}'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => OpdsFeedPage(
                    catalog: c,
                    url: Uri.parse(c['url'] as String),
                    title: '${c['name']}',
                  ),
                ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await Journal.catalogs.remove('url', c['url']);
                  if (mounted) setState(() {});
                },
              ),
            ),
        ],
      ),
    );
  }
}

class OpdsFeedPage extends ConsumerStatefulWidget {
  const OpdsFeedPage({
    super.key,
    required this.catalog,
    required this.url,
    required this.title,
  });

  final Map<String, dynamic> catalog;
  final Uri url;
  final String title;

  @override
  ConsumerState<OpdsFeedPage> createState() => _OpdsFeedPageState();
}

class _OpdsFeedPageState extends ConsumerState<OpdsFeedPage> {
  final List<OpdsEntry> _entries = [];
  final Set<Uri> _downloading = {};
  Uri? _next;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(widget.url);
  }

  Future<void> _load(Uri url) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await Dio()
          .getUri<String>(url, options: _auth(widget.catalog, url));
      final feed = parseOpds(response.data!, response.realUri);
      _entries.addAll(feed.entries);
      _next = feed.next;
    } catch (e) {
      _error = 'Could not load this catalog.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _download(OpdsEntry entry) async {
    final url = entry.file!;
    setState(() => _downloading.add(url));
    try {
      var name = entry.title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
      if (name.length > 60) name = name.substring(0, 60);
      final dir = await (await getAnxTempDir()).createTemp('opds');
      final file = File('${dir.path}/$name.${entry.ext}');
      await Dio().downloadUri(url, file.path,
          options: _auth(widget.catalog, url)
              .copyWith(responseType: ResponseType.stream));
      if (mounted) importBookList([file], context, ref);
    } catch (e) {
      AnxToast.show('Download failed');
    }
    if (mounted) setState(() => _downloading.remove(url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        children: [
          for (final e in _entries)
            ListTile(
              leading: Icon(e.file == null ? Icons.folder : Icons.book),
              title: Text(e.title),
              subtitle: e.author.isEmpty ? null : Text(e.author),
              trailing: e.file == null
                  ? const Icon(Icons.chevron_right)
                  : _downloading.contains(e.file)
                      ? const CircularProgressIndicator()
                      : const Icon(Icons.download),
              onTap: () {
                if (e.file != null) {
                  if (!_downloading.contains(e.file)) _download(e);
                  return;
                }
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => OpdsFeedPage(
                      catalog: widget.catalog,
                      url: e.feed!,
                      title: e.title,
                    ),
                  ),
                );
              },
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null)
            Center(child: Text(_error!))
          else if (_next != null)
            TextButton(
              onPressed: () => _load(_next!),
              child: const Text('More'),
            )
          else if (_entries.isEmpty)
            const Center(child: Text('Nothing here.')),
        ],
      ),
    );
  }
}
