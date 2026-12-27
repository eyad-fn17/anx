import 'package:anx_reader/service/journal.dart';
import 'package:flutter/material.dart';

/// "2026-01-31 14:05" from a stored ISO time.
String journalTime(Object? iso) {
  final t = DateTime.tryParse('$iso')?.toLocal();
  return t == null ? '' : t.toString().substring(0, 16);
}

Future<void> showJournal(
  BuildContext context, {
  required String title,
  required Journal journal,
  required Widget Function(Map<String, dynamic>) tile,
}) {
  final entries = journal.read();
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: entries.isEmpty
            ? const Text('Nothing yet.')
            : ListView.builder(
                shrinkWrap: true,
                itemCount: entries.length,
                itemBuilder: (_, i) => tile(entries[i]),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await journal.clear();
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
