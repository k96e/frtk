import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/device_provider.dart';
import '../providers/ntrip_provider.dart';
import '../providers/rtcm_recorder_provider.dart';

class RtcmRecordPanel extends StatefulWidget {
  const RtcmRecordPanel({super.key});

  @override
  State<RtcmRecordPanel> createState() => _RtcmRecordPanelState();
}

class _RtcmRecordPanelState extends State<RtcmRecordPanel> {
  @override
  void initState() {
    super.initState();
    final recorder = context.read<RtcmRecorderProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      recorder.refreshRecordings();
    });
  }

  Future<void> _share(RtcmRecording recording) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,', recording.path]);
      } else {
        await Share.shareXFiles(
          [XFile(recording.path, mimeType: 'application/octet-stream')],
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("操作失败: $e")));
    }
  }

  Future<void> _confirmDelete(RtcmRecording recording) async {
    final recorder = context.read<RtcmRecorderProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除录制文件'),
        content: Text('确定删除 ${recording.name}？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await recorder.deleteRecording(recording);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ntripConnected = context.select<NtripProvider, bool>((p) => p.isConnected);
    final deviceConnected = context.select<DeviceProvider, bool>((p) => p.isConnected);

    return Consumer<RtcmRecorderProvider>(
      builder: (context, recorder, child) {
        final isRecording = recorder.isRecording;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RTCM 录制',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 24),
              _buildStatusCard(recorder, ntripConnected, deviceConnected),
              const SizedBox(height: 16),
              const Text(
                '录制来源',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              for (final source in RtcmSource.values)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  title: Text(source.label, style: const TextStyle(fontSize: 14)),
                  value: recorder.selectedSources.contains(source),
                  onChanged: isRecording
                      ? null
                      : (value) => recorder.setSourceSelected(source, value!),
                ),
              if (recorder.selectedSources.isEmpty)
                const Text('请至少选择一个录制来源', style: TextStyle(color: Colors.red)),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  icon: Icon(isRecording ? Icons.stop : Icons.fiber_manual_record),
                  label: Text(isRecording ? '停止录制' : '开始录制'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isRecording ? Colors.red : Colors.blue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isRecording
                      ? recorder.stop
                      : recorder.canStart
                          ? recorder.start
                          : null,
                ),
              ),
              if (recorder.error != null) ...[
                const SizedBox(height: 12),
                Text(recorder.error!, style: const TextStyle(color: Colors.red)),
              ],
              for (final entry in recorder.tracks.entries) ...[
                const SizedBox(height: 24),
                _buildTrack(entry.key, entry.value),
              ],
              const SizedBox(height: 32),
              const Text(
                '录制文件',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              if (recorder.directoryPath != null) ...[
                const SizedBox(height: 4),
                SelectableText(
                  recorder.directoryPath!,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              const SizedBox(height: 8),
              if (recorder.recordings.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('暂无录制文件', style: TextStyle(color: Colors.grey[600])),
                )
              else
                for (final recording in recorder.recordings)
                  _buildRecording(recorder, recording),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusCard(
    RtcmRecorderProvider recorder,
    bool ntripConnected,
    bool deviceConnected,
  ) {
    final isRecording = recorder.isRecording;
    final color = isRecording ? Colors.red : Colors.grey;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isRecording ? Colors.red.withOpacity(0.1) : Colors.grey[200],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(Icons.fiber_manual_record, color: color, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isRecording
                      ? '正在录制，开始于 ${_formatClock(recorder.startTime!)}'
                      : '未在录制',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  'NTRIP: ${ntripConnected ? '已连接' : '未连接'}    '
                  '接收机: ${deviceConnected ? '已连接' : '未连接'}',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrack(RtcmSource source, RtcmTrack track) {
    final types = track.messageStats.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          source.label,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          track.messageCount == 0
              ? '未收到 RTCM 消息'
              : '${track.messageCount} 条消息，${_formatSize(track.byteCount)}',
        ),
        if (types.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in types)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text('$type × ${track.messageStats[type]}'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRecording(RtcmRecorderProvider recorder, RtcmRecording recording) {
    final isActive = recorder.isActive(recording);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.insert_drive_file),
      title: Text(recording.name, style: const TextStyle(fontSize: 14)),
      subtitle: Text(isActive ? '正在录制' : _formatSize(recording.size)),
      trailing: isActive
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(Platform.isWindows ? Icons.folder_open : Icons.share),
                  tooltip: Platform.isWindows ? '在文件夹中显示' : '分享',
                  onPressed: () => _share(recording),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: '删除',
                  onPressed: () => _confirmDelete(recording),
                ),
              ],
            ),
    );
  }

  String _formatClock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}:'
      '${time.second.toString().padLeft(2, '0')}';

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(2)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }
}
