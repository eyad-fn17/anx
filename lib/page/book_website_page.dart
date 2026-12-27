import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/page/home_page.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/utils/get_path/get_temp_dir.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

const _mimeExtensions = {
  'application/epub+zip': 'epub',
  'application/pdf': 'pdf',
  'application/x-mobipocket-ebook': 'mobi',
  'application/vnd.amazon.ebook': 'azw3',
  'application/x-fictionbook+xml': 'fb2',
  'text/plain': 'txt',
};

/// Searches the reader's own website for a title and imports what they pick.
Future<void> findOnMyWebsite(
  BuildContext context,
  WidgetRef ref,
  String title,
) async {
  final short = title.split(RegExp(r'[:(\[]')).first.trim();
  final file = await Navigator.of(context).push<File>(
    MaterialPageRoute(builder: (_) => BookWebsitePage(search: short)),
  );
  if (file != null && context.mounted) importBookList([file], context, ref);
}

// Types into the site's own search box and submits it.
String _searchScript(String title) => '''
(() => {
  const wanted = /search|query|keyword|^(q|s|term)\$/i;
  const typed = [...document.querySelectorAll('input')].filter(i =>
    ['text', 'search', ''].includes(i.getAttribute('type') || ''));
  const named = i => i.type === 'search' || i.closest('[role="search"]') ||
    [i.name, i.id, i.placeholder, i.className,
     i.getAttribute('aria-label') || '',
     (i.form && i.form.getAttribute('action')) || ''].some(v => wanted.test(v));
  const shown = i => i.getClientRects().length > 0;
  // A box hidden behind a magnifier icon still works if it sits in a form.
  const input = typed.find(i => shown(i) && named(i)) ||
    typed.find(i => i.form && named(i));
  if (!input) return false;
  input.value = ${jsonEncode(title)};
  input.dispatchEvent(new Event('input', { bubbles: true }));
  if (input.form) input.form.requestSubmit();
  else input.dispatchEvent(new KeyboardEvent('keydown',
    { key: 'Enter', keyCode: 13, bubbles: true }));
  return true;
})()
''';

/// Browses a website chosen by the user. Pops with the downloaded book file.
class BookWebsitePage extends StatefulWidget {
  const BookWebsitePage({super.key, this.search});

  /// A title to look up once the site has loaded.
  final String? search;

  @override
  State<BookWebsitePage> createState() => _BookWebsitePageState();
}

class _BookWebsitePageState extends State<BookWebsitePage> {
  InAppWebViewController? _controller;
  String _website = Prefs().bookWebsite;
  double? _progress;
  bool _downloading = false;
  late String? _pendingSearch = widget.search;

  Future<void> _search(InAppWebViewController controller) async {
    final title = _pendingSearch;
    if (title == null) return;
    _pendingSearch = null;
    // Some sites build their search box late, so try a few times.
    for (var attempt = 0; attempt < 4; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      final found =
          await controller.evaluateJavascript(source: _searchScript(title));
      if (found == true) return;
    }
    // No search box: ask a search engine for the title on this website.
    final host = Uri.tryParse(_website)?.host ?? '';
    await controller.loadUrl(
      urlRequest: URLRequest(
        url: WebUri.uri(Uri.https(
            'www.google.com', '/search', {'q': 'site:$host $title'})),
      ),
    );
  }

  Future<void> _editWebsite() async {
    var text = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Book website'),
        content: TextFormField(
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'gutenberg.org'),
          onChanged: (value) => text = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    var url = entered?.trim() ?? '';
    if (url.isEmpty || !mounted) return;
    if (!url.contains('://')) url = 'https://$url';
    Prefs().bookWebsites = {...Prefs().bookWebsites, url}.toList();
    _open(url);
  }

  void _open(String url) {
    Prefs().bookWebsite = url;
    setState(() => _website = url);
    _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  void _removeCurrent() {
    final rest = Prefs().bookWebsites..remove(_website);
    Prefs().bookWebsites = rest;
    if (rest.isNotEmpty) return _open(rest.first);
    Prefs().bookWebsite = '';
    setState(() {
      _website = '';
      _controller = null;
    });
  }

  Future<void> _download(DownloadStartRequest request) async {
    if (_downloading) return;
    final url = request.url;
    if (url.scheme != 'http' && url.scheme != 'https') {
      AnxToast.show('This kind of download link is not supported.');
      return;
    }
    setState(() {
      _downloading = true;
      _progress = null;
    });

    try {
      // Send the site's cookies so downloads that need a login still work.
      final cookies = await CookieManager.instance(
              webViewEnvironment: webViewEnvironment)
          .getCookies(url: url);
      final temp = await getAnxTempDir();
      final partial = File('${temp.path}/website_download');
      final response = await Dio().download(
        url.toString(),
        partial.path,
        options: Options(headers: {
          if (request.userAgent != null) 'User-Agent': request.userAgent,
          if (cookies.isNotEmpty)
            'Cookie': cookies.map((c) => '${c.name}=${c.value}').join('; '),
        }),
        onReceiveProgress: (received, total) {
          if (mounted && total > 0) {
            setState(() => _progress = received / total);
          }
        },
      );

      final name = _fileName(request, response.headers);
      if (name == null) {
        await partial.delete();
        AnxToast.show('That file is not a supported book format.');
        return;
      }
      final file = await partial.rename('${temp.path}/$name');
      if (mounted) Navigator.pop(context, file);
    } catch (e) {
      AnxToast.show('Download failed.');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  String? _fileName(DownloadStartRequest request, Headers headers) {
    final disposition = headers.value('content-disposition') ??
        request.contentDisposition ??
        '';
    var name = RegExp(r'filename="?([^";]+)', caseSensitive: false)
            .firstMatch(disposition)
            ?.group(1) ??
        request.suggestedFilename ??
        (request.url.pathSegments.isEmpty
            ? 'book'
            : request.url.pathSegments.last);
    name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();

    if (allowBookExtensions.contains(name.split('.').last.toLowerCase())) {
      return name;
    }
    final mime = headers.value('content-type')?.split(';').first.trim() ??
        request.mimeType;
    final extension = _mimeExtensions[mime];
    return extension == null ? null : '$name.$extension';
  }

  @override
  Widget build(BuildContext context) {
    // The system back button steps back through the website before leaving.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _controller?.canGoBack() ?? false) {
          await _controller?.goBack();
        } else {
          navigator.pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Get books'),
        actions: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios),
            tooltip: 'Previous page',
            onPressed: () => _controller?.goBack(),
          ),
          IconButton(
            icon: const Icon(Icons.home),
            onPressed: _website.isEmpty
                ? null
                : () => _controller?.loadUrl(
                    urlRequest: URLRequest(url: WebUri(_website))),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            // '+' adds a site, '-' removes this one, anything else opens it.
            onSelected: (value) {
              if (value == '+') {
                _editWebsite();
              } else if (value == '-') {
                _removeCurrent();
              } else {
                _open(value);
              }
            },
            itemBuilder: (_) => [
              for (final site in Prefs().bookWebsites)
                CheckedPopupMenuItem(
                  value: site,
                  checked: site == _website,
                  child: Text(Uri.tryParse(site)?.host ?? site),
                ),
              const PopupMenuItem(value: '+', child: Text('Add website')),
              if (_website.isNotEmpty)
                const PopupMenuItem(value: '-', child: Text('Remove this one')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_downloading) LinearProgressIndicator(value: _progress),
          Expanded(
            child: _website.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.travel_explore, size: 64),
                        const SizedBox(height: 16),
                        const Text('Download books straight into your library.'),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _editWebsite,
                          child: const Text('Set your book website'),
                        ),
                      ],
                    ),
                  )
                : InAppWebView(
                    webViewEnvironment: webViewEnvironment,
                    initialUrlRequest: URLRequest(url: WebUri(_website)),
                    initialSettings:
                        InAppWebViewSettings(useOnDownloadStart: true),
                    onWebViewCreated: (controller) => _controller = controller,
                    onLoadStop: (controller, url) => _search(controller),
                    onDownloadStarting: (controller, request) {
                      _download(request);
                      // Stops Windows from also saving its own copy.
                      return DownloadStartResponse(
                        handled: true,
                        action: DownloadStartResponseAction.CANCEL,
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
    );
  }
}
