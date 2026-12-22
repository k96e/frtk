import 'dart:typed_data';

/// 一条完整的 RTCM3 消息，[bytes] 为包含帧头和 CRC 的原始数据
class RtcmFrame {
  final Uint8List bytes;

  RtcmFrame(this.bytes);

  /// 消息类型号，空消息（长度不足 2 字节）返回 null
  int? get messageType =>
      bytes.length >= 8 ? (bytes[3] << 4) | (bytes[4] >> 4) : null;
}

/// 从任意字节流（可混有 NMEA 等其他数据）中提取通过 CRC 校验的 RTCM3 消息
///
/// 帧结构: 0xD3 | 6bit 保留 + 10bit 长度 | 数据 | CRC-24Q (3 字节)
class RtcmFrameExtractor {
  static const int _preamble = 0xD3;
  static const int _overhead = 6;

  Uint8List _pending = Uint8List(0);

  /// 输入新数据，返回其中已完整的消息，不完整的尾部留待下次处理
  List<RtcmFrame> add(List<int> data) => _extract(data, isEnd: false);

  /// 数据流结束，取出因等待疑似帧而滞留在缓冲区中的完整消息
  List<RtcmFrame> finish() => _extract(const [], isEnd: true);

  List<RtcmFrame> _extract(List<int> data, {required bool isEnd}) {
    final buffer = (BytesBuilder(copy: false)
          ..add(_pending)
          ..add(data))
        .takeBytes();
    final frames = <RtcmFrame>[];

    int pos = 0;
    while (pos < buffer.length) {
      if (buffer[pos] != _preamble) {
        pos++;
        continue;
      }

      final available = buffer.length - pos;
      final frameLength = available >= 3
          ? (((buffer[pos + 1] & 0x03) << 8) | buffer[pos + 2]) + _overhead
          : _overhead;
      if (available < frameLength) {
        if (!isEnd) break;
        pos++;
        continue;
      }

      final end = pos + frameLength;
      // 含 CRC 字段一起计算时，正确的帧结果为 0
      if (_crc24q(buffer, pos, end) == 0) {
        frames.add(RtcmFrame(buffer.sublist(pos, end)));
        pos = end;
      } else {
        pos++;
      }
    }

    _pending = buffer.sublist(pos);
    return frames;
  }

  static final Uint32List _crcTable = _buildCrcTable();

  static Uint32List _buildCrcTable() {
    final table = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      int crc = i << 16;
      for (int bit = 0; bit < 8; bit++) {
        crc <<= 1;
        if (crc & 0x1000000 != 0) crc ^= 0x1864CFB;
      }
      table[i] = crc;
    }
    return table;
  }

  static int _crc24q(Uint8List data, int start, int end) {
    int crc = 0;
    for (int i = start; i < end; i++) {
      crc = ((crc << 8) & 0xFFFFFF) ^ _crcTable[(crc >> 16) ^ data[i]];
    }
    return crc;
  }
}
