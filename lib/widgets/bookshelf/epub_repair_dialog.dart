import 'dart:io';
import 'dart:isolate';

import 'package:anx_reader/main.dart';
import 'package:anx_reader/service/library/epub_check.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:flutter/material.dart';

Future<EpubReport> inspectEpub(String path) =>
    Isolate.run(() => checkEpub(File(path).readAsBytesSync()));

/// Checks an EPUB and offers repairs. Returns true if the file was rewritten.
Future<bool> offerEpubRepair(File file, {bool quiet = true}) async {
  final report = await inspectEpub(file.path);
  if (report.issues.isEmpty) {
    if (!quiet) AnxToast.show('No problems found.');
    return false;
  }
  if (report.repaired == null && quiet) {
    AnxToast.show('${report.issues.length} EPUB problem(s) found.');
    return false;
  }
  final repair = await showDialog<bool>(
    context: navigatorKey.currentContext!,
    builder: (context) => AlertDialog(
      title: Text('Problems in ${file.uri.pathSegments.last}'),
      content: SingleChildScrollView(child: Text(report.issues.join('\n'))),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep as is'),
        ),
        if (report.repaired != null)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Repair ${report.fixable}'),
          ),
      ],
    ),
  );
  if (repair != true) return false;
  await file.writeAsBytes(report.repaired!);
  return true;
}
