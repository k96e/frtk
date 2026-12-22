import 'dart:typed_data';

/// RTCM 10403 标准文档中的 1005 示例消息
final Uint8List message1005 = Uint8List.fromList(const [
  0xD3, 0x00, 0x13, 0x3E, 0xD7, 0xD3, 0x02, 0x02, 0x98, 0x0E, 0xDE, 0xEF, 0x34, //
  0xB4, 0xBD, 0x62, 0xAC, 0x09, 0x41, 0x98, 0x6F, 0x33, 0x36, 0x0B, 0x98,
]);

/// 生成指定类型、数据长度的消息，数据中包含全部字节值
Uint8List buildFrame(int type, int length) {
  final body = [
    0xD3,
    length >> 8,
    length & 0xFF,
    type >> 4,
    (type & 0x0F) << 4,
    for (int i = 2; i < length; i++) i & 0xFF,
  ];
  int crc = 0;
  for (final byte in body) {
    crc ^= byte << 16;
    for (int bit = 0; bit < 8; bit++) {
      crc = (crc & 0x800000) != 0 ? ((crc << 1) ^ 0x1864CFB) : crc << 1;
    }
  }
  return Uint8List.fromList([...body, crc >> 16, (crc >> 8) & 0xFF, crc & 0xFF]);
}
