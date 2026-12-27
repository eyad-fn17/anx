import 'package:flutter/foundation.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';

Future<String?> saveFileToDownload(
    {Uint8List? bytes,
    String? sourceFilePath,
    required String fileName,
    String? mimeType}) async {
  // Book titles often contain characters that are illegal in file names.
  fileName = fileName.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');

  return FlutterFileDialog.saveFile(
    params: SaveFileDialogParams(
      sourceFilePath: sourceFilePath,
      data: bytes,
      mimeTypesFilter: [mimeType ?? 'application/zip'],
      fileName: fileName,
    ),
  );
}
