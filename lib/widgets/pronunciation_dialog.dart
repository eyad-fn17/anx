import 'package:anx_reader/service/journal.dart';
import 'package:flutter/material.dart';

Future<void> showPronunciations(BuildContext context) async {
  final from = TextEditingController();
  final to = TextEditingController();
  await showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: const Text('Pronunciations'),
        content: SizedBox(
          width: 400,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final rule in Journal.pronunciations.read())
                ListTile(
                  title: Text('${rule['from']} → ${rule['to']}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await Journal.pronunciations
                          .remove('from', rule['from']);
                      refresh(() {});
                    },
                  ),
                ),
              TextField(
                controller: from,
                decoration: const InputDecoration(labelText: 'Written word'),
              ),
              TextField(
                controller: to,
                decoration: const InputDecoration(labelText: 'Say it as'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () async {
              if (from.text.trim().isEmpty) return;
              await Journal.pronunciations.add(
                {'from': from.text.trim(), 'to': to.text.trim()},
                unique: 'from',
              );
              refresh(() {
                from.clear();
                to.clear();
              });
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}
