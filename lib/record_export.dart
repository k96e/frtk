import 'dart:convert';
import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';

import 'providers/record_provider.dart';

/// 导出结果：[path] 为 null 表示用户取消了保存。
class ExportResult {
  final String? path;
  const ExportResult(this.path);

  bool get cancelled => path == null;
}

const String _geoJsonMimeType = 'application/geo+json';

String buildGeoJson(RecordProvider provider) {
  return const JsonEncoder.withIndent('  ').convert(provider.toGeoJson());
}

String defaultFileName([DateTime? now]) {
  final t = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return 'frtk_${t.year}${two(t.month)}${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// 将记录写成 GeoJSON 文件。优先弹出"另存为"对话框，
/// 不可用时回退到 file_saver 的默认下载目录。
Future<ExportResult> exportGeoJson(RecordProvider provider) async {
  final bytes = Uint8List.fromList(utf8.encode(buildGeoJson(provider)));
  final name = defaultFileName();

  try {
    // Windows 端的 saveAs 只返回用户选择的路径（扩展名需带点），文件内容要自己写。
    if (Platform.isWindows) {
      final picked = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        ext: '.geojson',
        mimeType: MimeType.custom,
        customMimeType: _geoJsonMimeType,
      );
      if (picked == null || picked.isEmpty) return const ExportResult(null);

      final path =
          picked.toLowerCase().endsWith('.geojson') ? picked : '$picked.geojson';
      await File(path).writeAsBytes(bytes, flush: true);
      return ExportResult(path);
    }

    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      final path = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        ext: 'geojson',
        mimeType: MimeType.custom,
        customMimeType: _geoJsonMimeType,
      );
      if (path == null || path.isEmpty) return const ExportResult(null);
      return ExportResult(path);
    }
  } on UnimplementedError {
    // 当前平台没有另存为对话框，走下面的默认目录。
  }

  final path = await FileSaver.instance.saveFile(
    name: name,
    bytes: bytes,
    ext: 'geojson',
    mimeType: MimeType.custom,
    customMimeType: _geoJsonMimeType,
  );
  return ExportResult(path);
}
