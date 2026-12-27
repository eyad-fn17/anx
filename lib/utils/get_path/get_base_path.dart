import 'dart:io';

import 'package:anx_reader/utils/get_path/backup_restore.dart';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

String documentPath = '';

/// 本次运行解析出的数据根目录。
///
/// 启动阶段 initBasePath / AnxLog.init / DBHelper.initDB 会并发解析路径，
/// 每次解析都会去探测自定义目录。探针文件名原先固定为 .anx_permission_test，
/// 并发时互相踩踏：一方刚删掉探针，另一方 delete 就抛异常，异常被当成
/// “权限已丢失”，进而把用户设置的自定义路径清空。缓存解析结果既修掉这个
/// 竞态，也避免每次取路径都去戳一次磁盘。
String? _cachedDocumentsPath;

/// 清除缓存，让下一次解析重新读取设置（切换存储位置后调用）
void invalidateDocumentsPathCache() {
  _cachedDocumentsPath = null;
}

/// 获取数据根目录。
///
/// [refresh] 为 true 时忽略缓存重新解析。
Future<String> getAnxDocumentsPath({bool refresh = false}) async {
  if (!refresh && _cachedDocumentsPath != null) {
    return _cachedDocumentsPath!;
  }
  final resolved =
      await activeBackupLibraryPath(await getAnxStorageContainerPath());
  _cachedDocumentsPath = resolved;
  return resolved;
}

Future<String> getAnxStorageContainerPath() async =>
    (await getApplicationDocumentsDirectory()).path;

Future<Directory> getAnxDocumentDir({bool refresh = false}) async {
  return Directory(await getAnxDocumentsPath(refresh: refresh));
}

/// 初始化数据根目录并建好各子目录。
///
/// 必须 await：documentPath 是全局值，AnxLog.init / DBHelper.initDB 都依赖
/// 它已经就绪，之前不 await 会让它们读到空字符串。
Future<void> initBasePath({bool refresh = false}) async {
  final appDocDir = await getAnxDocumentDir(refresh: refresh);
  documentPath = appDocDir.path;
  debugPrint('documentPath: $documentPath');
  for (final dir in [
    getFileDir(),
    getCoverDir(),
    getFontDir(),
    getBgimgDir()
  ]) {
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
  }
}

String getBasePath(String path) {
  // the path that in database using "/"
  path.replaceAll("/", Platform.pathSeparator);
  return '$documentPath${Platform.pathSeparator}$path';
}

Directory getFontDir({String? path}) {
  path ??= documentPath;
  return Directory('$path${Platform.pathSeparator}font');
}

Directory getCoverDir({String? path}) {
  path ??= documentPath;
  return Directory('$path${Platform.pathSeparator}cover');
}

Directory getFileDir({String? path}) {
  path ??= documentPath;
  return Directory('$path${Platform.pathSeparator}file');
}

Directory getBgimgDir({String? path}) {
  path ??= documentPath;
  return Directory('$path${Platform.pathSeparator}bgimg');
}
