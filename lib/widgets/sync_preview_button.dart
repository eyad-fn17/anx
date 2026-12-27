import 'package:anx_reader/service/database_sync_manager.dart';
import 'package:anx_reader/service/sync/sync_client_base.dart';
import 'package:anx_reader/service/sync/sync_preview.dart';
import 'package:flutter/material.dart';

/// Downloads a throwaway copy of the cloud database and shows the differences.
class SyncPreviewButton extends StatefulWidget {
  const SyncPreviewButton({
    super.key,
    required this.client,
    required this.remoteDbFileName,
  });

  final SyncClientBase client;
  final String remoteDbFileName;

  @override
  State<SyncPreviewButton> createState() => _SyncPreviewButtonState();
}

class _SyncPreviewButtonState extends State<SyncPreviewButton> {
  Future<SyncPreview>? _preview;

  @override
  Widget build(BuildContext context) {
    if (_preview == null) {
      return TextButton.icon(
        icon: const Icon(Icons.compare_arrows),
        label: const Text('Compare contents'),
        onPressed: () => setState(() {
          _preview = DatabaseSyncManager.previewRemote(
            client: widget.client,
            remoteDbFileName: widget.remoteDbFileName,
          );
        }),
      );
    }
    return FutureBuilder<SyncPreview>(
      future: _preview,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Could not compare.');
        final p = snapshot.data;
        if (p == null) return const LinearProgressIndicator();
        return Text(
          'Only on this device: ${p.booksOnlyHere} books, '
          '${p.notesOnlyHere} notes\n'
          'Only in the cloud: ${p.booksOnlyThere} books, '
          '${p.notesOnlyThere} notes\n'
          'Download discards what is only here. Upload discards what is only '
          'in the cloud. Reading positions are not compared.',
        );
      },
    );
  }
}
