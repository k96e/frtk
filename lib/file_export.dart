import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:share_plus/share_plus.dart';

String _fileName(File file) => file.path.split(Platform.pathSeparator).last;

/// 启动系统分享
Future<void> shareFile(File file, {required String mimeType}) async {
  await Share.shareXFiles([XFile(file.path, mimeType: mimeType)]);
}

/// 将文件另存到用户选择的位置，返回保存路径，用户取消时返回 null
///
/// 优先弹出"另存为"对话框，不可用时回退到 file_saver 的默认下载目录。
Future<String?> saveFileAs(File file, {required String mimeType}) async {
  final fileName = _fileName(file);
  final dot = fileName.lastIndexOf('.');
  final name = fileName.substring(0, dot);
  final extension = fileName.substring(dot + 1);
  final bytes = await file.readAsBytes();

  try {
    // Windows 端的 saveAs 只返回用户选择的路径（扩展名需带点），文件内容要自己写。
    if (Platform.isWindows) {
      final picked = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        ext: '.$extension',
        mimeType: MimeType.custom,
        customMimeType: mimeType,
      );
      if (picked == null || picked.isEmpty) return null;

      final path = picked.toLowerCase().endsWith('.$extension')
          ? picked
          : '$picked.$extension';
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    }

    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      final path = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        ext: extension,
        mimeType: MimeType.custom,
        customMimeType: mimeType,
      );
      return path == null || path.isEmpty ? null : path;
    }
  } on UnimplementedError {
    // 当前平台没有另存为对话框，走下面的默认目录。
  }

  return FileSaver.instance.saveFile(
    name: name,
    bytes: bytes,
    ext: extension,
    mimeType: MimeType.custom,
    customMimeType: mimeType,
  );
}
