import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class NuclearStripException implements Exception {
  final String message;
  const NuclearStripException(this.message);
  @override
  String toString() => 'NuclearStripException: $message';
}

enum StripFormat { jpg, png }

/// 六重核弹级去数据与 Pixiv 兼容清洗引擎（纯 Dart Isolate，Android / Windows 通用）
///
/// 严格对齐服务器 nuclear_strip.py：
/// 1. EXIF 摆正 + 白底展平 + 物理剥离 Alpha（纯 3 通道 8-bit RGB）
/// 2. 0.25~0.65px 亚像素随机微裁 + 双线性重采样回原尺寸（破坏频域盲水印同步）
/// 3. 内存 JPEG (Q=95, YCbCr 4:2:0) 过水粉碎 LSB 与色度水印
/// 4. 密码学 Random.secure() 零均值 ±1 全通道 RGB 微抖动（哈希唯一化）
/// 5. 裸容器重建 + 字节级白名单裁剪（PNG 仅 IHDR/IDAT/IEND 且 colortype=2；JPG 剥离 APP1~15/COM 及尾随）+ Pixiv ≤30MB 守卫
/// 6. Fail-Closed 出厂铁闸门验尸（白名单 + 禁用字符串 + 列主序 RGB LSB 魔数），不通过绝不放行
class NuclearStrip {
  static const int _pixivSoftMaxBytes = 30 * 1024 * 1024;
  static const int _pixivHardMaxBytes = 32 * 1024 * 1024;

  /// 在后台 Isolate 中执行六重核弹清洗（默认输出 Pixiv 推荐 JPG Q=95）
  static Future<Uint8List> clean(
    Uint8List srcBytes, {
    StripFormat format = StripFormat.jpg,
    int maxSide = 0,
  }) async {
    if (srcBytes.isEmpty) {
      throw const NuclearStripException('输入图片字节为空');
    }
    return Isolate.run(
      () => _cleanSync(srcBytes, format: format, maxSide: maxSide),
    );
  }

  /// 生成脱敏随机文件名（不含扩展名）
  static String randomFileStem({String prefix = 'pixiv'}) {
    final rng = Random.secure();
    final sb = StringBuffer('${prefix}_');
    for (int i = 0; i < 8; i++) {
      sb.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static Uint8List _cleanSync(
    Uint8List srcBytes, {
    required StripFormat format,
    required int maxSide,
  }) {
    final decoded = img.decodeImage(srcBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const NuclearStripException('无法解码源图片');
    }
    final normalized = decoded.format == img.Format.uint8
        ? decoded
        : decoded.convert(format: img.Format.uint8);

    // ---------- Stage 1: EXIF 摆正 + 白底展平 + 物理砍 Alpha (3通道 8-bit RGB) ----------
    final baked = img.bakeOrientation(normalized);
    int w = baked.width;
    int h = baked.height;
    var rgb = _flattenToRgbWhite(baked);

    if (maxSide > 0 && max(w, h) > maxSide) {
      final scale = maxSide / max(w, h);
      final nw = max(1, (w * scale).round());
      final nh = max(1, (h * scale).round());
      rgb = img.copyResize(rgb,
          width: nw, height: nh, interpolation: img.Interpolation.cubic);
      w = nw;
      h = nh;
    }

    final rng = Random.secure();

    // ---------- Stage 2: 亚像素随机微裁 (0.25~0.65px) + 双线性重采样回 (W, H) ----------
    if (w >= 64 && h >= 64) {
      final cl = 0.25 + rng.nextDouble() * 0.40;
      final cr = 0.25 + rng.nextDouble() * 0.40;
      final ct = 0.25 + rng.nextDouble() * 0.40;
      final cb = 0.25 + rng.nextDouble() * 0.40;
      rgb = _subpixelResampleRgb(rgb, cl, cr, ct, cb);
    }

    // ---------- Stage 3: 内存 JPEG (Q=95, 4:2:0) 过水 ----------
    final washJpg = Uint8List.fromList(
      img.encodeJpg(rgb, quality: 95, chroma: img.JpegChroma.yuv420),
    );
    final washed = img.decodeJpg(washJpg);
    if (washed == null) {
      throw const NuclearStripException('Stage 3 JPEG 过水解码失败');
    }
    rgb = _flattenToRgbWhite(washed);

    // ---------- Stage 4: 密码学零均值 ±1 全通道 RGB 微抖动 ----------
    _applyZeroMeanDither(rgb, rng);

    // ---------- Stage 5: 裸容器重建 + 字节级白名单裁剪 + Pixiv 体积守卫 ----------
    Uint8List outBytes;
    if (format == StripFormat.jpg) {
      Uint8List? candidate;
      for (final q in const [95, 92, 88, 84, 80]) {
        final raw = Uint8List.fromList(
          img.encodeJpg(rgb, quality: q, chroma: img.JpegChroma.yuv420),
        );
        final stripped = _sanitizeJpegWhitelist(raw);
        candidate = stripped;
        if (stripped.length <= _pixivSoftMaxBytes) break;
      }
      if (candidate == null || candidate.length > _pixivHardMaxBytes) {
        throw const NuclearStripException('JPG 导出超过 Pixiv 32MB 上限');
      }
      outBytes = candidate;
    } else {
      final rawPng = Uint8List.fromList(img.encodePng(rgb, level: 6));
      var stripped = _sanitizePngWhitelist(rawPng);
      if (stripped.length > _pixivSoftMaxBytes) {
        final rawPngMax = Uint8List.fromList(img.encodePng(rgb, level: 9));
        stripped = _sanitizePngWhitelist(rawPngMax);
      }
      if (stripped.length > _pixivHardMaxBytes) {
        throw const NuclearStripException(
            'PNG 体积超过 32MB，请切换为 Pixiv 推荐 JPG 格式导出');
      }
      outBytes = stripped;
    }

    // ---------- Stage 6: Fail-Closed 出厂铁闸门验尸 ----------
    verifyCleanImage(outBytes, format: format);
    return outBytes;
  }

  static img.Image _flattenToRgbWhite(img.Image src) {
    final w = src.width;
    final h = src.height;
    final dst = img.Image(width: w, height: h, numChannels: 3);
    final hasAlpha = src.numChannels >= 4;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final p = src.getPixel(x, y);
        final r = p.r.toInt();
        final g = p.g.toInt();
        final b = p.b.toInt();
        if (!hasAlpha) {
          dst.setPixelRgb(x, y, r, g, b);
        } else {
          final a = p.a.toDouble() / 255.0;
          final inv = 1.0 - a;
          final or = (r * a + 255.0 * inv).round().clamp(0, 255);
          final og = (g * a + 255.0 * inv).round().clamp(0, 255);
          final ob = (b * a + 255.0 * inv).round().clamp(0, 255);
          dst.setPixelRgb(x, y, or, og, ob);
        }
      }
    }
    return dst;
  }

  static img.Image _subpixelResampleRgb(
    img.Image src,
    double cl,
    double cr,
    double ct,
    double cb,
  ) {
    final w = src.width;
    final h = src.height;
    final dst = img.Image(width: w, height: h, numChannels: 3);
    final spanX = (w - 1) - cl - cr;
    final spanY = (h - 1) - ct - cb;
    final invW = 1.0 / (w - 1);
    final invH = 1.0 / (h - 1);

    for (int y = 0; y < h; y++) {
      final sy = (ct + y * spanY * invH).clamp(0.0, (h - 1).toDouble());
      final y0 = sy.floor();
      final y1 = min(h - 1, y0 + 1);
      final fy = sy - y0;
      final iy = 1.0 - fy;

      for (int x = 0; x < w; x++) {
        final sx = (cl + x * spanX * invW).clamp(0.0, (w - 1).toDouble());
        final x0 = sx.floor();
        final x1 = min(w - 1, x0 + 1);
        final fx = sx - x0;
        final ix = 1.0 - fx;

        final p00 = src.getPixel(x0, y0);
        final p10 = src.getPixel(x1, y0);
        final p01 = src.getPixel(x0, y1);
        final p11 = src.getPixel(x1, y1);

        final w00 = ix * iy;
        final w10 = fx * iy;
        final w01 = ix * fy;
        final w11 = fx * fy;

        final r = (p00.r * w00 + p10.r * w10 + p01.r * w01 + p11.r * w11)
            .round()
            .clamp(0, 255);
        final g = (p00.g * w00 + p10.g * w10 + p01.g * w01 + p11.g * w11)
            .round()
            .clamp(0, 255);
        final b = (p00.b * w00 + p10.b * w10 + p01.b * w01 + p11.b * w11)
            .round()
            .clamp(0, 255);
        dst.setPixelRgb(x, y, r, g, b);
      }
    }
    return dst;
  }

  /// 零均值 ±1 微抖动：低 2 位 0->-1, 1/2->0, 3->+1
  static void _applyZeroMeanDither(img.Image rgb, Random rng) {
    final w = rgb.width;
    final h = rgb.height;
    int delta(int twoBits) {
      if (twoBits == 0) return -1;
      if (twoBits == 3) return 1;
      return 0;
    }

    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final bits = rng.nextInt(64);
        final p = rgb.getPixel(x, y);
        final r = (p.r.toInt() + delta(bits & 3)).clamp(0, 255);
        final g = (p.g.toInt() + delta((bits >> 2) & 3)).clamp(0, 255);
        final b = (p.b.toInt() + delta((bits >> 4) & 3)).clamp(0, 255);
        rgb.setPixelRgb(x, y, r, g, b);
      }
    }
  }

  /// PNG 字节级白名单裁剪：仅保留 IHDR / IDAT / IEND，强制 colortype=2，截断 IEND 后尾随字节
  static Uint8List _sanitizePngWhitelist(Uint8List data) {
    const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (data.length < 33) {
      throw const NuclearStripException('PNG 数据过短');
    }
    for (int i = 0; i < 8; i++) {
      if (data[i] != sig[i]) {
        throw const NuclearStripException('无效 PNG 签名');
      }
    }
    final out = BytesBuilder(copy: false)..add(sig);
    final bd = ByteData.sublistView(data);
    int pos = 8;
    bool seenIhdr = false;
    bool seenIend = false;

    while (pos + 12 <= data.length) {
      final len = bd.getUint32(pos, Endian.big);
      final end = pos + 12 + len;
      if (end > data.length) {
        throw const NuclearStripException('PNG 块越界损坏');
      }
      final type = String.fromCharCodes(data.sublist(pos + 4, pos + 8));
      if (type == 'IHDR') {
        if (len != 13) throw const NuclearStripException('IHDR 长度异常');
        final colorType = data[pos + 8 + 9];
        if (colorType != 2) {
          throw NuclearStripException('PNG 非 24-bit RGB（colortype=$colorType）');
        }
        seenIhdr = true;
        out.add(data.sublist(pos, end));
      } else if (type == 'IDAT') {
        out.add(data.sublist(pos, end));
      } else if (type == 'IEND') {
        out.add(data.sublist(pos, end));
        seenIend = true;
        break; // 截断 IEND 后所有尾随字节
      }
      pos = end;
    }
    if (!seenIhdr || !seenIend) {
      throw const NuclearStripException('PNG 缺少 IHDR 或 IEND');
    }
    return out.toBytes();
  }

  /// JPEG 字节级白名单裁剪：剥离全部 APP1~APP15、COM 及 EOI 后尾随字节，仅保留 ≤18B 极简 JFIF APP0
  static Uint8List _sanitizeJpegWhitelist(Uint8List data) {
    if (data.length < 4 || data[0] != 0xFF || data[1] != 0xD8) {
      throw const NuclearStripException('无效 JPEG SOI');
    }
    final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
    int pos = 2;
    bool seenEoi = false;

    while (pos < data.length) {
      if (data[pos] != 0xFF) {
        throw const NuclearStripException('JPEG 段对齐损坏');
      }
      while (pos < data.length && data[pos] == 0xFF) {
        pos++;
      }
      if (pos >= data.length) break;
      final marker = data[pos++];

      if (marker == 0xD9) {
        out.add(const [0xFF, 0xD9]);
        seenEoi = true;
        break;
      }
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        out.add([0xFF, marker]);
        continue;
      }
      if (pos + 2 > data.length) {
        throw const NuclearStripException('JPEG 段长度缺失');
      }
      final segLen = (data[pos] << 8) | data[pos + 1];
      if (segLen < 2 || pos + segLen > data.length) {
        throw const NuclearStripException('JPEG 段长度越界');
      }
      final segEnd = pos + segLen;

      if (marker == 0xDA) {
        // SOS 段 + 熵编码数据直到真正的 EOI (0xFF 0xD9)
        out.add([0xFF, marker]);
        out.add(data.sublist(pos, segEnd));
        int scan = segEnd;
        while (scan < data.length - 1) {
          if (data[scan] == 0xFF) {
            final next = data[scan + 1];
            if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
              scan += 2;
              continue;
            }
            if (next == 0xD9) {
              out.add(data.sublist(segEnd, scan + 2));
              seenEoi = true;
              break;
            }
            // 其它非重启标记，停止扫描
            if (next != 0xFF) {
              out.add(data.sublist(segEnd, scan));
              pos = scan;
              break;
            }
          }
          scan++;
        }
        if (seenEoi) break;
        if (scan >= data.length - 1) {
          throw const NuclearStripException('JPEG 缺少 EOI 结束标记');
        }
        continue;
      }

      // 剥离 APP1~APP15 (0xE1..0xEF) 与 COM (0xFE)
      if ((marker >= 0xE1 && marker <= 0xEF) || marker == 0xFE) {
        pos = segEnd;
        continue;
      }
      // APP0 (0xE0) 仅保留极简 JFIF (≤18 字节)
      if (marker == 0xE0 && segLen > 18) {
        pos = segEnd;
        continue;
      }

      out.add([0xFF, marker]);
      out.add(data.sublist(pos, segEnd));
      pos = segEnd;
    }

    if (!seenEoi) {
      throw const NuclearStripException('JPEG 未找到 EOI');
    }
    return out.toBytes();
  }

  /// Stage 6: Fail-Closed 出厂铁闸门验尸
  static void verifyCleanImage(Uint8List bytes, {required StripFormat format}) {
    if (bytes.isEmpty || bytes.length > _pixivHardMaxBytes) {
      throw const NuclearStripException('体积校验不通过（为空或超 32MB）');
    }

    // 1) 容器白名单独立复查
    if (format == StripFormat.png) {
      final recheck = _sanitizePngWhitelist(bytes);
      if (recheck.length != bytes.length) {
        throw const NuclearStripException('PNG 存在非白名单块或尾随字节');
      }
    } else {
      if (bytes.length < 4 ||
          bytes[0] != 0xFF ||
          bytes[1] != 0xD8 ||
          bytes[bytes.length - 2] != 0xFF ||
          bytes[bytes.length - 1] != 0xD9) {
        throw const NuclearStripException('JPEG 首尾标记异常');
      }
      final recheck = _sanitizeJpegWhitelist(bytes);
      if (recheck.length != bytes.length) {
        throw const NuclearStripException('JPEG 存在未清除的 APP/COM 段或尾随字节');
      }
    }

    // 2) 禁用特征字符串扫描（直接在 Uint8List 上做不区分大小写字节匹配，零大字符串内存膨胀）
    const forbidden = [
      'novelai',
      'stealth_pnginfo',
      'stealth_pngcomp',
      'stealth_rgbinfo',
      'stealth_rgbcomp',
      'signed_hash',
      'generation time',
      'http://ns.adobe.com/xap',
    ];
    for (final kw in forbidden) {
      if (_containsAsciiIgnoreCase(bytes, kw.codeUnits)) {
        throw NuclearStripException('验尸拦截：残留敏感特征 "$kw"');
      }
    }

    // 3) 重新解码像素并执行列主序（x 外层、y 内层）前 15 字节 RGB LSB 魔数扫描
    final checkImg = img.decodeImage(bytes);
    if (checkImg == null) {
      throw const NuclearStripException('验尸拦截：输出图片无法重新解码');
    }
    if (format == StripFormat.png && checkImg.numChannels != 3) {
      throw NuclearStripException('验尸拦截：PNG 通道数异常 (${checkImg.numChannels})');
    }
    final lsbMagic = _readColumnMajorRgbLsbAscii(checkImg, 15);
    if (lsbMagic.startsWith('stealth_')) {
      throw NuclearStripException('验尸拦截：像素 LSB 仍检出魔数 "$lsbMagic"');
    }
  }

  static bool _containsAsciiIgnoreCase(Uint8List data, List<int> lowerNeedle) {
    final nLen = lowerNeedle.length;
    final limit = data.length - nLen;
    if (nLen == 0 || limit < 0) return false;
    final first = lowerNeedle[0];
    for (int i = 0; i <= limit; i++) {
      int b = data[i];
      if (b >= 65 && b <= 90) b += 32;
      if (b != first) continue;
      bool matched = true;
      for (int j = 1; j < nLen; j++) {
        int c = data[i + j];
        if (c >= 65 && c <= 90) c += 32;
        if (c != lowerNeedle[j]) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }
    return false;
  }

  static String _readColumnMajorRgbLsbAscii(img.Image im, int byteCount) {
    final needBits = byteCount * 8;
    final bits = <int>[];
    outer:
    for (int x = 0; x < im.width; x++) {
      for (int y = 0; y < im.height; y++) {
        final p = im.getPixel(x, y);
        bits.add(p.r.toInt() & 1);
        if (bits.length >= needBits) break outer;
        bits.add(p.g.toInt() & 1);
        if (bits.length >= needBits) break outer;
        bits.add(p.b.toInt() & 1);
        if (bits.length >= needBits) break outer;
      }
    }
    final out = <int>[];
    for (int i = 0; i + 7 < bits.length; i += 8) {
      int v = 0;
      for (int b = 0; b < 8; b++) {
        v = (v << 1) | bits[i + b];
      }
      out.add(v);
    }
    return String.fromCharCodes(out);
  }
}
