import 'package:flutter_test/flutter_test.dart';
import 'package:frtk/rtcm.dart';

import 'rtcm_test_data.dart';

void main() {
  final frame1077 = buildFrame(1077, 1023);

  test('识别标准示例消息', () {
    final frames = RtcmFrameExtractor().add(message1005);
    expect(frames.single.bytes, message1005);
    expect(frames.single.messageType, 1005);
  });

  test('从混有 NMEA 的数据中提取消息，且与分块方式无关', () {
    final stream = [
      ...frame1077.sublist(500), // 从消息中间开始
      ...'\$GNGGA,,,*00\r\n'.codeUnits,
      ...message1005,
      ...frame1077,
      ...'\$GNRMC,,,*00\r\n'.codeUnits,
      ...message1005,
    ];
    for (final chunkSize in [1, 2, 7, 64, stream.length]) {
      final extractor = RtcmFrameExtractor();
      final frames = <RtcmFrame>[];
      for (int i = 0; i < stream.length; i += chunkSize) {
        final end = (i + chunkSize).clamp(0, stream.length);
        frames.addAll(extractor.add(stream.sublist(i, end)));
      }
      frames.addAll(extractor.finish());
      expect(frames.map((f) => f.messageType), [1005, 1077, 1005],
          reason: 'chunkSize=$chunkSize');
      expect(frames[1].bytes, frame1077);
    }
  });

  test('丢弃 CRC 错误的消息', () {
    final broken = [...message1005]..[10] ^= 1;
    final extractor = RtcmFrameExtractor();
    final frames = [
      ...extractor.add([...broken, ...message1005]),
      ...extractor.finish(),
    ];
    expect(frames.single.bytes, message1005);
  });

  test('结束时取出被疑似帧头挡住的消息，丢弃不完整的消息', () {
    final extractor = RtcmFrameExtractor();
    expect(extractor.add([0xD3, 0x03, 0xFF, ...message1005, ...frame1077.take(100)]), isEmpty);
    expect(extractor.finish().single.bytes, message1005);
  });
}
