import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frtk/main.dart';
import 'package:frtk/providers/device_provider.dart';
import 'package:frtk/providers/gnss_provider.dart';
import 'package:frtk/providers/log_provider.dart';
import 'package:frtk/providers/ntrip_provider.dart';
import 'package:frtk/providers/record_provider.dart';
import 'package:frtk/providers/rtcm_recorder_provider.dart';
import 'package:frtk/widgets/rtcm_record_panel.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'rtcm_test_data.dart';

const _codec = StandardMethodCodec();

/// 模拟一个已插入的 USB 串口设备
void _mockUsbDevice(TestDefaultBinaryMessenger messenger) {
  messenger.setMockMethodCallHandler(const MethodChannel('usb_serial'), (call) async {
    return switch (call.method) {
      'listDevices' => [
          {
            'deviceName': 'usb0',
            'vid': 1,
            'pid': 2,
            'productName': 'Receiver',
            'manufacturerName': 'Test',
            'deviceId': 3,
            'serialNumber': '0',
            'interfaceCount': 1,
          }
        ],
      'create' => 'usb_serial/port',
      _ => null,
    };
  });
  messenger.setMockMethodCallHandler(
      const MethodChannel('usb_serial/port'), (call) async => true);
  messenger.setMockMethodCallHandler(
      const MethodChannel('usb_serial/port/stream'), (call) async => null);
}

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('frtk_rtcm_test');
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => directory.deleteSync(recursive: true));

  List<File> recordedFiles() => directory.listSync().cast<File>();

  testWidgets('在录制页面分别录制 NTRIP 和接收机的 RTCM 消息', (tester) async {
    _mockUsbDevice(tester.binding.defaultBinaryMessenger);
    final frame1077 = buildFrame(1077, 600);

    Future<void> settle() async {
      // 每次真实 IO 完成后都需要 pump 才会继续执行后续代码
      for (int i = 0; i < 15; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
        await tester.pumpAndSettle();
      }
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DeviceProvider()),
        ChangeNotifierProvider(create: (_) => GnssProvider()),
        ChangeNotifierProvider(create: (_) => NtripProvider()),
        ChangeNotifierProvider(create: (_) => LogProvider()),
        ChangeNotifierProvider(create: (_) => RecordProvider()),
        ChangeNotifierProvider(
          create: (_) => RtcmRecorderProvider(resolveDirectory: () async => directory),
        ),
      ],
      child: const MyApp(),
    ));
    await settle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RTCM 录制'));
    await settle();
    expect(find.text('暂无录制文件'), findsOneWidget);

    await tester.tap(find.text('开始录制'));
    await settle();
    expect(find.text('停止录制'), findsOneWidget);
    expect(recordedFiles(), isEmpty, reason: '没有数据时不创建文件');

    final context = tester.element(find.text('停止录制'));
    final device = context.read<DeviceProvider>();
    final ntrip = context.read<NtripProvider>();

    late ServerSocket caster;
    late Socket client;
    await tester.runAsync(() async {
      await device.connectTo(device.availableDevices.single);

      caster = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      caster.listen((socket) {
        client = socket;
        socket.listen((_) {});
        // 首个 RTCM 消息与响应头在同一个包中
        socket.add([...'ICY 200 OK\r\n\r\n'.codeUnits, ...message1005]);
      });
      ntrip.updateConfig(host: '127.0.0.1', port: '${caster.port}', mountPoint: 'TEST');
      expect(await ntrip.connect(onDataReceived: (_) {}), isTrue);
    });
    await settle();
    await tester.runAsync(() async {
      client.add(frame1077);
      await client.flush();
    });

    // 接收机输出 NMEA 与 RTCM 混合的数据
    final serial = Uint8List.fromList([
      ...'\$GNGGA,,,*00\r\n'.codeUnits,
      ...frame1077,
      ...'\$GNRMC,,,*00\r\n'.codeUnits,
    ]);
    for (final chunk in [serial.sublist(0, 300), serial.sublist(300)]) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'usb_serial/port/stream',
        _codec.encodeSuccessEnvelope(chunk),
        (_) {},
      );
    }
    await settle();
    expect(find.text('1005 × 1'), findsOneWidget);
    expect(find.text('1077 × 1'), findsNWidgets(2));

    await tester.tap(find.text('停止录制'));
    await settle();
    final files = {
      for (final file in recordedFiles()) file.path.split('_').last: file.readAsBytesSync(),
    };
    expect(files.keys, unorderedEquals(['NTRIP.rtcm', 'DEVICE.rtcm']));
    expect(files['NTRIP.rtcm'], [...message1005, ...frame1077]);
    expect(files['DEVICE.rtcm'], frame1077);

    // 停止后收到的数据不再写入
    await tester.runAsync(() async {
      client.add(message1005);
      await client.flush();
    });
    await settle();
    expect(recordedFiles().map((f) => f.lengthSync()).toSet(),
        {frame1077.length, frame1077.length + message1005.length});

    await tester.ensureVisible(find.byIcon(Icons.delete_outline).first);
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await settle();
    expect(recordedFiles(), hasLength(1));

    await tester.runAsync(() async {
      ntrip.disconnect();
      await caster.close();
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('可选择录制来源，录制时锁定，未选择时不能开始', (tester) async {
    final recorder = RtcmRecorderProvider(resolveDirectory: () async => directory);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DeviceProvider()),
        ChangeNotifierProvider(create: (_) => NtripProvider()),
        ChangeNotifierProvider.value(value: recorder),
      ],
      child: const MaterialApp(home: Scaffold(body: RtcmRecordPanel())),
    ));
    Finder checkbox(RtcmSource source) =>
        find.widgetWithText(CheckboxListTile, source.label);
    ElevatedButton button() =>
        tester.widget(find.byWidgetPredicate((widget) => widget is ElevatedButton));

    expect(recorder.selectedSources, RtcmSource.values.toSet());
    await tester.tap(checkbox(RtcmSource.ntrip));
    await tester.tap(checkbox(RtcmSource.device));
    await tester.pumpAndSettle();
    expect(find.text('请至少选择一个录制来源'), findsOneWidget);
    expect(button().onPressed, isNull);

    await tester.tap(checkbox(RtcmSource.device));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);

    await tester.runAsync(recorder.start);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(checkbox(RtcmSource.ntrip)).onChanged, isNull);

    recorder.addData(RtcmSource.ntrip, message1005);
    recorder.addData(RtcmSource.device, message1005);
    await tester.runAsync(recorder.stop);
    expect(recordedFiles().single.path, endsWith('_DEVICE.rtcm'));
    expect(recordedFiles().single.readAsBytesSync(), message1005);

    // 重新打开应用后恢复上次的选择
    final restored = RtcmRecorderProvider();
    await restored.loadSettings();
    expect(restored.selectedSources, {RtcmSource.device});

    await tester.pumpWidget(const SizedBox());
    restored.dispose();
    recorder.dispose();
  });

  test('无法创建目录时报告错误且不进入录制状态', () async {
    final recorder = RtcmRecorderProvider(
      resolveDirectory: () async => throw const FileSystemException('denied'),
    );
    await recorder.start();
    expect(recorder.isRecording, isFalse);
    expect(recorder.error, contains('denied'));
    recorder.dispose();
  });

  test('写入失败时停止录制并报告错误', () async {
    final target = Directory('${directory.path}/sub');
    final recorder = RtcmRecorderProvider(resolveDirectory: () async => target);
    await recorder.start();
    target.deleteSync();
    recorder.addData(RtcmSource.ntrip, message1005);
    expect(recorder.isRecording, isFalse);
    expect(recorder.error, contains('写入失败'));
    await recorder.refreshRecordings();
    recorder.dispose();
  });
}
