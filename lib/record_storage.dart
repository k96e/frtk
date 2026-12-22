import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 点位记录和 RTCM 录制共用的存储目录
///
/// Android: Android/data/com.k96e.frtk/files/frtk_rtcm
/// Windows: 文档/frtk_rtcm
Future<Directory> resolveRecordDirectory() async {
  final base = (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
      await getApplicationDocumentsDirectory();
  return Directory('${base.path}${Platform.pathSeparator}frtk_rtcm')
      .create(recursive: true);
}
