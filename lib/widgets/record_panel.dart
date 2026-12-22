import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/gnss_provider.dart';
import '../providers/record_provider.dart';
import '../record_export.dart';

class RecordPanel extends StatefulWidget {
  const RecordPanel({super.key});

  @override
  State<RecordPanel> createState() => _RecordPanelState();
}

class _RecordPanelState extends State<RecordPanel> {
  final TextEditingController _remarkController = TextEditingController();
  bool _isExporting = false;

  @override
  void dispose() {
    _remarkController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _handleRecord() {
    final gnssProvider = context.read<GnssProvider>();
    final recordProvider = context.read<RecordProvider>();

    final record = recordProvider.record(
      gnssProvider,
      remark: _remarkController.text,
    );
    if (record == null) {
      _showMessage("无有效定位，无法记录");
      return;
    }

    _remarkController.clear();
    FocusScope.of(context).unfocus();
    _showMessage("已记录 ${record.name}（${record.quality}）");
  }

  void _handleStartAutoRecord() {
    context.read<RecordProvider>().startAutoRecord(
          context.read<GnssProvider>(),
          remark: _remarkController.text,
        );
    FocusScope.of(context).unfocus();
    _showMessage("已开始自动记录，每秒一点");
  }

  void _handleStopAutoRecord() {
    context.read<RecordProvider>().stopAutoRecord();
    _showMessage("已暂停自动记录");
  }

  Future<void> _handleExport() async {
    final recordProvider = context.read<RecordProvider>();
    if (recordProvider.isEmpty) {
      _showMessage("暂无记录可导出");
      return;
    }

    setState(() => _isExporting = true);
    try {
      final result = await exportGeoJson(recordProvider);
      if (result.cancelled) {
        _showMessage("已取消导出");
      } else {
        _showMessage("已导出到 ${result.path}");
      }
    } catch (e) {
      _showMessage("导出失败: $e");
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _handleClear() async {
    final recordProvider = context.read<RecordProvider>();
    if (recordProvider.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("清空记录"),
        content: Text("确定要删除全部 ${recordProvider.recordCount} 条记录吗？"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("取消"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("清空", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      recordProvider.clear();
      _showMessage("已清空记录");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<GnssProvider, RecordProvider>(
      builder: (context, gnssProvider, recordProvider, child) {
        return Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '数据记录',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  Text(
                    '共 ${recordProvider.recordCount} 条',
                    style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildActionCard(gnssProvider, recordProvider),
              const SizedBox(height: 16),
              Expanded(
                child: recordProvider.isEmpty
                    ? _buildEmptyState()
                    : _buildTable(recordProvider),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionCard(
      GnssProvider gnssProvider, RecordProvider recordProvider) {
    final canRecord = gnssProvider.hasValidPosition;

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildLivePosition(gnssProvider),
            const Divider(height: 24),
            TextField(
              controller: _remarkController,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (canRecord) _handleRecord();
              },
              decoration: InputDecoration(
                isDense: true,
                labelText: '备注',
                hintText: '例如：控制点、墙角、井盖…',
                prefixIcon: const Icon(Icons.edit_note, size: 20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: canRecord ? _handleRecord : null,
                      icon: const Icon(Icons.add_location_alt, size: 24),
                      label: const Text(
                        '记录当前点',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildAutoRecordButton(canRecord, recordProvider),
                ],
              ),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (_isExporting || recordProvider.isEmpty)
                        ? null
                        : _handleExport,
                    icon: _isExporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_alt),
                    label: Text(_isExporting ? '导出中…' : '导出 GeoJSON'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: recordProvider.isEmpty ? null : _handleClear,
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('清空'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 自动记录开关，运行中始终可暂停；开始时需有有效定位。
  Widget _buildAutoRecordButton(
      bool canRecord, RecordProvider recordProvider) {
    final isAuto = recordProvider.isAutoRecording;

    return ElevatedButton.icon(
      onPressed: isAuto
          ? _handleStopAutoRecord
          : (canRecord ? _handleStartAutoRecord : null),
      icon: Icon(isAuto ? Icons.pause : Icons.play_arrow, size: 24),
      label: Text(
        isAuto ? '暂停' : '自动记录',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: isAuto ? Colors.orange : Colors.green,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  /// 实时坐标，随 GnssProvider 更新。
  Widget _buildLivePosition(GnssProvider gnssProvider) {
    final canRecord = gnssProvider.hasValidPosition;
    final quality = gnssProvider.quality;
    final isRtk = quality.contains("RTK");

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.my_location,
              size: 18,
              color: canRecord ? Colors.blue : Colors.grey,
            ),
            const SizedBox(width: 6),
            Text(
              '实时坐标',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.grey[700],
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: (isRtk ? Colors.green : Colors.orange).withOpacity(0.1),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: isRtk ? Colors.green : Colors.orange),
              ),
              child: Text(
                quality,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isRtk ? Colors.green[700] : Colors.orange[800],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _buildLiveValue('纬度', gnssProvider.latitude)),
            Expanded(child: _buildLiveValue('经度', gnssProvider.longitude)),
            Expanded(child: _buildLiveValue('海拔', gnssProvider.altitude)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '卫星 ${gnssProvider.satellites}    HDOP ${gnssProvider.hdop}    '
          'UTC ${gnssProvider.time}',
          style: TextStyle(
            fontSize: 11,
            color: Colors.grey[600],
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  Widget _buildLiveValue(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.playlist_add, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 12),
          Text(
            '暂无记录，点击上方按钮采集当前坐标',
            style: TextStyle(color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(RecordProvider recordProvider) {
    final records = recordProvider.records;

    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(Colors.grey[100]),
            columnSpacing: 20,
            headingTextStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
            dataTextStyle: const TextStyle(
              fontFamily: 'monospace',
              color: Colors.black87,
            ),
            columns: const [
              DataColumn(label: Text('点名')),
              DataColumn(label: Text('备注')),
              DataColumn(label: Text('时间')),
              DataColumn(label: Text('纬度')),
              DataColumn(label: Text('经度')),
              DataColumn(label: Text('海拔')),
              DataColumn(label: Text('定位质量')),
              DataColumn(label: Text('卫星')),
              DataColumn(label: Text('HDOP')),
              DataColumn(label: Text('')),
            ],
            rows: [
              for (int i = 0; i < records.length; i++)
                _buildRow(records[i], i, recordProvider),
            ],
          ),
        ),
      ),
    );
  }

  DataRow _buildRow(
      GnssRecord record, int position, RecordProvider recordProvider) {
    final isRtk = record.quality.contains("RTK");

    return DataRow(
      cells: [
        DataCell(Text(record.name)),
        DataCell(
          record.remark.isEmpty
              ? const Text('—', style: TextStyle(color: Colors.grey))
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    record.remark,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
        ),
        DataCell(Text(record.localTime)),
        DataCell(Text(record.latitude)),
        DataCell(Text(record.longitude)),
        DataCell(Text(record.altitude)),
        DataCell(Text(
          record.quality,
          style: TextStyle(
            color: isRtk ? Colors.green[700] : Colors.orange[800],
            fontWeight: FontWeight.w500,
          ),
        )),
        DataCell(Text(record.satellites)),
        DataCell(Text(record.hdop)),
        DataCell(
          IconButton(
            icon: const Icon(Icons.close, size: 18, color: Colors.grey),
            tooltip: '删除该记录',
            onPressed: () => recordProvider.removeAt(position),
          ),
        ),
      ],
    );
  }
}
