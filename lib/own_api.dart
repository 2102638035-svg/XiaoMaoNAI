import 'dart:convert';
import 'dart:typed_data';

import 'dart:io';

import 'package:http/http.dart' as http;

import 'local_gallery_io.dart';
import 'store.dart';

/// 用户自填的 OpenAI 兼容出图接口
///
/// 2026-11-23：App 里"用自带接口出图"的实现。
/// 一旦启用，出图完全不经过本站服务器。
class OwnApi {
  /// 把用户填的地址规整成 host 部分（去掉尾部斜杠和 /v1）
  static String normalize(String url) {
    var u = url.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/v1')) {
      u = u.substring(0, u.length - 3);
    }
    return u;
  }

  static Map<String, String> _headers(String key) => {
        'Content-Type': 'application/json',
        if (key.trim().isNotEmpty) 'Authorization': 'Bearer ${key.trim()}',
      };

  /// 调用 /v1/images/generations 出图，返回图片字节
  static Future<Uint8List> generate({
    required String baseUrl,
    required String key,
    required String model,
    required String prompt,
    String negative = '',
    required int width,
    required int height,
    required bool passthrough,
    int steps = 28,
    double scale = 6,
    String sampler = '',
    String seed = '',
  }) async {
    final base = normalize(baseUrl);
    if (base.isEmpty) {
      throw Exception('还没填接口地址');
    }

    final body = <String, dynamic>{
      'model': model.trim().isEmpty ? 'default' : model.trim(),
      'prompt': prompt,
      'n': 1,
      'size': '${width}x$height',
      'response_format': 'b64_json',
    };
    // 透传开关打开时，把站内习惯用的参数也发过去
    // （很多中转站认这些字段，但 OpenAI 官方不认，所以做成开关）
    if (passthrough) {
      if (negative.trim().isNotEmpty) {
        body['negative_prompt'] = negative.trim();
      }
      body['steps'] = steps;
      body['cfg_scale'] = scale;
      if (sampler.isNotEmpty) body['sampler'] = sampler;
      final sd = int.tryParse(seed.trim());
      if (sd != null) body['seed'] = sd;
    }

    final uri = Uri.parse('$base/v1/images/generations');
    http.Response resp;
    try {
      resp = await http
          .post(uri, headers: _headers(key), body: jsonEncode(body))
          .timeout(const Duration(seconds: 240));
    } catch (e) {
      throw Exception('连不上接口：$e');
    }

    if (resp.statusCode != 200) {
      throw Exception('接口返回 ${resp.statusCode}：${_short(resp.bodyBytes)}');
    }

    dynamic m;
    try {
      m = jsonDecode(utf8.decode(resp.bodyBytes));
    } catch (_) {
      throw Exception('接口返回的不是 JSON');
    }

    final data = (m is Map) ? m['data'] : null;
    if (data is! List || data.isEmpty) {
      final err = (m is Map) ? (m['error'] ?? m['message']) : null;
      throw Exception('没有拿到图片${err != null ? '：$err' : ''}');
    }

    final first = data.first;
    final b64 = (first is Map) ? first['b64_json'] : null;
    if (b64 is String && b64.trim().isNotEmpty) {
      try {
        return base64Decode(b64.replaceAll(RegExp(r'\s'), ''));
      } catch (_) {
        throw Exception('图片数据解不开');
      }
    }

    final url = (first is Map)
        ? (first['url'] ?? first['image_url'] ?? first['revised_prompt'])
        : null;
    if (url is String && url.startsWith('http')) {
      final r = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 180));
      if (r.statusCode != 200) {
        throw Exception('下载图片失败 ${r.statusCode}');
      }
      return r.bodyBytes;
    }

    throw Exception('接口返回的格式不认识（没有 b64_json 也没有 url）');
  }

  /// 拉取模型列表（/v1/models）
  static Future<List<String>> models({
    required String baseUrl,
    required String key,
  }) async {
    final base = normalize(baseUrl);
    if (base.isEmpty) throw Exception('先填接口地址');
    http.Response resp;
    try {
      resp = await http.get(
        Uri.parse('$base/v1/models'),
        headers: {
          if (key.trim().isNotEmpty) 'Authorization': 'Bearer ${key.trim()}',
        },
      ).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw Exception('连不上：$e');
    }
    if (resp.statusCode != 200) {
      throw Exception('拉取失败 ${resp.statusCode}');
    }
    dynamic m;
    try {
      m = jsonDecode(utf8.decode(resp.bodyBytes));
    } catch (_) {
      throw Exception('返回的不是 JSON');
    }
    final list = (m is Map) ? m['data'] : m;
    if (list is! List) throw Exception('返回格式不认识');
    final out = <String>[];
    for (final e in list) {
      final id = (e is Map) ? (e['id'] ?? e['name'] ?? '').toString() : e.toString();
      if (id.trim().isNotEmpty) out.add(id.trim());
    }
    return out;
  }

  /// 判断返回体里是不是图片
  static bool looksLikeImage(Uint8List b) {
    if (b.length < 8) return false;
    final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
    final jpg = b[0] == 0xFF && b[1] == 0xD8;
    final webp = b.length > 12 &&
        String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(b.sublist(8, 12)) == 'WEBP';
    return png || jpg || webp;
  }

  /// 出图并立刻存到手机本地，返回文件路径
  /// 用自己接口时**不进站内图库**，只落在本机
  static Future<String> generateAndSave({
    required String baseUrl,
    required String key,
    required String model,
    required String prompt,
    String negative = '',
    required int width,
    required int height,
    required bool passthrough,
    int steps = 28,
    double scale = 6,
    String sampler = '',
    String seed = '',
  }) async {
    final bytes = await generate(
      baseUrl: baseUrl,
      key: key,
      model: model,
      prompt: prompt,
      negative: negative,
      width: width,
      height: height,
      passthrough: passthrough,
      steps: steps,
      scale: scale,
      sampler: sampler,
      seed: seed,
    );
    if (bytes.isEmpty) {
      throw Exception('接口返回了空图片');
    }
    if (!looksLikeImage(bytes)) {
      throw Exception('返回的数据不是图片（可能是错误文本）');
    }
    final out = await LocalGalleryIO.galleryDir();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final f = File('${out.path}${Platform.pathSeparator}$ts.png');
    await f.writeAsBytes(bytes, flush: true);
    final metaMap = <String, dynamic>{
      'prompt': prompt,
      'negative': negative,
      'width': width,
      'height': height,
      'steps': steps,
      'scale': scale,
      'model': model,
      'time': ts,
      'path': f.path,
    };
    try {
      final meta = File('${f.path}.json');
      await meta.writeAsString(jsonEncode(metaMap), flush: true);
    } catch (_) {}
    await Store.addLocalHistory(metaMap);
    return f.path;
  }

  static String _short(Uint8List bytes) {
    var t = utf8.decode(bytes, allowMalformed: true);
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 160 ? '${t.substring(0, 160)}…' : t;
  }
}
