import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'get_base_path.dart';

Future<String> getAnxDataBasesPath() async {
  final documentsPath = await getAnxDocumentsPath();
  if (documentsPath != await getAnxStorageContainerPath()) {
    return '$documentsPath${Platform.pathSeparator}databases';
  }
  return getDatabasesPath();
}

Future<Directory> getAnxDataBasesDir() async {
  return Directory(await getAnxDataBasesPath());
}
