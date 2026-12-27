import 'dart:async';

import 'package:anx_reader/utils/webView/epub_webview_controller.dart';
import 'package:anx_reader/utils/webView/in_app_epub_webview_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// InAppWebView wrapper exposing an [EpubWebViewController].
class EpubWebView extends StatelessWidget {
  const EpubWebView({
    super.key,
    required this.url,
    required this.onWebViewCreated,
    this.onLoadStop,
    this.onConsoleMessage,
    this.initialSettings,
    this.contextMenu,
  });

  final String url;
  final FutureOr<void> Function(EpubWebViewController controller)
      onWebViewCreated;
  final void Function(EpubWebViewController controller, Uri? url)? onLoadStop;
  final void Function(
          InAppWebViewController controller, ConsoleMessage message)?
      onConsoleMessage;
  final InAppWebViewSettings? initialSettings;
  final ContextMenu? contextMenu;

  @override
  Widget build(BuildContext context) {

    late InAppEpubWebViewController wrapped;
    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: initialSettings,
      contextMenu: contextMenu,
      onWebViewCreated: (controller) {
        wrapped = InAppEpubWebViewController(controller);
        onWebViewCreated(wrapped);
      },
      onLoadStop: (controller, uri) {
        onLoadStop?.call(wrapped, uri);
      },
      onConsoleMessage: onConsoleMessage,
    );
  }
}
