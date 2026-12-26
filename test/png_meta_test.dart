import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart' show ZLibEncoder;
import 'package:xiaomao_nai/png_meta.dart';

/// 造一个"够解析器用"的最小 PNG：
/// 只要求签名正确 + 块结构（长度/类型/数据）合法，CRC 不校验。
Uint8List buildPng(List<MapEntry<String, String>> texts) {
  final out = BytesBuilder();
  out.add(<int>[137, 80, 78, 71, 13, 10, 26, 10]);

  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    out.add(len.buffer.asUint8List());
    out.add(ascii.encode(type));
    out.add(data);
    out.add(<int>[0, 0, 0, 0]); // CRC 占位
  }

  // IHDR：宽 1 高 1，方便
  chunk('IHDR', <int>[0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0]);
  for (final e in texts) {
    final key = latin1.encode(e.key);
    final val = latin1.encode(e.value);
    chunk('tEXt', <int>[...key, 0, ...val]);
  }
  chunk('IEND', <int>[]);
  return out.toBytes();
}

void main() {
  group('readImageText / PNG', () {
    test('读得出 tEXt 文本块', () {
      final png = buildPng([
        const MapEntry('Software', 'NovelAI'),
        const MapEntry('Description', 'a cat'),
      ]);
      final m = readImageText(png);
      expect(m['Software'], 'NovelAI');
      expect(m['Description'], 'a cat');
    });

    test('不是 PNG 就返回空，不抛异常', () {
      final junk = Uint8List.fromList(ascii.encode('hello world!!!!'));
      expect(readImageText(junk), isEmpty);
    });

    test('空数据不崩', () {
      expect(readImageText(Uint8List(0)), isEmpty);
      expect(readImageText(Uint8List.fromList(<int>[1, 2, 3])), isEmpty);
    });
  });

  group('buildMetaView / NovelAI', () {
    test('从 Comment 的 JSON 里抽出参数', () {
      final comment = jsonEncode({
        'prompt': '1girl, cat ears',
        'uc': 'lowres, bad hands',
        'steps': 28,
        'scale': 6.5,
        'seed': 1234567890,
        'sampler': 'k_euler_ancestral',
        'width': 832,
        'height': 1216,
        'model': 'nai-diffusion-4-5-full',
      });
      final png = buildPng([
        const MapEntry('Software', 'NovelAI'),
        MapEntry('Comment', comment),
      ]);
      final v = buildMetaView(readImageText(png));

      expect(v.source, 'NovelAI');
      expect(v.prompt, '1girl, cat ears');
      expect(v.negative, 'lowres, bad hands');
      expect(v.basics['步数'], '28');
      expect(v.basics['CFG'], '6.5');
      expect(v.basics['种子'], '1234567890');
      expect(v.basics['采样器'], 'k_euler_ancestral');
      expect(v.basics['尺寸'], '832×1216');
      expect(v.basics['模型'], 'nai-diffusion-4-5-full');
      expect(v.isEmpty, isFalse);
    });
  });

  group('buildMetaView / Stable Diffusion', () {
    test('parameters 整段解析', () {
      const params = 'a cat on a mat\n'
          'Negative prompt: blurry, lowres\n'
          'Steps: 30, Sampler: DPM++ 2M, CFG scale: 7, Seed: 999';
      final png = buildPng([const MapEntry('parameters', params)]);
      final v = buildMetaView(readImageText(png));

      expect(v.prompt, 'a cat on a mat');
      expect(v.negative, 'blurry, lowres');
      expect(v.basics['Steps'], '30');
      expect(v.basics['Sampler'], 'DPM++ 2M');
      expect(v.basics['CFG scale'], '7');
      expect(v.basics['Seed'], '999');
    });
  });

  group('buildMetaView / 空图', () {
    test('没有文本块就是空视图', () {
      final png = buildPng(const []);
      final v = buildMetaView(readImageText(png));
      expect(v.isEmpty, isTrue);
      expect(v.prompt, '');
    });
  });

  group('新补的格式 / zTXt', () {
    test('压缩版 tEXt 能读出来', () {
      const params =
          'a girl, red hair\nNegative prompt: blurry\nSteps: 25, Seed: 42';
      final gz = ZLibEncoder().encode(utf8.encode(params));
      final png = buildPngRaw(<(String, int, List<int>)>[
        ('zTXt', 0, <int>[...latin1.encode('parameters'), 0, 0, ...gz]),
      ]);
      final v = buildMetaView(readImageText(png));
      expect(v.prompt, 'a girl, red hair');
      expect(v.negative, 'blurry');
      expect(v.basics['Steps'], '25');
    });
  });

  group('新补的格式 / iTXt 压缩', () {
    test('压缩 iTXt 能解压出来', () {
      const json = '{"prompt":"1girl, blue eyes","steps":30}';
      final gz = ZLibEncoder().encode(utf8.encode(json));
      final png = buildPngRaw(<(String, int, List<int>)>[
        ('iTXt', 0, <int>[
          ...utf8.encode('Comment'),
          0, 1, 0, // 关键字结束 + 压缩标志=1 + 方法=0
          0, // 语言标签结束
          0, // 翻译关键字结束
          ...gz,
        ]),
      ]);
      final raw = readImageText(png);
      expect(raw['Comment'], contains('1girl'));
      final v = buildMetaView(raw);
      expect(v.prompt, '1girl, blue eyes');
      expect(v.basics['步数'], '30');
    });
  });

  group('新补的格式 / WebP', () {
    test('WebP 的 XMP 块能读出来', () {
      const xmp = '<x:xmpmeta><dc:description>hello</dc:description></x:xmpmeta>';
      final bytes = buildWebp(<String, List<int>>{
        'XMP ': utf8.encode(xmp),
      });
      final m = readImageText(bytes);
      expect(m['XMP'], contains('hello'));
    });
  });
}

Uint8List buildPngRaw(List<(String, int, List<int>)> chunks) {
  final out = BytesBuilder();
  out.add(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    out.add(len.buffer.asUint8List());
    out.add(ascii.encode(type));
    out.add(data);
    out.add(<int>[0, 0, 0, 0]);
  }

  chunk('IHDR', <int>[0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0]);
  for (final c in chunks) {
    chunk(c.$1, c.$3);
  }
  chunk('IEND', <int>[]);
  return out.toBytes();
}

Uint8List buildWebp(Map<String, List<int>> chunks) {
  final body = BytesBuilder();
  body.add(ascii.encode('WEBP'));
  chunks.forEach((type, data) {
    body.add(ascii.encode(type));
    final len = ByteData(4)..setUint32(0, data.length, Endian.little);
    body.add(len.buffer.asUint8List());
    body.add(data);
    if (data.length.isOdd) body.add(<int>[0]);
  });
  final payload = body.toBytes();
  final out = BytesBuilder();
  out.add(ascii.encode('RIFF'));
  final sz = ByteData(4)..setUint32(0, payload.length, Endian.little);
  out.add(sz.buffer.asUint8List());
  out.add(payload);
  return out.toBytes();
}