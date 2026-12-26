import 'dart:isolate';

import 'package:anx_reader/page/reading_page.dart';
import 'package:anx_reader/service/library/character_scan.dart';
import 'package:anx_reader/service/library/library_meta.dart';
import 'package:anx_reader/widgets/common/ask_text.dart';
import 'package:anx_reader/widgets/context_menu/earlier_mentions.dart';
import 'package:flutter/material.dart';

const _kinds = {
  'desc': 'Description',
  'note': 'My note',
  'rel': 'Relationship',
};

String? _scanKey;
Future<Cast>? _scan;

Future<Cast> _scanInBackground(List<String> text) =>
    Isolate.run(() => scanCharacters(text));

/// Characters found in the pages read so far. Cached for the current page.
Future<Cast> detectCharacters() {
  final player = epubPlayerKey.currentState!;
  final key = '${player.widget.book.id}|${player.cfi}';
  if (key != _scanKey) {
    _scanKey = key;
    _scan = player.readText().then((text) {
      // Nothing was read back, so try again next time.
      if (text.isEmpty) _scanKey = null;
      return _scanInBackground(text);
    }).onError((Object error, stack) {
      _scanKey = null;
      return Future<Cast>.error(error, stack);
    });
  }
  return _scan!;
}

String _capital(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// What the reader has saved about a name, up to the current position only.
class CharacterCard extends StatefulWidget {
  const CharacterCard({super.key, required this.name});

  final String name;

  @override
  State<CharacterCard> createState() => _CharacterCardState();
}

class _CharacterCardState extends State<CharacterCard> {
  late final Future<Cast>? _detected =
      epubPlayerKey.currentState == null ? null : detectCharacters();

  void _open(String name) =>
      showEarlierMentions(name, epubPlayerKey.currentState!.cfi);

  Widget _automatic(Cast cast) {
    final person = cast.find(widget.name);
    if (person == null) return const SizedBox.shrink();
    Widget relation(String title, String quote, String open) => ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(title),
          subtitle: Text(quote),
          onTap: () => _open(cast.find(open)!.name),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (person.aliases.length > 1) Text(person.aliases.join(' · ')),
        Text('From what you’ve read (automatic)',
            style: Theme.of(context).textTheme.labelLarge),
        for (final sentence in person.descriptions)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(sentence),
          ),
        for (final r in person.relations)
          relation('${_capital(r.rel)} of ${r.to}', r.quote, r.to),
        for (final other in cast.people)
          for (final r in other.relations)
            if (r.to == person.fullName)
              relation('${other.fullName}: ${r.rel}', r.quote, other.fullName),
        if (person.near.isNotEmpty) ...[
          const Text('Often appears with'),
          Wrap(
            spacing: 8,
            children: [
              for (final name in person.near)
                ActionChip(
                  label: Text(name),
                  onPressed: () => _open(cast.find(name)!.name),
                ),
            ],
          ),
        ],
      ],
    );
  }

  int? get _bookId => epubPlayerKey.currentState?.widget.book.id;
  double get _position => epubPlayerKey.currentState?.percentage ?? 0;

  Future<void> _save(List<Map<String, dynamic>>? entries) async {
    await LibraryMeta.setCharacter(_bookId!, widget.name, entries);
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> get _all => [
        ...?LibraryMeta.characters(_bookId!)[widget.name],
      ];

  Future<void> _add(String kind) async {
    String? to;
    if (kind == 'rel') {
      to = await askText(context, 'Related character’s name');
      if (to == null || to.isEmpty || !mounted) return;
    }
    final text = await askText(
      context,
      kind == 'rel'
          ? '${widget.name} is … of $to (e.g. “mother”)'
          : _kinds[kind]!,
    );
    if (text == null || text.isEmpty) return;
    await _save([
      ..._all,
      {'kind': kind, 'text': text, 'to': to, 'at': _position},
    ]);
    // The related character gets an entry too, so it can be opened.
    if (to != null && !LibraryMeta.characters(_bookId!).containsKey(to)) {
      await LibraryMeta.setCharacter(_bookId!, to, [
        {'kind': 'seen', 'text': '', 'at': _position},
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bookId == null) return const SizedBox.shrink();
    final seen = LibraryMeta.visibleCharacters(_bookId!, _position);
    final own = seen[widget.name];
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FutureBuilder<Cast>(
          future: _detected,
          builder: (_, snapshot) => snapshot.hasData
              ? _automatic(snapshot.data!)
              : snapshot.hasError
                  ? const Text('Could not scan this book.')
                  : const LinearProgressIndicator(),
        ),
        for (final e in own ?? const <Map<String, dynamic>>[])
          if (e['kind'] != 'seen')
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                e['kind'] == 'rel'
                    ? '${e['text']} of ${e['to']}'
                    : e['text'] as String,
              ),
              subtitle: Text(_kinds[e['kind']] ?? ''),
              onTap: e['kind'] == 'rel'
                  ? () => showEarlierMentions(
                        e['to'] as String,
                        epubPlayerKey.currentState!.cfi,
                      )
                  : null,
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _save(
                  _all
                    ..removeWhere(
                      (x) =>
                          x['kind'] == e['kind'] &&
                          x['text'] == e['text'] &&
                          x['at'] == e['at'],
                    ),
                ),
              ),
            ),
        // Relationships noted on other characters that point to this one.
        for (final other in seen.entries)
          for (final e in other.value)
            if (e['kind'] == 'rel' && e['to'] == widget.name)
              Text(
                '${other.key}: ${e['text']} of ${widget.name}',
                style: theme.bodyMedium,
              ),
        Wrap(
          spacing: 8,
          children: [
            if (own == null)
              ActionChip(
                label: const Text('Track character'),
                onPressed: () => _save([
                  ..._all,
                  {'kind': 'seen', 'text': '', 'at': _position},
                ]),
              ),
            for (final kind in _kinds.entries)
              ActionChip(
                label: Text('+ ${kind.value}'),
                onPressed: () => _add(kind.key),
              ),
          ],
        ),
      ],
    );
  }
}

/// Characters known at this point of the book.
void showCharacterList(BuildContext context) {
  final player = epubPlayerKey.currentState;
  if (player == null) return;
  final saved =
      LibraryMeta.visibleCharacters(player.widget.book.id, player.percentage)
          .keys
          .toList()
        ..sort();
  final detected = detectCharacters();
  var query = '';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                decoration: const InputDecoration(labelText: 'Find character'),
                onChanged: (v) => setState(() => query = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: FutureBuilder<Cast>(
                future: detected,
                builder: (context, snapshot) {
                  final people = snapshot.data?.people ?? const <Person>[];
                  // (label, name to open, times mentioned)
                  final rows = <(String, String, int?)>[
                    for (final p in people) (p.fullName, p.name, p.mentions),
                    for (final name in saved)
                      if (!people.any((p) => p.name == name))
                        (name, name, null),
                  ];
                  if (rows.isEmpty) {
                    return Center(
                      child: snapshot.connectionState != ConnectionState.done
                          ? const CircularProgressIndicator()
                          : const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text('No characters found yet. Select a '
                                  'name in the text to track it.'),
                            ),
                    );
                  }
                  return ListView(
                    children: [
                      for (final (label, name, count) in rows)
                        if (label.toLowerCase().contains(query))
                          ListTile(
                            title: Text(label),
                            trailing: count == null ? null : Text('$count'),
                            onTap: () {
                              Navigator.pop(context);
                              showEarlierMentions(name, player.cfi);
                            },
                          ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
