import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibDecoder;

/// 从图片字节里读出可读的元数据
///
/// 支持 PNG 的 tEXt / iTXt 文本块（NovelAI、Stable Diffusion 都把参数写在这里），
/// 以及 JPEG 的 EXIF UserComment（简单识别）。
///
/// 注意：站点默认出图会去掉元数据（wm_keep_meta=strip），
/// 所以从站内图库里取到的图大多没有参数，这是正常的。
Map<String, String> readImageText(Uint8List bytes) {
  if (bytes.length < 12) return const {};
  // PNG 签名
  const sig = <int>[137, 80, 78, 71, 13, 10, 26, 10];
  var isPng = true;
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != sig[i]) {
      isPng = false;
      break;
    }
  }
  if (isPng) return _readPngText(bytes);
  // JPEG
  if (bytes[0] == 0xFF && bytes[1] == 0xD8) return _readJpegComment(bytes);
  // WebP：RIFF....WEBP
  if (bytes.length > 12 &&
      bytes[0] == 0x52 && bytes[1] == 0x49 &&
      bytes[2] == 0x46 && bytes[3] == 0x46 &&
      bytes[8] == 0x57 && bytes[9] == 0x45 &&
      bytes[10] == 0x42 && bytes[11] == 0x50) {
    return _readWebpText(bytes);
  }
  return const {};
}

Map<String, String> _readPngText(Uint8List bytes) {
  final out = <String, String>{};
  final bd = ByteData.sublistView(bytes);
  var pos = 8;
  var guard = 0;
  while (pos + 8 <= bytes.length && guard++ < 4096) {
    final len = bd.getUint32(pos);
    if (len < 0 || pos + 12 + len > bytes.length) break;
    final type = String.fromCharCodes(bytes.sublist(pos + 4, pos + 8));
    final start = pos + 8;
    final end = start + len;

    if (type == 'tEXt') {
      final chunk = bytes.sublist(start, end);
      final z = chunk.indexOf(0);
      if (z > 0) {
        final key = latin1.decode(chunk.sublist(0, z), allowInvalid: true);
        final val = latin1.decode(chunk.sublist(z + 1), allowInvalid: true);
        out[key] = val;
      }
    } else if (type == 'zTXt') {
      // 压缩版 tEXt：keyword\0 压缩方法(1B) 压缩正文
      final chunk = bytes.sublist(start, end);
      final z = chunk.indexOf(0);
      if (z > 0 && z + 2 < chunk.length) {
        final key = latin1.decode(chunk.sublist(0, z), allowInvalid: true);
        final v = _inflate(chunk.sublist(z + 2));
        if (v != null) out[key] = v;
      }
    } else if (type == 'iTXt') {      final chunk = bytes.sublist(start, end);
      var p = 0;
      final kz = chunk.indexOf(0, p);
      if (kz < 0) {
        pos = end + 4;
        continue;
      }
      final key = utf8.decode(chunk.sublist(p, kz), allowMalformed: true);
      p = kz + 1;
      if (p + 1 >= chunk.length) {
        pos = end + 4;
        continue;
      }
      final compressed = chunk[p] == 1;
      p += 2; // 跳过压缩标志与方法
      final lz = chunk.indexOf(0, p);
      if (lz < 0) {
        pos = end + 4;
        continue;
      }
      p = lz + 1;
      final tz = chunk.indexOf(0, p);
      if (tz < 0) {
        pos = end + 4;
        continue;
      }
      p = tz + 1;
      if (!compressed) {
        out[key] = utf8.decode(chunk.sublist(p), allowMalformed: true);
      } else {
        final v = _inflate(chunk.sublist(p));
        if (v != null) out[key] = v;
      }
    } else if (type == 'IEND') {
      break;
    }
    pos = end + 4;
  }
  return out;
}

/// JPEG：扫 APP1 里的 EXIF UserComment（只认最常见的写法）
Map<String, String> _readJpegComment(Uint8List bytes) {
  final out = <String, String>{};
  var i = 2;
  while (i + 4 < bytes.length) {
    if (bytes[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = bytes[i + 1];
    if (marker == 0xD9 || marker == 0xDA) break;
    final len = (bytes[i + 2] << 8) | bytes[i + 3];
    if (len < 2 || i + 2 + len > bytes.length) break;
    final seg = bytes.sublist(i + 4, i + 2 + len);
    if (marker == 0xFE) {
      // COM 注释段（很多工具把整段参数放这里）
      final v = latin1
          .decode(seg, allowInvalid: true)
          .replaceAll(RegExp(r'^[\x00-\x20]+'), '')
          .trim();
      if (v.isNotEmpty) out['COM'] = v;
    }
    if (marker == 0xE1) {
      // "UserComment" 原文出现在 EXIF 里，粗暴地找它的后半段
      final raw = latin1.decode(seg, allowInvalid: true);
      final at = raw.indexOf('UserComment');
      if (at >= 0) {
        var tail = raw.substring(at + 11);
        tail = tail.replaceAll(RegExp(r'^[\x00-\x20]+'), '');
        if (tail.trim().isNotEmpty) {
          out['UserComment'] = tail.trim();
        }
      }
      final xi = raw.indexOf('http://ns.adobe.com/xap/1.0/');
      if (xi >= 0) {
        final xmp = raw.substring(xi);
        if (xmp.trim().isNotEmpty) out['XMP'] = xmp;
      }
    }
    i += 2 + len;
  }
  return out;
}

/// 把元数据整理成可展示的键值对
class MetaView {
  final String source;
  final String prompt;
  final String negative;
  final Map<String, String> basics;
  final Map<String, String> raw;

  const MetaView({
    required this.source,
    required this.prompt,
    required this.negative,
    required this.basics,
    required this.raw,
  });

  bool get isEmpty => prompt.isEmpty && basics.isEmpty && raw.isEmpty;
}

MetaView buildMetaView(Map<String, String> text) {
  var source = text['Software'] ?? '';
  if (source.isEmpty) {
    for (final k in text.keys) {
      final lk = k.toLowerCase();
      if (lk == 'parameters') source = 'Stable Diffusion';
    }
  }

  var prompt = '';
  var negative = '';
  final basics = <String, String>{};

  // NovelAI：Comment 里是一段 JSON
  final comment = text['Comment'] ?? '';
  if (comment.trim().startsWith('{')) {
    try {
      final j = jsonDecode(comment);
      if (j is Map) {
        prompt = (j['prompt'] ?? j['description'] ?? '').toString();
        negative = (j['uc'] ?? j['negative_prompt'] ?? '').toString();
        void put(String label, dynamic v) {
          if (v == null) return;
          final s = v.toString().trim();
          if (s.isEmpty) return;
          basics[label] = s;
        }

        if (j['width'] != null && j['height'] != null) {
          basics['尺寸'] = '${j['width']}×${j['height']}';
        }
        put('步数', j['steps']);
        put('CFG', j['scale']);
        put('种子', j['seed']);
        put('采样器', j['sampler']);
        put('噪声', j['noise_schedule']);
        put('模型', j['model']);
        if (source.isEmpty) source = 'NovelAI';
      }
    } catch (_) {}
  }

  // SD WebUI：parameters 是一整段人类可读文本
  final params = text['parameters'] ?? '';
  if (params.isNotEmpty) {
    final lines = params.split('\n');
    if (prompt.isEmpty) prompt = lines.isNotEmpty ? lines.first : '';
    for (var i = 1; i < lines.length; i++) {
      final ln = lines[i].trim();
      if (ln.startsWith('Negative prompt:')) {
        negative = ln.substring('Negative prompt:'.length).trim();
        continue;
      }
      if (ln.contains('Steps:') || ln.contains('Sampler:')) {
        for (final part in ln.split(',')) {
          final t = part.trim();
          final c = t.indexOf(':');
          if (c > 0) basics[t.substring(0, c).trim()] = t.substring(c + 1).trim();
        }
      }
    }
  }

  if (prompt.isEmpty) prompt = text['Description'] ?? '';
  if (prompt.isEmpty) prompt = text['UserComment'] ?? '';

  return MetaView(
    source: source,
    prompt: prompt.trim(),
    negative: negative.trim(),
    basics: basics,
    raw: Map<String, String>.from(text),
  );
}

/// zlib 解压（纯 Dart，Web 端也能用）；失败就退回按 latin1 硬读
String? _inflate(List<int> data) {
  try {
    final raw = ZLibDecoder().decodeBytes(data);
    return utf8.decode(raw, allowMalformed: true);
  } catch (_) {
    try {
      final s = latin1.decode(data, allowInvalid: true);
      return s.trim().isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }
}

/// WebP：走 RIFF 块，取 EXIF 和 XMP
Map<String, String> _readWebpText(Uint8List bytes) {
  final out = <String, String>{};
  final bd = ByteData.sublistView(bytes);
  var pos = 12;
  var guard = 0;
  while (pos + 8 <= bytes.length && guard++ < 512) {
    final type = String.fromCharCodes(bytes.sublist(pos, pos + 4));
    final len = bd.getUint32(pos + 4, Endian.little);
    final start = pos + 8;
    final end = start + len;
    if (len <= 0 || end > bytes.length) break;
    if (type == 'EXIF') {
      out.addAll(_readJpegComment(_wrapTiff(bytes.sublist(start, end))));
    } else if (type == 'XMP ') {
      final s = utf8.decode(bytes.sublist(start, end), allowMalformed: true);
      if (s.trim().isNotEmpty) out['XMP'] = s;
    }
    pos = end + (len & 1);
  }
  return out;
}

/// 把 WebP 里裸的 TIFF 数据包成 JPEG APP1，复用同一个 EXIF 解析器
Uint8List _wrapTiff(List<int> tiff) {
  final segLen = tiff.length + 8;
  return Uint8List.fromList(<int>[
    0xFF, 0xD8, 0xFF, 0xE1,
    (segLen >> 8) & 0xFF, segLen & 0xFF,
    0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
    ...tiff,
    0xFF, 0xD9,
  ]);
}