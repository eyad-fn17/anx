import 'package:anx_reader/service/my_lists.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/service/dictionary.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class SearchMenu extends StatefulWidget {
  const SearchMenu({
    super.key,
    required this.query,
    required this.decoration,
    required this.axis,
  });

  final String query;
  final BoxDecoration decoration;
  final Axis axis;

  @override
  State<SearchMenu> createState() => _SearchMenuState();
}

class _SearchMenuState extends State<SearchMenu> {
  late final String _url;
  InAppWebViewController? _webViewController;
  // Single words show their meaning first; everything else goes to the web.
  late final String? _word = dictionaryWord(widget.query);
  late bool _showWeb = _word == null;
  late Future<List<Definition>> _definitions =
      _word == null ? Future.value(const []) : _lookUp();

  @override
  void initState() {
    super.initState();
    final engine = Prefs().selectedSearchEngine;
    _url = engine.buildUrl(widget.query);
  }

  // Words that have a meaning are kept for review under "My reading".
  Future<List<Definition>> _lookUp() async {
    final entries = await lookUpWord(_word!);
    if (entries.isNotEmpty && entries.first.meanings.isNotEmpty) {
      await savedWords.add(_word!, entries.first.meanings.first);
    }
    return entries;
  }

  Widget _meaning() => FutureBuilder<List<Definition>>(
        future: _definitions,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(child: Text('Could not reach the dictionary.'));
          }
          if (snapshot.data!.isEmpty) {
            return const Center(child: Text('No definition found. Try Web.'));
          }
          return ListView(
            children: [
              Text(_word!, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              for (final entry in snapshot.data!) ...[
                Text(entry.partOfSpeech,
                    style: const TextStyle(fontStyle: FontStyle.italic)),
                for (var i = 0; i < entry.meanings.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text('${i + 1}. ${entry.meanings[i]}'),
                  ),
                const SizedBox(height: 8),
              ],
              Text('Wiktionary, CC BY-SA',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        child: Container(
          height: widget.axis == Axis.vertical ? double.infinity : 350,
          width: widget.axis == Axis.vertical ? 300 : double.infinity,
          decoration: widget.decoration,
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${L10n.of(context).contextMenuSearch}: ${widget.query}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        overflow: TextOverflow.ellipsis,
                      ),
                      maxLines: 1,
                    ),
                  ),
                  if (_word != null)
                    TextButton(
                      onPressed: () => setState(() => _showWeb = !_showWeb),
                      child: Text(_showWeb ? 'Meaning' : 'Web'),
                    ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: () {
                      if (_showWeb) {
                        _webViewController?.loadUrl(
                          urlRequest: URLRequest(url: WebUri(_url)),
                        );
                      } else {
                        setState(() {
                          _definitions = _lookUp();
                        });
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (!_showWeb) Expanded(child: _meaning()),
              if (_showWeb) Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(_url)),
                    initialSettings: InAppWebViewSettings(
                      isInspectable: kDebugMode,
                      mediaPlaybackRequiresUserGesture: false,
                      allowsInlineMediaPlayback: true,
                    ),
                    gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                      Factory<OneSequenceGestureRecognizer>(
                        () => EagerGestureRecognizer(),
                      ),
                    },
                    onWebViewCreated: (controller) {
                      _webViewController = controller;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
