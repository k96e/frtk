# FRTK

用于连接USB串口接收机进行GNSS/RTK定位的Flutter Android应用。

## Features

- 通过USB串口连接GNSS接收器
- 实时显示定位信息和状态
- 在地图上展示当前位置
- NMEA协议GGA GST解析
- 连接NTRIP服务获取差分数据 (进行RTK定位，需要接收机支持)
- 记录定位点并导出GeoJSON
- 录制NTRIP和接收机输出的原始RTCM消息到.rtcm文件
- 记录和录制文件可通过系统分享或另存为导出

## Requirements

- Flutter 3.4
- flutter_map
- usb_serial

## Build

```bash
flutter pub get

flutter build apk --release
```

## Screenshots
![Screenshot](img/screenshot.png)