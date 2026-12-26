import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:xiaomao_nai/utils/nuclear_strip.dart';

void main() {
  test('NuclearStrip 6-stage JPG & PNG + Fail-Closed verification', () async {
    // 构造一张 128x128 RGBA 含 Alpha 的测试图
    final src = img.Image(width: 128, height: 128, numChannels: 4);
    for (int y = 0; y < 128; y++) {
      for (int x = 0; x < 128; x++) {
        src.setPixelRgba(x, y, (x * 2) & 255, (y * 2) & 255, 180, 200);
      }
    }
    final srcPng = Uint8List.fromList(img.encodePng(src));

    final outJpg = await NuclearStrip.clean(srcPng, format: StripFormat.jpg);
    final outPng = await NuclearStrip.clean(srcPng, format: StripFormat.png);

    expect(outJpg.length, greaterThan(100));
    expect(outPng.length, greaterThan(100));

    await File(r'E:\小星星的文件夹\绘图站App\out\test_ns_out.jpg').writeAsBytes(outJpg);
    await File(r'E:\小星星的文件夹\绘图站App\out\test_ns_out.png').writeAsBytes(outPng);

    // Fail-Closed 测试：喂损坏字节必须抛异常绝不放行
    bool threw = false;
    try {
      await NuclearStrip.clean(Uint8List.fromList([1, 2, 3, 4, 5]));
    } catch (_) {
      threw = true;
    }
    expect(threw, isTrue);
  });
}
