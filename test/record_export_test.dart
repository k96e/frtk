import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frtk/providers/device_provider.dart';
import 'package:frtk/providers/gnss_provider.dart';
import 'package:frtk/providers/ntrip_provider.dart';
import 'package:frtk/providers/record_provider.dart';
import 'package:frtk/providers/rtcm_recorder_provider.dart';
import 'package:frtk/widgets/record_panel.dart';
import 'package:frtk/widgets/rtcm_record_panel.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'rtcm_test_data.dart';

const _gga = '\$GNGGA,010203.00,3000.0000,N,12000.0000,E,4,20,0.6,10.0,M,5.0,M,1.0,0000*00\r\n';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory root;
  late Directory supportDirectory;
  late File recordsFile;
  final sharedContents = <String, List<int>>{};

  Directory sub(String name) => Directory('${root.path}/$name')..createSync();

  setUp(() {
    root = Directory.systemTemp.createTempSync('frtk_export_test');
    supportDirectory = sub('support');
    recordsFile = File('${root.path}/documents/frtk_rtcm/records.ndjson');
    sharedContents.clear();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => switch (call.method) {
        'getApplicationDocumentsDirectory' => sub('documents').path,
        'getApplicationSupportDirectory' => supportDirectory.path,
        'getTemporaryDirectory' => sub('temp').path,
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        for (final path in (call.arguments['paths'] as List).cast<String>()) {
          sharedContents[path.split('/').last] = File(path).readAsBytesSync();
        }
        return 'ok';
      },
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  GnssProvider positionedGnss() => GnssProvider()..processData(_gga);

  /// 等待记录写入文件
  Future<void> waitForLines(int count) async {
    for (int i = 0; i < 100; i++) {
      if (recordsFile.existsSync() && recordsFile.readAsLinesSync().length == count) return;
      await Future.delayed(const Duration(milliseconds: 10));
    }
    fail('记录文件未写入 $count 行');
  }

  group('记录存储', () {
    /// 生成旧版本留在应用内部目录的记录文件
    Future<void> createOldRecords() async {
      final provider = RecordProvider();
      await provider.loadRecords();
      final gnss = positionedGnss();
      provider.record(gnss, remark: 'old');
      await waitForLines(1);
      await Future.delayed(const Duration(milliseconds: 50));
      recordsFile.renameSync('${supportDirectory.path}/records.ndjson');
      File('${recordsFile.parent.path}/records_meta.json').deleteSync();
      File('${supportDirectory.path}/records_meta.json')
          .writeAsStringSync(jsonEncode({'nextIndex': 8}));
      gnss.dispose();
      provider.dispose();
    }

    test('旧目录的记录迁移到共用目录，迁移期间新增的记录不丢失', () async {
      await createOldRecords();

      final provider = RecordProvider();
      await provider.loadRecords();
      expect(provider.records.single.remark, 'old');
      expect(supportDirectory.listSync(), isEmpty);

      final gnss = positionedGnss();
      expect(provider.record(gnss)!.index, 8);
      await waitForLines(2);
      await Future.delayed(const Duration(milliseconds: 50));

      final reopened = RecordProvider();
      await reopened.loadRecords();
      expect(reopened.records.map((r) => r.index), [1, 8]);

      gnss.dispose();
      provider.dispose();
      reopened.dispose();
    });

    test('新目录不可用时继续使用旧目录中的记录', () async {
      await createOldRecords();
      recordsFile.parent.deleteSync(recursive: true);
      File(recordsFile.parent.path).createSync(); // 占用目录名，使创建目录失败

      final provider = RecordProvider();
      await provider.loadRecords();
      expect(provider.records.single.remark, 'old');
      expect(File('${supportDirectory.path}/records.ndjson').existsSync(), isTrue);
      provider.dispose();
    });
  });

  group('导出面板', () {
    Future<void> settle(WidgetTester tester) async {
      for (int i = 0; i < 15; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('GeoJSON 可通过系统分享导出', (tester) async {
      final gnss = GnssProvider();
      final records = RecordProvider();
      await tester.runAsync(() async {
        await records.loadRecords();
        gnss.processData(_gga);
        records.record(gnss, remark: 'A');
        await waitForLines(1);
      });
      tester.view.physicalSize = const Size(1080, 2400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: gnss),
          ChangeNotifierProvider.value(value: records),
        ],
        child: const MaterialApp(home: Scaffold(body: RecordPanel())),
      ));

      await tester.tap(find.text('导出 GeoJSON'));
      await settle(tester);
      await tester.tap(find.text('系统分享'));
      await settle(tester);
      expect(sharedContents.keys.single, endsWith('.geojson'));
      final shared = jsonDecode(utf8.decode(sharedContents.values.single));
      expect(shared['features'].single['properties']['remark'], 'A');

      await tester.pumpWidget(const SizedBox());
      gnss.dispose();
      records.dispose();
    });

    testWidgets('RTCM 录制文件可通过系统分享导出', (tester) async {
      final recorder = RtcmRecorderProvider();
      await tester.runAsync(() async {
        await recorder.start();
        recorder.addData(RtcmSource.ntrip, message1005);
        await recorder.stop();
      });
      final name = recorder.recordings.single.name;
      expect(recorder.recordings.single.path, '${recordsFile.parent.path}/$name');

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => DeviceProvider()),
          ChangeNotifierProvider(create: (_) => NtripProvider()),
          ChangeNotifierProvider.value(value: recorder),
        ],
        child: const MaterialApp(home: Scaffold(body: RtcmRecordPanel())),
      ));
      await settle(tester);

      await tester.ensureVisible(find.byTooltip('导出'));
      await tester.pump();
      await tester.tap(find.byTooltip('导出'));
      await settle(tester);
      expect(find.text('另存为'), findsOneWidget);
      await tester.tap(find.text('系统分享'));
      await settle(tester);
      expect(sharedContents, {name: message1005});
      expect(File(recorder.recordings.single.path).existsSync(), isTrue);

      await tester.pumpWidget(const SizedBox());
      recorder.dispose();
    });
  });
}
