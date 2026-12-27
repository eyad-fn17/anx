import 'package:permission_handler/permission_handler.dart';

// from localsend
Future<String> getDownloadPath() async {
  var status = await Permission.manageExternalStorage.status;
  if (!status.isGranted) {
    await Permission.manageExternalStorage.request();
  }
  return '/storage/emulated/0/Download';
}
