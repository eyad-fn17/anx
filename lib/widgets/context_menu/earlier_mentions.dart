import 'package:anx_reader/main.dart';
import 'package:anx_reader/page/reading_page.dart';
import 'package:anx_reader/widgets/context_menu/character_card.dart';
import 'package:flutter/material.dart';

/// The selection as a name of up to four words, or null if it is too long.
String? mentionName(String selection) {
  final name = selection.trim().replaceAll(
      RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
  if (name.isEmpty || name.length > 40 || name.split(RegExp(r'\s+')).length > 4) {
    return null;
  }
  return name;
}

/// Shows where a name came up before the current position (no spoilers).
Future<void> showEarlierMentions(String name, String cfi) {
  final Future<dynamic> search =
      epubPlayerKey.currentState?.findEarlier(name, cfi) ?? Future.value();
  return showModalBottomSheet<void>(
    context: navigatorKey.currentContext!,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.6,
      child: FutureBuilder<dynamic>(
        future: search,
        builder: (context, snapshot) {
          final done = snapshot.connectionState == ConnectionState.done;
          // The script always returns an object, so null means it failed.
          final failed = done && (snapshot.hasError || snapshot.data == null);
          final first = done && !failed ? snapshot.data['first'] : null;
          final recent = done && !failed
              ? (snapshot.data['recent'] as List?) ?? const []
              : const [];
          final theme = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(name, style: theme.titleLarge),
              const SizedBox(height: 8),
              CharacterCard(name: name),
              const Divider(),
              if (!done)
                const Center(child: CircularProgressIndicator())
              else if (failed)
                const Text('Could not search this book.')
              else if (first == null)
                Text('No earlier mention of “$name”.')
              else ...[
                Text('First appears', style: theme.labelLarge),
                _excerpt(first),
                const Divider(),
                Text('Most recently', style: theme.labelLarge),
                for (final mention in recent.reversed) _excerpt(mention),
              ],
            ],
          );
        },
      ),
    ),
  );
}

Widget _excerpt(dynamic mention) {
  final excerpt = mention['excerpt'];
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '…${excerpt['pre']}'),
          TextSpan(
            text: '${excerpt['match']}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(text: '${excerpt['post']}…'),
        ],
      ),
    ),
  );
}
