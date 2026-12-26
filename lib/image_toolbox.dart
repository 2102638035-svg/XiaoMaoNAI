import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// 原生图片工具箱核心引擎（纯 Dart + dart:ui，Android / Windows 双端离线运行）
class ImageToolbox {
  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  static Future<Uint8List> _encodeRgbaToPng(
      Uint8List rgba, int width, int height) async {
    final comp = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      (img) => comp.complete(img),
    );
    final img = await comp.future;
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (bd == null) throw Exception('PNG 编码失败');
    return bd.buffer.asUint8List();
  }

  /// 1) 压缩与隐私清理：通过纯净画布重绘，彻底去除 EXIF/tEXt/NovelAI 隐写元数据
  /// [maxSide] <= 0 时保持原分辨率，> 0 时等比缩放到最大边不超过 maxSide
  /// [asJpg] 为 true 时展平白底并编码为纯净 JPG，否则导出 PNG
  static Future<({Uint8List bytes, int width, int height})> compressAndStrip(
    Uint8List src, {
    int maxSide = 0,
    bool asJpg = false,
    int jpgQuality = 92,
  }) async {
    ui.Image? im;
    ui.Picture? pic;
    ui.Image? outImg;
    try {
      im = await _decode(src);
      final ow = im.width;
      final oh = im.height;
      int nw = ow;
      int nh = oh;
      if (maxSide > 0 && math.max(ow, oh) > maxSide) {
        final s = maxSide / math.max(ow, oh);
        nw = math.max(1, (ow * s).round());
        nh = math.max(1, (oh * s).round());
      }
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      if (asJpg) {
        canvas.drawRect(
          ui.Rect.fromLTWH(0, 0, nw.toDouble(), nh.toDouble()),
          ui.Paint()..color = const Color(0xFFFFFFFF),
        );
      }
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
      canvas.drawImageRect(
        im,
        ui.Rect.fromLTWH(0, 0, ow.toDouble(), oh.toDouble()),
        ui.Rect.fromLTWH(0, 0, nw.toDouble(), nh.toDouble()),
        paint,
      );
      pic = rec.endRecording();
      outImg = await pic.toImage(nw, nh);

      if (asJpg) {
        final bd = await outImg.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) throw Exception('图片导出失败');
        final raw = Uint8List.fromList(bd.buffer.asUint8List());
        final transfer = TransferableTypedData.fromList([raw]);
        final q = jpgQuality.clamp(60, 100);
        final jpgBytes = await Isolate.run(() {
          final rgba = transfer.materialize().asUint8List();
          final decoded = img.Image.fromBytes(
            width: nw,
            height: nh,
            bytes: rgba.buffer,
            bytesOffset: rgba.offsetInBytes,
            numChannels: 4,
          );
          return Uint8List.fromList(
            img.encodeJpg(decoded, quality: q, chroma: img.JpegChroma.yuv420),
          );
        });
        return (bytes: jpgBytes, width: nw, height: nh);
      }

      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('图片导出失败');
      return (bytes: bd.buffer.asUint8List(), width: nw, height: nh);
    } finally {
      outImg?.dispose();
      pic?.dispose();
      im?.dispose();
    }
  }

  /// 2) Gilbert2D 像素级图片混淆（加密 / 还原），与网页版工具箱小番茄算法 100% 互通
  static Future<Uint8List> gilbertScramble(
    Uint8List src, {
    required bool decrypt,
  }) async {
    final im = await _decode(src);
    final w = im.width;
    final h = im.height;
    final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    im.dispose();
    if (bd == null) throw Exception('无法读取图片像素');
    final rgba = Uint8List.fromList(bd.buffer.asUint8List());

    final outRgba = await Isolate.run(
      () => _gilbertTransformRgba(rgba, w, h, decrypt),
    );
    return _encodeRgbaToPng(outRgba, w, h);
  }

  static Uint8List _gilbertTransformRgba(
      Uint8List rgba, int width, int height, bool decrypt) {
    final n = width * height;
    final src32 = Uint32List.view(rgba.buffer, rgba.offsetInBytes, n);
    final dst32 = Uint32List(n);
    final order = _gilbertOrder(width, height);
    final offset = (((math.sqrt(5) - 1) / 2) * n).round();

    if (!decrypt) {
      for (int i = 0; i < n; i++) {
        dst32[order[(i + offset) % n]] = src32[order[i]];
      }
    } else {
      for (int i = 0; i < n; i++) {
        dst32[order[i]] = src32[order[(i + offset) % n]];
      }
    }
    return Uint8List.view(dst32.buffer);
  }

  static Uint32List _gilbertOrder(int width, int height) {
    final order = Uint32List(width * height);
    int cursor = 0;

    void visit(int x, int y, int ax, int ay, int bx, int by) {
      final w = (ax + ay).abs();
      final h = (bx + by).abs();
      final dax = ax == 0 ? 0 : (ax > 0 ? 1 : -1);
      final day = ay == 0 ? 0 : (ay > 0 ? 1 : -1);
      final dbx = bx == 0 ? 0 : (bx > 0 ? 1 : -1);
      final dby = by == 0 ? 0 : (by > 0 ? 1 : -1);

      if (h == 1 || w == 1) {
        final dx = h == 1 ? dax : dbx;
        final dy = h == 1 ? day : dby;
        final steps = w > h ? w : h;
        for (int i = 0; i < steps; i++) {
          order[cursor++] = y * width + x;
          x += dx;
          y += dy;
        }
        return;
      }

      int ax2 = ax ~/ 2;
      int ay2 = ay ~/ 2;
      int bx2 = bx ~/ 2;
      int by2 = by ~/ 2;
      if (2 * w > 3 * h) {
        if ((((ax2 + ay2).abs()) & 1) == 1 && w > 2) {
          ax2 += dax;
          ay2 += day;
        }
        visit(x, y, ax2, ay2, bx, by);
        visit(x + ax2, y + ay2, ax - ax2, ay - ay2, bx, by);
      } else {
        if ((((bx2 + by2).abs()) & 1) == 1 && h > 2) {
          bx2 += dbx;
          by2 += dby;
        }
        visit(x, y, bx2, by2, ax2, ay2);
        visit(x + bx2, y + by2, ax, ay, bx - bx2, by - by2);
        visit(
          x + ax - dax + bx2 - dbx,
          y + ay - day + by2 - dby,
          -bx2,
          -by2,
          ax2 - ax,
          ay2 - ay,
        );
      }
    }

    if (width >= height) {
      visit(0, 0, width, 0, 0, height);
    } else {
      visit(0, 0, 0, height, width, 0);
    }
    return order;
  }

  /// 3) PNG 伪装：将秘密图片无损封装到封面 PNG 的 IEND 之后（附带 XMPK 魔数签名）
  static const List<int> _magic = [0x58, 0x4D, 0x50, 0x4B]; // 'XMPK'

  static Future<Uint8List> disguisePng(
      Uint8List coverBytes, Uint8List secretBytes) async {
    // 确保封面是标准纯净 PNG
    final cleanCover = (await compressAndStrip(coverBytes, maxSide: 1024)).bytes;
    final len = secretBytes.length;
    final hdr = ByteData(8);
    for (int i = 0; i < 4; i++) {
      hdr.setUint8(i, _magic[i]);
    }
    hdr.setUint32(4, len, Endian.big);

    final out = BytesBuilder(copy: false)
      ..add(cleanCover)
      ..add(hdr.buffer.asUint8List())
      ..add(secretBytes);
    return out.toBytes();
  }

  /// PNG 伪装还原：优先按 XMPK 魔数提取，兼容提取任意 PNG IEND 尾部隐藏的 PNG/JPEG
  static Uint8List? extractDisguisedPng(Uint8List bytes) {
    if (bytes.length < 32) return null;
    // 查找标准 PNG IEND 块结束位置（49 45 4E 44 AE 42 60 82）
    const iend = [0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82];
    int iendEnd = -1;
    for (int i = 8; i <= bytes.length - 8; i++) {
      bool ok = true;
      for (int j = 0; j < 8; j++) {
        if (bytes[i + j] != iend[j]) {
          ok = false;
          break;
        }
      }
      if (ok) {
        iendEnd = i + 8;
        break;
      }
    }
    if (iendEnd < 0 || iendEnd >= bytes.length) return null;

    // 1) 检查 XMPK 魔数
    if (iendEnd + 8 <= bytes.length &&
        bytes[iendEnd] == _magic[0] &&
        bytes[iendEnd + 1] == _magic[1] &&
        bytes[iendEnd + 2] == _magic[2] &&
        bytes[iendEnd + 3] == _magic[3]) {
      final bd = ByteData.sublistView(bytes, iendEnd + 4, iendEnd + 8);
      final len = bd.getUint32(0, Endian.big);
      if (len > 0 && iendEnd + 8 + len <= bytes.length) {
        return Uint8List.fromList(
            bytes.sublist(iendEnd + 8, iendEnd + 8 + len));
      }
    }

    // 2) 兼容普通图种：IEND 之后直接跟着另一张 PNG 或 JPEG
    final tail = bytes.sublist(iendEnd);
    if (tail.length > 16) {
      final isPng = tail[0] == 0x89 && tail[1] == 0x50 && tail[2] == 0x4E && tail[3] == 0x47;
      final isJpg = tail[0] == 0xFF && tail[1] == 0xD8 && tail[2] == 0xFF;
      if (isPng || isJpg) return Uint8List.fromList(tail);
    }
    return null;
  }

  /// 4) 漫画气泡嵌字：原生 Canvas 绘制文字/漫画气泡并导出高清 PNG
  static Future<Uint8List> renderComicCaption(
    Uint8List src, {
    required String text,
    required double relX,
    required double relY,
    required double fontScale,
    required bool bubble,
    required bool vertical,
  }) async {
    final im = await _decode(src);
    final w = im.width.toDouble();
    final h = im.height.toDouble();

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.drawImage(im, ui.Offset.zero, ui.Paint());
    im.dispose();

    final cleanText = text.trim();
    if (cleanText.isNotEmpty) {
      final display = vertical
          ? cleanText.split('\n').map((line) => line.split('').join('\n')).join('\n')
          : cleanText;
      final fontSize = (math.min(w, h) * 0.048 * fontScale).clamp(14.0, 140.0);
      final tp = TextPainter(
        text: TextSpan(
          text: display,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: bubble ? const Color(0xFF141418) : const Color(0xFFFFFFFF),
            height: 1.25,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w * 0.78);

      final cx = (relX.clamp(0.05, 0.95)) * w;
      final cy = (relY.clamp(0.05, 0.95)) * h;
      final padX = fontSize * 0.7;
      final padY = fontSize * 0.55;
      final rect = ui.Rect.fromCenter(
        center: ui.Offset(cx, cy),
        width: tp.width + padX * 2,
        height: tp.height + padY * 2,
      );

      if (bubble) {
        final rr = ui.RRect.fromRectAndRadius(
          rect,
          ui.Radius.elliptical(rect.width * 0.36, rect.height * 0.42),
        );
        canvas.drawRRect(
          rr,
          ui.Paint()..color = const Color(0xF5FFFFFF),
        );
        canvas.drawRRect(
          rr,
          ui.Paint()
            ..color = const Color(0xFF18181F)
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = math.max(2.5, fontSize * 0.08),
        );
      } else {
        // 无气泡时绘制深色描边阴影保证清晰可读
        final strokeTp = TextPainter(
          text: TextSpan(
            text: display,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              height: 1.25,
              foreground: ui.Paint()
                ..style = ui.PaintingStyle.stroke
                ..strokeWidth = math.max(3.0, fontSize * 0.14)
                ..color = const Color(0xE0000000),
            ),
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: w * 0.78);
        strokeTp.paint(
            canvas, ui.Offset(cx - strokeTp.width / 2, cy - strokeTp.height / 2));
      }

      tp.paint(canvas, ui.Offset(cx - tp.width / 2, cy - tp.height / 2));
    }

    final pic = rec.endRecording();
    final outImg = await pic.toImage(w.round(), h.round());
    pic.dispose();
    final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
    outImg.dispose();
    if (bd == null) throw Exception('嵌字导出失败');
    return bd.buffer.asUint8List();
  }
}
