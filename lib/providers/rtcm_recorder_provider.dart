import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../rtcm.dart';

/// RTCM 数据来源，每个来源录制到各自的文件
enum RtcmSource {
  ntrip('NTRIP', 'NTRIP 差分数据'),
  device('DEVICE', '接收机串口输出');

  final String fileTag;
  final String label;

  const RtcmSource(this.fileTag, this.label);
}

/// 单个来源在一次录制中的状态
class RtcmTrack {
  final String path;
  final RtcmFrameExtractor _extractor = RtcmFrameExtractor();
  final Map<int, int> _messageStats = {};
  RandomAccessFile? _file;
  int _messageCount = 0;
  int _byteCount = 0;

  RtcmTrack(this.path);

  int get messageCount => _messageCount;
  int get byteCount => _byteCount;
  Map<int, int> get messageStats => Map.unmodifiable(_messageStats);

  void _write(List<RtcmFrame> frames) {
    if (frames.isEmpty) return;

    final bytes = BytesBuilder(copy: false);
    for (final frame in frames) {
      bytes.add(frame.bytes);
    }
    // 收到第一条消息时才创建文件，避免留下空文件。
    // 同步写入使数据立即交给系统，应用被杀死时不会丢失已收到的消息。
    _file ??= File(path).openSync(mode: FileMode.append);
    _file!.writeFromSync(bytes.takeBytes());

    for (final frame in frames) {
      _messageCount++;
      _byteCount += frame.bytes.length;
      final type = frame.messageType;
      if (type != null) {
        _messageStats.update(type, (value) => value + 1, ifAbsent: () => 1);
      }
    }
  }

  void _close() {
    final file = _file;
    _file = null;
    file?.closeSync();
  }
}

class RtcmRecording {
  final String path;
  final int size;

  RtcmRecording({required this.path, required this.size});

  String get name => path.split(Platform.pathSeparator).last;
}

class RtcmRecorderProvider extends ChangeNotifier {
  static const String _extension = '.rtcm';
  static const String _sourcesKey = 'rtcm_record_sources';

  final Future<Directory> Function() _resolveDirectory;

  bool _isRecording = false;
  bool _isStarting = false;
  bool _isDisposed = false;
  DateTime? _startTime;
  String? _error;
  String? _directoryPath;
  Set<RtcmSource> _selectedSources = RtcmSource.values.toSet();
  Map<RtcmSource, RtcmTrack> _tracks = {};
  List<RtcmRecording> _recordings = [];

  RtcmRecorderProvider({Future<Directory> Function()? resolveDirectory})
      : _resolveDirectory = resolveDirectory ?? _defaultDirectory;

  bool get isRecording => _isRecording;
  Set<RtcmSource> get selectedSources => Set.unmodifiable(_selectedSources);
  bool get canStart => !_isRecording && _selectedSources.isNotEmpty;
  DateTime? get startTime => _startTime;
  String? get error => _error;
  String? get directoryPath => _directoryPath;

  /// 当前（或上一次）录制中各来源的状态
  Map<RtcmSource, RtcmTrack> get tracks => Map.unmodifiable(_tracks);
  List<RtcmRecording> get recordings => List.unmodifiable(_recordings);

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_sourcesKey);
    if (saved == null || _isRecording) return;
    _selectedSources =
        RtcmSource.values.where((source) => saved.contains(source.name)).toSet();
    _notify();
  }

  /// 选择是否录制某个来源，录制过程中不可更改
  Future<void> setSourceSelected(RtcmSource source, bool selected) async {
    if (_isRecording || _isStarting) return;
    _selectedSources = {
      for (final value in RtcmSource.values)
        if (value == source ? selected : _selectedSources.contains(value)) value,
    };
    _notify();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _sourcesKey, [for (final value in _selectedSources) value.name]);
  }

  static Future<Directory> _defaultDirectory() async {
    final base = (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
        await getApplicationDocumentsDirectory();
    return Directory('${base.path}${Platform.pathSeparator}frtk_rtcm');
  }

  Future<Directory> _openDirectory() async {
    final directory = await _resolveDirectory();
    await directory.create(recursive: true);
    _directoryPath = directory.path;
    return directory;
  }

  Future<void> start() async {
    if (!canStart || _isStarting) return;
    _isStarting = true;

    try {
      final directory = await _openDirectory();
      if (_isDisposed) return;

      final now = DateTime.now();
      final prefix = '${directory.path}${Platform.pathSeparator}${_formatTime(now)}';
      _tracks = {
        for (final source in _selectedSources)
          source: RtcmTrack('${prefix}_${source.fileTag}$_extension'),
      };
      _startTime = now;
      _error = null;
      _isRecording = true;
    } catch (e) {
      _error = "无法开始录制: $e";
    } finally {
      _isStarting = false;
    }
    _notify();
  }

  void addData(RtcmSource source, List<int> data) {
    if (!_isRecording) return;

    final track = _tracks[source];
    if (track == null) return;
    try {
      final frames = track._extractor.add(data);
      if (frames.isEmpty) return;
      track._write(frames);
    } catch (e) {
      _finishTracks();
      _error = "写入失败，录制已停止: $e";
      refreshRecordings();
    }
    _notify();
  }

  Future<void> stop() async {
    if (!_isRecording) return;
    _finishTracks();
    _notify();
    await refreshRecordings();
  }

  void _finishTracks() {
    _isRecording = false;
    for (final track in _tracks.values) {
      try {
        track._write(track._extractor.finish());
      } catch (e) {
        _error = "写入失败: $e";
      }
      try {
        track._close();
      } catch (e) {
        _error = "关闭文件失败: $e";
      }
    }
  }

  Future<void> refreshRecordings() async {
    try {
      final directory = await _openDirectory();
      final recordings = <RtcmRecording>[];
      await for (final entity in directory.list()) {
        if (entity is File && entity.path.endsWith(_extension)) {
          recordings.add(RtcmRecording(
            path: entity.path,
            size: await entity.length(),
          ));
        }
      }
      // 文件名以时间开头，倒序即最新的在前
      recordings.sort((a, b) => b.name.compareTo(a.name));
      _recordings = recordings;
    } catch (e) {
      _error = "读取录制文件失败: $e";
    }
    _notify();
  }

  /// 正在写入的文件不允许分享或删除
  bool isActive(RtcmRecording recording) =>
      _isRecording && _tracks.values.any((track) => track.path == recording.path);

  Future<void> deleteRecording(RtcmRecording recording) async {
    if (isActive(recording)) return;
    try {
      await File(recording.path).delete();
    } catch (e) {
      _error = "删除失败: $e";
    }
    await refreshRecordings();
  }

  static String _formatTime(DateTime time) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${pad(time.month)}${pad(time.day)}'
        '_${pad(time.hour)}${pad(time.minute)}${pad(time.second)}';
  }

  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    if (_isRecording) _finishTracks();
    super.dispose();
  }
}
