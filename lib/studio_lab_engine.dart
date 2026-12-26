import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 调色参数
class LabTuneParams {
  final double brightness; // 60..150, default 100
  final double contrast; // 60..160, default 100
  final double saturation; // 0..180, default 100
  final double warmth; // -40..60, default 0
  final double vignette; // 0..100, default 0

  const LabTuneParams({
    this.brightness = 100,
    this.contrast = 100,
    this.saturation = 100,
    this.warmth = 0,
    this.vignette = 0,
  });

  bool get isIdentity =>
      (brightness - 100).abs() < 0.5 &&
      (contrast - 100).abs() < 0.5 &&
      (saturation - 100).abs() < 0.5 &&
      warmth.abs() < 0.5 &&
      vignette < 0.5;
}

/// 打码操作记录（支持自由涂抹和矩形拉框，归一化坐标 0..1）
class LabCensorStroke {
  final String shape; // 'brush' | 'rect'
  final String mode; // 'mosaic' | 'blur' | 'black' | 'light'
  final double brushRatio; // 相对短边的笔刷半径比例
  final int grain; // 6..36
  final List<Offset> points; // 归一化坐标 0..1

  const LabCensorStroke({
    required this.shape,
    required this.mode,
    required this.brushRatio,
    required this.grain,
    required this.points,
  });
}

/// 专属水印配置
class LabWatermarkConfig {
  final String type; // 'seal' | 'text' | 'img'
  final String text;
  final String pos; // 'br' | 'bl' | 'tr' | 'tl' | 'center' | 'tile'
  final double opacity; // 10..100
  final double size; // 40..220
  final double margin; // 1..15
  final Uint8List? logoBytes;
  final String logoName;

  const LabWatermarkConfig({
    this.type = 'seal',
    this.text = 'XiaoMaoNAI',
    this.pos = 'br',
    this.opacity = 78,
    this.size = 100,
    this.margin = 4,
    this.logoBytes,
    this.logoName = '',
  });

  LabWatermarkConfig copyWith({
    String? type,
    String? text,
    String? pos,
    double? opacity,
    double? size,
    double? margin,
    Uint8List? logoBytes,
    String? logoName,
  }) =>
      LabWatermarkConfig(
        type: type ?? this.type,
        text: text ?? this.text,
        pos: pos ?? this.pos,
        opacity: opacity ?? this.opacity,
        size: size ?? this.size,
        margin: margin ?? this.margin,
        logoBytes: logoBytes ?? this.logoBytes,
        logoName: logoName ?? this.logoName,
      );
}

/// 小猫后期工作台原生图像处理引擎（耗算力任务全部在 Isolate 后台执行，零卡顿 UI）
class StudioLabEngine {
  /// 读取宽高
  static Future<({int width, int height})?> probeSize(Uint8List bytes) {
    return Isolate.run(() {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      return (width: decoded.width, height: decoded.height);
    });
  }

  /// 1. 画面调色增强（曝光 / 对比度 / 饱和度 / 冷暖 / 电影暗角）
  static Future<Uint8List> adjustColor(
    Uint8List srcBytes,
    LabTuneParams tune,
  ) {
    final b = tune.brightness / 100.0;
    final c = tune.contrast / 100.0;
    final s = tune.saturation / 100.0;
    final w = tune.warmth;
    final v = tune.vignette / 100.0;
    return Isolate.run(() {
      final im = img.decodeImage(srcBytes);
      if (im == null) throw Exception('无法解码图片');
      final work = im.convert(numChannels: 4);
      final width = work.width;
      final height = work.height;
      final cx = width * 0.5;
      final cy = height * 0.5;
      final maxR = math.sqrt(cx * cx + cy * cy);

      for (int y = 0; y < height; y++) {
        final dy = y - cy;
        for (int x = 0; x < width; x++) {
          final p = work.getPixel(x, y);
          double r = p.r.toDouble() * b;
          double g = p.g.toDouble() * b;
          double bl = p.b.toDouble() * b;

          // 对比度
          r = (r - 128.0) * c + 128.0;
          g = (g - 128.0) * c + 128.0;
          bl = (bl - 128.0) * c + 128.0;

          // 饱和度
          final luma = 0.299 * r + 0.587 * g + 0.114 * bl;
          r = luma + (r - luma) * s;
          g = luma + (g - luma) * s;
          bl = luma + (bl - luma) * s;

          // 冷暖色调
          if (w != 0) {
            r += w * 0.65;
            g += w * 0.18;
            bl -= w * 0.55;
          }

          // 电影感暗角
          if (v > 0.01) {
            final dx = x - cx;
            final dist = math.sqrt(dx * dx + dy * dy) / maxR;
            final edge = ((dist - 0.35) / 0.65).clamp(0.0, 1.0);
            final att = 1.0 - edge * edge * v * 0.72;
            r *= att;
            g *= att;
            bl *= att;
          }

          p
            ..r = r.clamp(0, 255).round()
            ..g = g.clamp(0, 255).round()
            ..b = bl.clamp(0, 255).round()
            ..a = 255;
        }
      }
      return Uint8List.fromList(img.encodePng(work));
    });
  }

  /// 2. 一键居中比例裁切
  static Future<Uint8List> cropRatio(Uint8List srcBytes, int rw, int rh) {
    return Isolate.run(() {
      final im = img.decodeImage(srcBytes);
      if (im == null) throw Exception('无法解码图片');
      final sw = im.width;
      final sh = im.height;
      int tw = sw;
      int th = (sw * rh / rw).round();
      if (th > sh) {
        th = sh;
        tw = (sh * rw / rh).round();
      }
      final sx = ((sw - tw) / 2).round();
      final sy = ((sh - th) / 2).round();
      final cropped = img.copyCrop(im, x: sx, y: sy, width: tw, height: th);
      return Uint8List.fromList(img.encodePng(cropped));
    });
  }

  /// 3. 旋转与镜像翻转（rotL / rotR / flipH / flipV）
  static Future<Uint8List> transform(Uint8List srcBytes, String op) {
    return Isolate.run(() {
      final im = img.decodeImage(srcBytes);
      if (im == null) throw Exception('无法解码图片');
      img.Image out;
      switch (op) {
        case 'rotL':
          out = img.copyRotate(im, angle: -90);
          break;
        case 'rotR':
          out = img.copyRotate(im, angle: 90);
          break;
        case 'flipH':
          out = img.flipHorizontal(im);
          break;
        case 'flipV':
          out = img.flipVertical(im);
          break;
        default:
          out = im;
      }
      return Uint8List.fromList(img.encodePng(out));
    });
  }

  /// 4. 本地二次元极速超分（2x / 4x 三次插值 + 方向边缘锐化重构）
  static Future<Uint8List> upscale(
    Uint8List srcBytes, {
    int scale = 2,
    double sharpPct = 45,
  }) {
    return Isolate.run(() {
      final im = img.decodeImage(srcBytes);
      if (im == null) throw Exception('无法解码图片');
      final targetW = im.width * scale;
      final targetH = im.height * scale;
      if (targetW > 8192 || targetH > 8192) {
        throw Exception('目标分辨率超过 8192px，请先选 2× 或裁切');
      }
      img.Image up = img.copyResize(
        im,
        width: targetW,
        height: targetH,
        interpolation: img.Interpolation.cubic,
      );
      if (sharpPct > 1) {
        final work = up.convert(numChannels: 4);
        final orig = work.clone();
        final amt = (sharpPct / 100.0) * 1.1;
        final w = work.width;
        final h = work.height;
        for (int y = 1; y < h - 1; y++) {
          for (int x = 1; x < w - 1; x++) {
            final c = orig.getPixel(x, y);
            final l = orig.getPixel(x - 1, y);
            final r = orig.getPixel(x + 1, y);
            final u = orig.getPixel(x, y - 1);
            final d = orig.getPixel(x, y + 1);
            final dst = work.getPixel(x, y);

            double nr = c.r.toDouble();
            double ng = c.g.toDouble();
            double nb = c.b.toDouble();
            final dr = nr - (l.r + r.r + u.r + d.r) * 0.25;
            final dg = ng - (l.g + r.g + u.g + d.g) * 0.25;
            final db = nb - (l.b + r.b + u.b + d.b) * 0.25;
            if (dr.abs() > 2) nr += dr * amt;
            if (dg.abs() > 2) ng += dg * amt;
            if (db.abs() > 2) nb += db * amt;
            dst
              ..r = nr.clamp(0, 255).round()
              ..g = ng.clamp(0, 255).round()
              ..b = nb.clamp(0, 255).round()
              ..a = 255;
          }
        }
        up = work;
      }
      return Uint8List.fromList(img.encodePng(up));
    });
  }

  /// 5. 手动打码渲染（支持自由涂抹与矩形拉框，4 种材质：马赛克 / 高斯模糊 / 纯黑 / 圣光）
  static Future<Uint8List> applyCensor(
    Uint8List srcBytes,
    List<LabCensorStroke> strokes,
  ) {
    final rawStrokes = strokes
        .map((s) => (
              shape: s.shape,
              mode: s.mode,
              brushRatio: s.brushRatio,
              grain: s.grain,
              pts: s.points.map((p) => (p.dx, p.dy)).toList(),
            ))
        .toList();

    return Isolate.run(() {
      final im = img.decodeImage(srcBytes);
      if (im == null) throw Exception('无法解码图片');
      final work = im.convert(numChannels: 4);
      final w = work.width;
      final h = work.height;
      final minSide = math.min(w, h);

      for (final st in rawStrokes) {
        if (st.pts.isEmpty) continue;
        final blk = math.max(6, (st.grain * (w / 800.0)).round());

        if (st.shape == 'rect' && st.pts.length >= 2) {
          final p0 = st.pts.first;
          final p1 = st.pts.last;
          final x0 = (math.min(p0.$1, p1.$1) * w).floor().clamp(0, w - 1);
          final y0 = (math.min(p0.$2, p1.$2) * h).floor().clamp(0, h - 1);
          final x1 = (math.max(p0.$1, p1.$1) * w).ceil().clamp(0, w);
          final y1 = (math.max(p0.$2, p1.$2) * h).ceil().clamp(0, h);
          final rw = x1 - x0;
          final rh = y1 - y0;
          if (rw < 2 || rh < 2) continue;

          if (st.mode == 'black' || st.mode == 'light') {
            final isBlack = st.mode == 'black';
            for (int y = y0; y < y1; y++) {
              for (int x = x0; x < x1; x++) {
                final px = work.getPixel(x, y);
                if (isBlack) {
                  px
                    ..r = 0
                    ..g = 0
                    ..b = 0
                    ..a = 255;
                } else {
                  px
                    ..r = (px.r * 0.1 + 255 * 0.9).round()
                    ..g = (px.g * 0.1 + 255 * 0.9).round()
                    ..b = (px.b * 0.1 + 255 * 0.9).round()
                    ..a = 255;
                }
              }
            }
          } else if (st.mode == 'blur') {
            final sub = img.copyCrop(work, x: x0, y: y0, width: rw, height: rh);
            final blurred = img.gaussianBlur(sub, radius: math.max(4, st.grain ~/ 2));
            img.compositeImage(work, blurred, dstX: x0, dstY: y0);
          } else {
            for (int py = y0; py < y1; py += blk) {
              for (int px = x0; px < x1; px += blk) {
                final sp = work.getPixel(px, py);
                final sr = sp.r.toInt(), sg = sp.g.toInt(), sb = sp.b.toInt();
                final ey = math.min(py + blk, y1);
                final ex = math.min(px + blk, x1);
                for (int yy = py; yy < ey; yy++) {
                  for (int xx = px; xx < ex; xx++) {
                    work.getPixel(xx, yy)
                      ..r = sr
                      ..g = sg
                      ..b = sb
                      ..a = 255;
                  }
                }
              }
            }
          }
        } else {
          // 自由涂抹笔刷
          final rad = math.max(6.0, st.brushRatio * minSide);
          final radSq = rad * rad;
          img.Image? blurredAll;
          if (st.mode == 'blur') {
            blurredAll = img.gaussianBlur(
              work.clone(),
              radius: math.max(4, st.grain ~/ 2),
            );
          }
          for (final pt in st.pts) {
            final cx = pt.$1 * w;
            final cy = pt.$2 * h;
            final x0 = (cx - rad).floor().clamp(0, w - 1);
            final y0 = (cy - rad).floor().clamp(0, h - 1);
            final x1 = (cx + rad).ceil().clamp(0, w);
            final y1 = (cy + rad).ceil().clamp(0, h);

            if (st.mode == 'mosaic') {
              final sx = (x0 ~/ blk) * blk;
              final sy = (y0 ~/ blk) * blk;
              for (int py = sy; py < y1; py += blk) {
                for (int px = sx; px < x1; px += blk) {
                  final dx = px + blk * 0.5 - cx;
                  final dy = py + blk * 0.5 - cy;
                  if (dx * dx + dy * dy > radSq) continue;
                  final sp = work.getPixel(
                    px.clamp(0, w - 1),
                    py.clamp(0, h - 1),
                  );
                  final sr = sp.r.toInt(), sg = sp.g.toInt(), sb = sp.b.toInt();
                  final ey = math.min(py + blk, h);
                  final ex = math.min(px + blk, w);
                  for (int yy = math.max(0, py); yy < ey; yy++) {
                    for (int xx = math.max(0, px); xx < ex; xx++) {
                      work.getPixel(xx, yy)
                        ..r = sr
                        ..g = sg
                        ..b = sb
                        ..a = 255;
                    }
                  }
                }
              }
            } else {
              final isBlack = st.mode == 'black';
              for (int y = y0; y < y1; y++) {
                final dy = y - cy;
                for (int x = x0; x < x1; x++) {
                  final dx = x - cx;
                  if (dx * dx + dy * dy > radSq) continue;
                  final dst = work.getPixel(x, y);
                  if (st.mode == 'blur' && blurredAll != null) {
                    final bp = blurredAll.getPixel(x, y);
                    dst
                      ..r = bp.r
                      ..g = bp.g
                      ..b = bp.b
                      ..a = 255;
                  } else if (isBlack) {
                    dst
                      ..r = 0
                      ..g = 0
                      ..b = 0
                      ..a = 255;
                  } else {
                    dst
                      ..r = (dst.r * 0.12 + 255 * 0.88).round()
                      ..g = (dst.g * 0.12 + 255 * 0.88).round()
                      ..b = (dst.b * 0.12 + 255 * 0.88).round()
                      ..a = 255;
                  }
                }
              }
            }
          }
        }
      }
      return Uint8List.fromList(img.encodePng(work));
    });
  }

  /// 6. 专属水印渲染（朱砂红方印 / 文字署名 / 自定义图片 Logo / 全屏斜向平铺防盗）
  static Future<Uint8List> applyWatermark(
    Uint8List srcBytes,
    LabWatermarkConfig cfg,
  ) async {
    ui.Codec? codec;
    ui.Codec? lc;
    ui.Image? baseImg;
    ui.Image? logoImg;
    ui.Picture? picture;
    ui.Image? outImg;
    final textPainters = <TextPainter>[];

    try {
      codec = await ui.instantiateImageCodec(srcBytes);
      final frame = await codec.getNextFrame();
      baseImg = frame.image;
      final w = baseImg.width.toDouble();
      final h = baseImg.height.toDouble();
      final minSide = math.min(w, h);

      if (cfg.type == 'img' && cfg.logoBytes != null) {
        lc = await ui.instantiateImageCodec(cfg.logoBytes!);
        logoImg = (await lc.getNextFrame()).image;
      }

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));
      canvas.drawImage(baseImg, Offset.zero, Paint());

      final scale = (cfg.size / 100.0).clamp(0.3, 3.0);
      final alpha = (cfg.opacity / 100.0).clamp(0.05, 1.0);
      final pad = minSide * (cfg.margin / 100.0);

      double bw = 0, bh = 0;
      void Function(Canvas c)? drawUnit;

      if (cfg.type == 'img' && logoImg != null) {
        final im = logoImg;
        bw = math.max(24, minSide * 0.16 * scale);
        bh = math.max(16, bw * (im.height / math.max(1, im.width)));
        final imgPaint = Paint()
          ..filterQuality = FilterQuality.high
          ..color = Color.fromRGBO(255, 255, 255, alpha);
        final srcRect =
            Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble());
        final dstRect = Rect.fromCenter(center: Offset.zero, width: bw, height: bh);
        drawUnit = (c) {
          c.drawImageRect(im, srcRect, dstRect, imgPaint);
        };
      } else if (cfg.type == 'seal') {
        final chars = cfg.text.trim().isEmpty
            ? ['小', '猫', '绘', '图']
            : cfg.text.trim().runes.take(4).map(String.fromCharCode).toList();
        final box = math.max(44.0, minSide * 0.088 * scale);
        bw = box;
        bh = box;
        final rrect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: box, height: box),
          Radius.circular(math.max(4, box * 0.12)),
        );
        final fillPaint = Paint()
          ..color = const Color(0xFFB91C1C).withValues(alpha: 0.88 * alpha);
        final borderPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, box * 0.045)
          ..color = const Color(0xFFFEE2E2).withValues(alpha: 0.92 * alpha);
        final fs = chars.length <= 2 ? box * 0.36 : box * 0.33;
        final textStyle = TextStyle(
          color: const Color(0xFFFFF5F5).withValues(alpha: alpha),
          fontSize: fs,
          fontWeight: FontWeight.w700,
          height: 1.0,
        );
        final positions = chars.length == 1
            ? [Offset.zero]
            : chars.length == 2
                ? [Offset(0, -box * 0.2), Offset(0, box * 0.2)]
                : [
                    Offset(box * 0.21, -box * 0.21),
                    Offset(box * 0.21, box * 0.21),
                    Offset(-box * 0.21, -box * 0.21),
                    Offset(-box * 0.21, box * 0.21),
                  ];
        final sealPainters = <TextPainter>[];
        for (int i = 0; i < chars.length; i++) {
          final tp = TextPainter(
            text: TextSpan(text: chars[i], style: textStyle),
            textDirection: TextDirection.ltr,
          )..layout();
          sealPainters.add(tp);
          textPainters.add(tp);
        }
        drawUnit = (c) {
          c.drawRRect(rrect, fillPaint);
          c.drawRRect(rrect, borderPaint);
          for (int i = 0; i < sealPainters.length; i++) {
            final tp = sealPainters[i];
            tp.paint(
              c,
              Offset(positions[i].dx - tp.width / 2,
                  positions[i].dy - tp.height / 2),
            );
          }
        };
      } else {
        final txt = cfg.text.trim().isEmpty ? 'XiaoMaoNAI Studio' : cfg.text.trim();
        final fs = math.max(14.0, minSide * 0.036 * scale);
        final fillTp = TextPainter(
          text: TextSpan(
            text: txt,
            style: TextStyle(
              color: Colors.white.withValues(alpha: alpha),
              fontSize: fs,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final strokeTp = TextPainter(
          text: TextSpan(
            text: txt,
            style: TextStyle(
              fontSize: fs,
              fontWeight: FontWeight.w700,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = math.max(2.0, fs * 0.12)
                ..color = Colors.black.withValues(alpha: 0.65 * alpha),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainters.add(fillTp);
        textPainters.add(strokeTp);
        bw = fillTp.width + fs * 0.4;
        bh = fillTp.height * 1.25;
        final off = Offset(-fillTp.width / 2, -fillTp.height / 2);
        drawUnit = (c) {
          strokeTp.paint(c, off);
          fillTp.paint(c, off);
        };
      }

      if (cfg.pos == 'tile') {
        final stepX = math.max(bw + minSide * 0.14, 140.0);
        final stepY = math.max(bh + minSide * 0.14, 120.0);
        int row = 0;
        for (double y = -stepY; y < h + stepY; y += stepY) {
          final shift = (row.isOdd) ? stepX * 0.5 : 0.0;
          for (double x = -stepX; x < w + stepX; x += stepX) {
            canvas.save();
            canvas.translate(x + shift, y);
            canvas.rotate(-0.45);
            drawUnit(canvas);
            canvas.restore();
          }
          row++;
        }
      } else {
        double cx = w - pad - bw / 2;
        double cy = h - pad - bh / 2;
        if (cfg.pos == 'bl') {
          cx = pad + bw / 2;
          cy = h - pad - bh / 2;
        } else if (cfg.pos == 'tr') {
          cx = w - pad - bw / 2;
          cy = pad + bh / 2;
        } else if (cfg.pos == 'tl') {
          cx = pad + bw / 2;
          cy = pad + bh / 2;
        } else if (cfg.pos == 'center') {
          cx = w / 2;
          cy = h / 2;
        }
        canvas.save();
        canvas.translate(cx, cy);
        drawUnit(canvas);
        canvas.restore();
      }

      picture = recorder.endRecording();
      outImg = await picture.toImage(baseImg.width, baseImg.height);
      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('水印合成失败');
      return bd.buffer.asUint8List();
    } finally {
      for (final tp in textPainters) {
        tp.dispose();
      }
      outImg?.dispose();
      picture?.dispose();
      logoImg?.dispose();
      lc?.dispose();
      baseImg?.dispose();
      codec?.dispose();
    }
  }

  /// 7. 打包 ZIP（后台 Isolate 执行，不卡 UI）
  static Future<Uint8List> buildZip(
    List<({String name, Uint8List bytes})> entries,
  ) {
    return Isolate.run(() {
      final archive = Archive();
      for (final e in entries) {
        archive.addFile(ArchiveFile(e.name, e.bytes.length, e.bytes));
      }
      final encoded = ZipEncoder().encode(archive);
      return Uint8List.fromList(encoded);
    });
  }
}
