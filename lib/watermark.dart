import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import 'store.dart';

/// 用户自带水印
///
/// 图存在 App 私有目录，Path：<外部目录>/watermark/watermark.png
/// 打开开关后，出图保存到相册前会在本地合成上去。
/// **用站内数字预设时服务端已经打了我们的水印，这里会自动让位**（我们的优先）。
class Watermark {
  static const int posBR = 0;
  static const int posBL = 1;
  static const int posTR = 2;
  static const int posTL = 3;
  static const int posCenter = 4;

  static bool get enabled => Store.wmCustomOn;
  static double get opacity => Store.wmCustomOpacity;
  static double get scale => Store.wmCustomScale;
  static int get position => Store.wmCustomPos;

  static Future<Directory> _dir() async {
    final base = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/watermark');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _file() async {
    final d = await _dir();
    return File('${d.path}/watermark.png');
  }

  /// 存一张新的水印图（会覆盖旧的）
  static Future<void> saveImage(Uint8List bytes) async {
    final f = await _file();
    await f.writeAsBytes(bytes, flush: true);
  }

  /// 读出当前水印图；没有就返回 null
  static Future<Uint8List?> loadImage() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasImage() async => (await loadImage()) != null;

  static Future<void> clearImage() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
      await Store.setWmCustomOn(false);
    } catch (_) {}
  }

  /// 把水印合到图片上，返回 PNG 字节
  static Future<Uint8List?> apply(Uint8List baseBytes) async {
    final wmBytes = await loadImage();
    if (wmBytes == null) return null;

    final base = await _decode(baseBytes);
    final wm = await _decode(wmBytes);
    if (base == null || wm == null) return null;

    final bw = base.width.toDouble();
    final bh = base.height.toDouble();

    // 水印宽度 = 底图短边 × 比例
    final targetW = (bw < bh ? bw : bh) * scale.clamp(0.05, 0.9);
    final wh = wm.height.toDouble();
    final ww = wm.width.toDouble();
    final targetH = targetW * wh / ww;

    const m = 0.028; // 边距（相对短边）
    final margin = (bw < bh ? bw : bh) * m;
    double left, top;
    switch (position) {
      case posBL:
        left = margin;
        top = bh - targetH - margin;
        break;
      case posTR:
        left = bw - targetW - margin;
        top = margin;
        break;
      case posTL:
        left = margin;
        top = margin;
        break;
      case posCenter:
        left = (bw - targetW) / 2;
        top = (bh - targetH) / 2;
        break;
      default:
        left = bw - targetW - margin;
        top = bh - targetH - margin;
    }

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.drawImage(base, ui.Offset.zero, ui.Paint());
    canvas.drawImageRect(
      wm,
      ui.Rect.fromLTWH(0, 0, ww, wh),
      ui.Rect.fromLTWH(left, top, targetW, targetH),
      ui.Paint()
        ..color = ui.Color.fromRGBO(255, 255, 255, opacity.clamp(0.05, 1.0))
        ..filterQuality = ui.FilterQuality.high,
    );
    final pic = rec.endRecording();
    final out = await pic.toImage(base.width, base.height);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    base.dispose();
    wm.dispose();
    return data?.buffer.asUint8List();
  }

  static Future<ui.Image?> _decode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final f = await codec.getNextFrame();
      return f.image;
    } catch (_) {
      return null;
    }
  }

  /// 这次要不要合成用户水印
  ///
  /// 规则：站内数字预设 → 服务端已盖我们的水印（最高优先级）→ 用户水印让位
  static bool shouldApply({required String preset}) {
    if (!enabled) return false;
    if (preset.trim().isNotEmpty) return false;
    return true;
  }
}