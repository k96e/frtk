import 'dart:io';

import 'package:flutter/material.dart';

import '../file_export.dart';

enum _ExportAction { share, saveAs }

/// 弹出导出面板，由用户选择系统分享或另存为
///
/// 选定方式后才调用 [prepareFile] 取得要导出的文件。
Future<void> showExportSheet(
  BuildContext context, {
  required String title,
  required String mimeType,
  required Future<File> Function() prepareFile,
}) async {
  final messenger = ScaffoldMessenger.of(context);

  final action = await showModalBottomSheet<_ExportAction>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: const Text('系统分享'),
            onTap: () => Navigator.pop(sheetContext, _ExportAction.share),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: const Text('另存为'),
            onTap: () => Navigator.pop(sheetContext, _ExportAction.saveAs),
          ),
        ],
      ),
    ),
  );
  if (action == null) return;

  String? message;
  try {
    final file = await prepareFile();
    switch (action) {
      case _ExportAction.share:
        await shareFile(file, mimeType: mimeType);
      case _ExportAction.saveAs:
        final path = await saveFileAs(file, mimeType: mimeType);
        message = path == null ? "已取消保存" : "已保存到 $path";
    }
  } catch (e) {
    message = "导出失败: $e";
  }
  if (message != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}
