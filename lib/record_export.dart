import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'providers/record_provider.dart';

const String geoJsonMimeType = 'application/geo+json';

String buildGeoJson(RecordProvider provider) {
  return const JsonEncoder.withIndent('  ').convert(provider.toGeoJson());
}

String defaultFileName([DateTime? now]) {
  final t = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return 'frtk_${t.year}${two(t.month)}${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// 将记录写成临时 GeoJSON 文件供分享或另存，上一次的临时文件会被清除。
Future<File> writeGeoJsonFile(RecordProvider provider) async {
  final temp = await getTemporaryDirectory();
  final directory = Directory('${temp.path}${Platform.pathSeparator}frtk_export');
  if (await directory.exists()) await directory.delete(recursive: true);
  await directory.create(recursive: true);

  final file = File(
      '${directory.path}${Platform.pathSeparator}${defaultFileName()}.geojson');
  return file.writeAsString(buildGeoJson(provider), flush: true);
}
