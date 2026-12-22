import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../record_storage.dart';
import 'gnss_provider.dart';


/// 一条采集记录，保存点击"记录"瞬间的定位快照。
class GnssRecord {
  final int index;
  final DateTime recordedAt;
  final String remark;

  final double latitudeDeg;
  final double longitudeDeg;
  final String latitude;
  final String longitude;

  final String altitude;
  final String geoidHeight;
  final String quality;
  final String satellites;
  final String hdop;
  final String utcTime;

  final String latStdDev;
  final String lonStdDev;
  final String altStdDev;

  final String speed;
  final String course;

  GnssRecord({
    required this.index,
    required this.recordedAt,
    required this.remark,
    required this.latitudeDeg,
    required this.longitudeDeg,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.geoidHeight,
    required this.quality,
    required this.satellites,
    required this.hdop,
    required this.utcTime,
    required this.latStdDev,
    required this.lonStdDev,
    required this.altStdDev,
    required this.speed,
    required this.course,
  });

  String get name => 'P$index';

  /// 从形如 "545.4 m" / "0.012" 的显示字符串中取出数值，无法解析时返回 null。
  static double? parseValue(String raw) {
    if (raw.isEmpty || raw == "--") return null;
    final match = RegExp(r'-?\d+(\.\d+)?').firstMatch(raw);
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  double? get altitudeValue => parseValue(altitude);
  double? get geoidHeightValue => parseValue(geoidHeight);

  static String _two(int v) => v.toString().padLeft(2, '0');

  String get localTime =>
      '${_two(recordedAt.hour)}:${_two(recordedAt.minute)}:${_two(recordedAt.second)}';

  /// 本地时间的 ISO8601 表示，带时区偏移，例如 2026-09-07T15:04:05+08:00。
  String get isoTime {
    final offset = recordedAt.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    final zone = '$sign${_two(abs.inHours)}:${_two(abs.inMinutes % 60)}';
    return '${recordedAt.toIso8601String()}$zone';
  }

  Map<String, dynamic> toGeoJsonFeature() {
    final coordinates = <double>[longitudeDeg, latitudeDeg];
    final alt = altitudeValue;
    if (alt != null) coordinates.add(alt);

    final properties = <String, dynamic>{
      'index': index,
      'name': name,
      'recordedAt': isoTime,
      'utcTime': utcTime,
      'quality': quality,
    };
    if (remark.isNotEmpty) properties['remark'] = remark;

    final satelliteCount = int.tryParse(satellites);
    if (satelliteCount != null) properties['satellites'] = satelliteCount;

    void put(String key, String raw) {
      final value = parseValue(raw);
      if (value != null) properties[key] = value;
    }

    put('hdop', hdop);
    put('altitude', altitude);
    put('geoidHeight', geoidHeight);
    put('latStdDev', latStdDev);
    put('lonStdDev', lonStdDev);
    put('altStdDev', altStdDev);
    put('speed', speed);
    put('course', course);

    return {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': coordinates,
      },
      'properties': properties,
    };
  }

  Map<String, dynamic> toJson() => {
        'index': index,
        'recordedAt': recordedAt.toIso8601String(),
        'remark': remark,
        'latitudeDeg': latitudeDeg,
        'longitudeDeg': longitudeDeg,
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
        'geoidHeight': geoidHeight,
        'quality': quality,
        'satellites': satellites,
        'hdop': hdop,
        'utcTime': utcTime,
        'latStdDev': latStdDev,
        'lonStdDev': lonStdDev,
        'altStdDev': altStdDev,
        'speed': speed,
        'course': course,
      };

  static GnssRecord? fromJson(Map<String, dynamic> json) {
    final index = json['index'];
    final lat = json['latitudeDeg'];
    final lon = json['longitudeDeg'];
    final recordedAt = DateTime.tryParse(json['recordedAt'] as String? ?? '');
    if (index is! int || lat is! num || lon is! num || recordedAt == null) {
      return null;
    }

    String str(String key) => json[key] as String? ?? "--";

    return GnssRecord(
      index: index,
      recordedAt: recordedAt,
      remark: json['remark'] as String? ?? '',
      latitudeDeg: lat.toDouble(),
      longitudeDeg: lon.toDouble(),
      latitude: str('latitude'),
      longitude: str('longitude'),
      altitude: str('altitude'),
      geoidHeight: str('geoidHeight'),
      quality: str('quality'),
      satellites: str('satellites'),
      hdop: str('hdop'),
      utcTime: str('utcTime'),
      latStdDev: str('latStdDev'),
      lonStdDev: str('lonStdDev'),
      altStdDev: str('altStdDev'),
      speed: str('speed'),
      course: str('course'),
    );
  }
}

class RecordProvider extends ChangeNotifier {
  /// 记录以 NDJSON（每行一条）存放，新增记录只需追加一行。
  static const String _recordsFileName = 'records.ndjson';

  /// 点号计数器单独存放，删除末条记录后不会重复使用旧点名。
  static const String _metaFileName = 'records_meta.json';

  /// 早期版本把记录存在 SharedPreferences 里，保留键名用于一次性迁移。
  static const String _legacyRecordsKey = 'records_data';
  static const String _legacyNextIndexKey = 'records_next_index';

  final List<GnssRecord> _records = [];
  int _nextIndex = 1;
  bool _isLoaded = false;
  Future<void> _pendingWrite = Future.value();
  Directory? _directory;

  List<GnssRecord> get records => List.unmodifiable(_records);
  int get recordCount => _records.length;
  bool get isEmpty => _records.isEmpty;
  bool get isLoaded => _isLoaded;

  Future<Directory> _resolveDirectory() async =>
      _directory ??= await resolveRecordDirectory();

  Future<File> _recordsFile() async =>
      File('${(await _resolveDirectory()).path}/$_recordsFileName');

  Future<File> _metaFile() async =>
      File('${(await _resolveDirectory()).path}/$_metaFileName');

  /// 从本地文件恢复记录，应用启动时调用一次。
  Future<void> loadRecords() async {
    if (_isLoaded) return;
    _isLoaded = true;

    // 放入写入队列，使此后新增的记录都等迁移完成后再写入
    await _enqueue(_migrateFromSupportDirectory);

    try {
      final file = await _recordsFile();
      if (await file.exists()) {
        _restore(await file.readAsLines(), await _readStoredNextIndex());
      } else {
        await _migrateFromPreferences();
      }
    } catch (e) {
      debugPrint('恢复记录失败: $e');
    }

    notifyListeners();
  }

  void _restore(List<String> lines, int? storedNextIndex) {
    // 读取期间若已有新采集的记录，则以内存中的为准，避免覆盖。
    if (_records.isNotEmpty) return;

    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is! Map<String, dynamic>) continue;
        final record = GnssRecord.fromJson(decoded);
        if (record != null) _records.add(record);
      } catch (_) {
        // 跳过写入中断留下的残行
      }
    }

    final derived = _records.isEmpty
        ? 1
        : _records.map((r) => r.index).reduce((a, b) => a > b ? a : b) + 1;
    _nextIndex =
        (storedNextIndex != null && storedNextIndex > derived) ? storedNextIndex : derived;
  }

  Future<int?> _readStoredNextIndex() async {
    try {
      final file = await _metaFile();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map && decoded['nextIndex'] is int) {
        return decoded['nextIndex'] as int;
      }
    } catch (_) {
      // 计数器损坏时回退到按最大点号推算
    }
    return null;
  }

  /// 早期版本把记录文件存在应用内部目录，搬到与 RTCM 录制相同的目录。
  Future<void> _migrateFromSupportDirectory() async {
    Directory? oldDirectory;
    try {
      oldDirectory = await getApplicationSupportDirectory();
      final oldRecords = File('${oldDirectory.path}/$_recordsFileName');
      final newRecords = await _recordsFile();
      if (!await oldRecords.exists() || await newRecords.exists()) return;

      final oldMeta = File('${oldDirectory.path}/$_metaFileName');
      final hasMeta = await oldMeta.exists();
      if (hasMeta) await oldMeta.copy((await _metaFile()).path);
      // 先复制再改名，中途退出不会留下不完整的记录文件
      final copied = await oldRecords.copy('${newRecords.path}.tmp');
      await copied.rename(newRecords.path);

      await oldRecords.delete();
      if (hasMeta) await oldMeta.delete();
    } catch (e) {
      debugPrint('迁移记录文件失败: $e');
      // 新目录中没有完整的记录时，本次运行继续使用原目录
      if (oldDirectory != null && !await _hasRecordsFile()) {
        _directory = oldDirectory;
      }
    }
  }

  Future<bool> _hasRecordsFile() async {
    try {
      return await (await _recordsFile()).exists();
    } catch (_) {
      return false;
    }
  }

  /// 把 SharedPreferences 里的旧记录搬到文件，确认写入成功后再清除旧键。
  Future<void> _migrateFromPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_legacyRecordsKey);
    if (raw == null) return;

    _restore(raw, prefs.getInt(_legacyNextIndexKey));
    await _rewriteAll();

    if (await (await _recordsFile()).exists()) {
      await prefs.remove(_legacyRecordsKey);
      await prefs.remove(_legacyNextIndexKey);
      debugPrint('已将 ${_records.length} 条记录迁移到本地文件');
    }
  }

  /// 串行化写入，避免连续操作时互相覆盖。
  Future<void> _enqueue(Future<void> Function() action) {
    _pendingWrite = _pendingWrite.then((_) => action());
    return _pendingWrite;
  }

  /// 追加一条记录：只写新增的一行，不重写整个文件。
  Future<void> _append(GnssRecord record) {
    return _enqueue(() async {
      try {
        final file = await _recordsFile();
        await file.writeAsString(
          '${jsonEncode(record.toJson())}\n',
          mode: FileMode.append,
          flush: true,
        );
        await _writeMeta();
      } catch (e) {
        debugPrint('追加记录失败: $e');
      }
    });
  }

  /// 删除和清空需要重写整个文件，这类操作远少于追加。
  Future<void> _rewriteAll() {
    return _enqueue(() async {
      try {
        final buffer = StringBuffer();
        for (final record in _records) {
          buffer.writeln(jsonEncode(record.toJson()));
        }
        final file = await _recordsFile();
        await file.writeAsString(buffer.toString(), flush: true);
        await _writeMeta();
      } catch (e) {
        debugPrint('保存记录失败: $e');
      }
    });
  }

  Future<void> _writeMeta() async {
    final file = await _metaFile();
    await file.writeAsString(jsonEncode({'nextIndex': _nextIndex}), flush: true);
  }

  /// 采集一条记录，无有效定位时返回 null。
  GnssRecord? record(GnssProvider gnss, {String remark = ''}) {
    if (!gnss.hasValidPosition) return null;

    final record = GnssRecord(
      index: _nextIndex++,
      recordedAt: DateTime.now(),
      remark: remark.trim(),
      latitudeDeg: gnss.latitudeDeg!,
      longitudeDeg: gnss.longitudeDeg!,
      latitude: gnss.latitude,
      longitude: gnss.longitude,
      altitude: gnss.altitude,
      geoidHeight: gnss.geoidHeight,
      quality: gnss.quality,
      satellites: gnss.satellites,
      hdop: gnss.hdop,
      utcTime: gnss.time,
      latStdDev: gnss.latStdDev,
      lonStdDev: gnss.lonStdDev,
      altStdDev: gnss.altStdDev,
      speed: gnss.speed,
      course: gnss.course,
    );

    _records.add(record);
    notifyListeners();
    _append(record);
    return record;
  }

  Timer? _autoTimer;
  String? _lastAutoUtcTime;
  int _autoRecordCount = 0;

  bool get isAutoRecording => _autoTimer != null;

  /// 本次自动记录已采集的点数，每次开始时归零。
  int get autoRecordCount => _autoRecordCount;

  /// 开始自动记录：每秒采集一次，无有效定位或 GNSS 时间未更新时跳过该次。
  void startAutoRecord(GnssProvider gnss, {String remark = ''}) {
    if (_autoTimer != null) return;
    _lastAutoUtcTime = null;
    _autoRecordCount = 0;
    _autoTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!gnss.hasValidPosition || gnss.time == _lastAutoUtcTime) return;
      // 先计数再采集，让 record() 发出的通知带上最新点数
      _autoRecordCount++;
      _lastAutoUtcTime = record(gnss, remark: remark)?.utcTime;
    });
    notifyListeners();
  }

  void stopAutoRecord() {
    if (_autoTimer == null) return;
    _autoTimer!.cancel();
    _autoTimer = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    super.dispose();
  }

  void removeAt(int position) {
    if (position < 0 || position >= _records.length) return;
    _records.removeAt(position);
    notifyListeners();
    _rewriteAll();
  }

  void clear() {
    if (_records.isEmpty) return;
    _records.clear();
    _nextIndex = 1;
    notifyListeners();
    _rewriteAll();
  }

  Map<String, dynamic> toGeoJson() {
    return {
      'type': 'FeatureCollection',
      'name': 'FRTK Records',
      'features': _records.map((r) => r.toGeoJsonFeature()).toList(),
    };
  }
}
