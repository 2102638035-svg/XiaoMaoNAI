import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

/// 全功能 NovelAI 原生直连客户端（支持官方直连与自定义反代基址）
///
/// 除本文件（及可选的 OwnApi）发起模型请求外，整个应用无任何其它联网请求。
class NaiClient {
  static const String defaultImageBase = 'https://image.novelai.net';
  static const String defaultAccountBase = 'https://api.novelai.net';

  static const List<Map<String, String>> modelOptions = [
    {'id': 'nai-diffusion-5-full', 'name': 'NAI Diffusion V5 Full'},
    {'id': 'nai-diffusion-5-curated', 'name': 'NAI Diffusion V5 Curated'},
    {'id': 'nai-diffusion-4-5-full', 'name': 'NAI Diffusion V4.5 Full'},
    {'id': 'nai-diffusion-4-5-curated', 'name': 'NAI Diffusion V4.5 Curated'},
    {'id': 'nai-diffusion-4-full', 'name': 'NAI Diffusion V4 Full'},
    {'id': 'nai-diffusion-4-curated-preview', 'name': 'NAI Diffusion V4 Curated'},
    {'id': 'nai-diffusion-3', 'name': 'NAI Diffusion V3'},
    {'id': 'nai-diffusion-furry-3', 'name': 'NAI Diffusion Furry V3'},
  ];

  static const List<String> models = <String>[
    'nai-diffusion-5-full',
    'nai-diffusion-5-curated',
    'nai-diffusion-4-5-full',
    'nai-diffusion-4-5-curated',
    'nai-diffusion-4-full',
    'nai-diffusion-4-curated-preview',
    'nai-diffusion-3',
    'nai-diffusion-furry-3',
  ];

  static const List<String> samplers = <String>[
    'k_euler_ancestral',
    'k_euler',
    'k_dpmpp_2s_ancestral',
    'k_dpmpp_2m_sde',
    'k_dpmpp_2m',
    'k_dpmpp_sde',
  ];

  static const List<String> noiseSchedulers = <String>[
    'karras',
    'native',
    'exponential',
    'polyexponential',
  ];

  static String normalizeBase(String raw, String fallback) {
    var u = raw.trim();
    if (u.isEmpty) return fallback;
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static bool supportsDirectorReference(String model) {
    return model.contains('4-5') || model.contains('-5');
  }

  static String _inpaintingModel(String model) {
    if (model.endsWith('-inpainting')) return model;
    return '$model-inpainting';
  }

  /// 校验 Token 并读取完整账号信息（Anlas 余额 / V5 免费额度百分比 / 订阅等级）
  /// 优先查询 imageBase/user/data（可拿到 V5 免费额度 usage.percent），失败时回退 accountBase/user/subscription。
  static Future<Map<String, dynamic>> checkToken(
    String token, {
    String accountBase = '',
    String imageBase = '',
  }) async {
    final tk = token.trim();
    if (tk.isEmpty) {
      return {'ok': false, 'message': '请先填写 NovelAI Persistent Token'};
    }

    final imgBase = normalizeBase(imageBase, defaultImageBase);
    final accBase = normalizeBase(accountBase, defaultAccountBase);

    Map<String, dynamic>? sub;
    Map<String, dynamic>? info;
    int lastStatus = 0;

    // 1. 优先请求 /user/data（包含 Anlas + V5 免费额度 usage.percent）
    try {
      final r = await http.get(
        Uri.parse('$imgBase/user/data'),
        headers: {
          'Authorization': 'Bearer $tk',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 25));
      lastStatus = r.statusCode;
      if (r.statusCode == 401) {
        return {'ok': false, 'message': 'Token 无效或已失效'};
      }
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map && j['subscription'] is Map) {
          sub = Map<String, dynamic>.from(j['subscription'] as Map);
          if (j['information'] is Map) {
            info = Map<String, dynamic>.from(j['information'] as Map);
          }
        }
      }
    } catch (_) {}

    // 2. 兜底回退 /user/subscription
    if (sub == null) {
      try {
        final r = await http.get(
          Uri.parse('$accBase/user/subscription'),
          headers: {
            'Authorization': 'Bearer $tk',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 25));
        lastStatus = r.statusCode;
        if (r.statusCode == 401) {
          return {'ok': false, 'message': 'Token 无效或已失效'};
        }
        if (r.statusCode != 200) {
          return {'ok': false, 'message': 'HTTP ${r.statusCode}'};
        }
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is! Map) return {'ok': false, 'message': '返回格式无法解析'};
        sub = Map<String, dynamic>.from(j);
      } catch (e) {
        return {
          'ok': false,
          'message': lastStatus > 0 ? 'HTTP $lastStatus' : '连接 NovelAI 失败：$e',
        };
      }
    }

    int? anlas;
    final tsl = sub['trainingStepsLeft'];
    if (tsl is Map) {
      final fixed = (tsl['fixedTrainingStepsLeft'] as num?)?.toInt() ?? 0;
      final purchased = (tsl['purchasedTrainingSteps'] as num?)?.toInt() ?? 0;
      anlas = fixed + purchased;
    } else if (sub['anlas'] is num) {
      anlas = (sub['anlas'] as num).toInt();
    }

    int? v5Percent;
    int? v5RefillSec;
    final usage = sub['usage'];
    if (usage is Map) {
      if (usage['percent'] is num) {
        v5Percent = (usage['percent'] as num).toInt().clamp(0, 100);
      }
      if (usage['timeUntilNextPercent'] is num) {
        v5RefillSec = (usage['timeUntilNextPercent'] as num).toInt();
      }
    }

    final tierNum = (sub['tier'] as num?)?.toInt();
    final tierName = switch (tierNum) {
      0 => 'Paper',
      1 => 'Tablet',
      2 => 'Scroll',
      3 => 'Opus',
      _ => (sub['tier'] ?? '').toString(),
    };

    final active = sub['active'] != false;
    final ban = (info?['banStatus'] ?? '').toString().trim();
    if (ban.isNotEmpty &&
        ban != 'not_banned' &&
        ban.toLowerCase() != 'none') {
      return {
        'ok': false,
        'message': '账号状态异常：$ban',
        'anlas': anlas,
        'tier': tierName,
        'v5Percent': v5Percent,
      };
    }

    return {
      'ok': true,
      'message': active ? 'Token 可用' : '订阅未激活',
      'active': active,
      'anlas': anlas,
      'tier': tierName,
      'v5Percent': v5Percent,
      'v5RefillSec': v5RefillSec,
    };
  }

  /// 全功能出图（文生图 / 多角色定位 / V4.5 & V5 精确参考 / 图生图 / 蒙版重绘）
  /// 返回 {bytes: Uint8List, seed: int, model: String}
  static Future<({Uint8List bytes, int seed, String model})> generate({
    required String token,
    required String prompt,
    required String negative,
    required String model,
    required int width,
    required int height,
    required int steps,
    required double scale,
    int? seed,
    required String sampler,
    required String noise,
    double cfgRescale = 0,
    String imageBase = '',
    List<Map<String, dynamic>>? charCaptions,
    List<Map<String, dynamic>>? directorRefs,
    Uint8List? initImageBytes,
    Uint8List? maskImageBytes,
    double strength = 0.7,
    double imgNoise = 0.0,
    bool addOriginalImage = true,
  }) async {
    final tk = token.trim();
    if (tk.isEmpty) {
      throw Exception('请先在「连接 → NovelAI 账号与反代配置」中填写你的 Persistent Token');
    }

    final base = normalizeBase(imageBase, defaultImageBase);
    final actualSeed = seed ?? Random().nextInt(0x7fffffff);

    // 整理多角色定位
    final posChars = <Map<String, dynamic>>[];
    final negChars = <Map<String, dynamic>>[];
    bool hasCoords = false;
    if (charCaptions != null) {
      for (final c in charCaptions) {
        final cap = (c['char_caption'] ?? c['prompt'] ?? '').toString().trim();
        if (cap.isEmpty) continue;
        final centersRaw = c['centers'];
        final centers = <Map<String, double>>[];
        if (centersRaw is List && centersRaw.isNotEmpty) {
          for (final pt in centersRaw) {
            if (pt is Map) {
              final x = (pt['x'] as num?)?.toDouble() ?? 0.5;
              final y = (pt['y'] as num?)?.toDouble() ?? 0.5;
              centers.add({'x': x, 'y': y});
            }
          }
          if (centers.isNotEmpty) hasCoords = true;
        }
        if (centers.isEmpty) {
          centers.add({'x': 0.5, 'y': 0.5});
        }
        posChars.add({'char_caption': cap, 'centers': centers});
        negChars.add({
          'char_caption': (c['negative'] ?? '').toString().trim(),
          'centers': centers,
        });
      }
    }

    final hasInit = initImageBytes != null && initImageBytes.isNotEmpty;
    final hasMask =
        hasInit && maskImageBytes != null && maskImageBytes.isNotEmpty;

    String action = 'generate';
    String actualModel = model.isEmpty ? 'nai-diffusion-4-5-full' : model;
    if (hasMask) {
      action = 'infill';
      actualModel = _inpaintingModel(actualModel);
    } else if (hasInit) {
      action = 'img2img';
    }

    final params = <String, dynamic>{
      'params_version': 3,
      'width': width,
      'height': height,
      'steps': steps,
      'scale': scale,
      'seed': actualSeed,
      'sampler': sampler.isEmpty ? 'k_euler_ancestral' : sampler,
      'cfg_rescale': cfgRescale,
      'noise_schedule': noise.isEmpty ? 'karras' : noise,
      'negative_prompt': negative,
      'v4_prompt': {
        'caption': {
          'base_caption': prompt,
          'char_captions': posChars,
        },
        'use_coords': hasCoords,
        'use_order': true,
      },
      'v4_negative_prompt': {
        'caption': {
          'base_caption': negative,
          'char_captions': negChars,
        },
      },
      'reference_image_multiple': <dynamic>[],
      'reference_information_extracted_multiple': <dynamic>[],
      'reference_strength_multiple': <dynamic>[],
    };

    if (hasInit) {
      params['image'] = base64Encode(initImageBytes);
      params['strength'] = strength.clamp(0.01, 0.99);
      params['noise'] = imgNoise.clamp(0.0, 0.99);
      params['extra_noise_seed'] = actualSeed;
      if (hasMask) {
        params['mask'] = base64Encode(maskImageBytes);
        params['add_original_image'] = addOriginalImage;
      }
    }

    // V4.5 / V5 精确参考图（Director Reference）
    if (directorRefs != null &&
        directorRefs.isNotEmpty &&
        supportsDirectorReference(actualModel)) {
      final isV5 = actualModel.contains('-5');
      final imgs = <String>[];
      final descs = <Map<String, dynamic>>[];
      final strengths = <double>[];
      final secs = <double>[];
      final infos = <int>[];

      for (final ref in directorRefs) {
        final b64 = (ref['b64'] ?? ref['image'] ?? '').toString().trim();
        if (b64.isEmpty) continue;
        final type = (ref['type'] ?? 'character&style').toString();
        final st = ((ref['strength'] as num?)?.toDouble() ?? 1.0);
        final fid = ((ref['fidelity'] as num?)?.toDouble() ?? 1.0);

        imgs.add(b64);
        descs.add({
          'caption': {'base_caption': type, 'char_captions': <dynamic>[]},
        });
        if (isV5) {
          strengths.add(double.parse(st.clamp(0.0, 5.0).toStringAsFixed(2)));
          secs.add(0.0);
        } else {
          strengths.add(double.parse(st.clamp(0.0, 1.0).toStringAsFixed(2)));
          secs.add(
              double.parse((1.0 - fid).clamp(0.0, 1.0).toStringAsFixed(2)));
        }
        infos.add(1);
      }

      if (imgs.isNotEmpty) {
        params['director_reference_images'] = imgs;
        params['normalize_reference_strength_multiple'] = true;
        params['director_reference_descriptions'] = descs;
        params['director_reference_strength_values'] = strengths;
        params['director_reference_secondary_strength_values'] = secs;
        params['director_reference_information_extracted'] = infos;
      }
    }

    final body = <String, dynamic>{
      'input': prompt,
      'model': actualModel,
      'action': action,
      'parameters': params,
    };

    final r = await http
        .post(
          Uri.parse('$base/ai/generate-image'),
          headers: {
            'Authorization': 'Bearer $tk',
            'Content-Type': 'application/json',
            'Accept': '*/*',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 300));

    if (r.statusCode != 200 && r.statusCode != 201) {
      var msg = 'HTTP ${r.statusCode}';
      try {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map) {
          msg = (j['message'] ?? j['error'] ?? msg).toString();
        }
      } catch (_) {}
      throw Exception(_friendly(r.statusCode, msg));
    }

    final bytes = r.bodyBytes;
    final pngBytes = (bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50)
        ? bytes
        : _unzipFirstImage(bytes);

    return (bytes: pngBytes, seed: actualSeed, model: actualModel);
  }

  /// 调用 NovelAI 官方云端超分（直连 /ai/upscale，不经第三方服务器）
  static Future<Uint8List> upscale({
    required String token,
    required String imageBase64,
    required int width,
    required int height,
    int scale = 4,
    String accountBase = '',
  }) async {
    final tk = token.trim();
    if (tk.isEmpty) {
      throw Exception('请先在「连接 → NovelAI 账号与反代配置」中填写你的 Persistent Token');
    }
    final base = normalizeBase(accountBase, defaultAccountBase);
    final r = await http
        .post(
          Uri.parse('$base/ai/upscale'),
          headers: {
            'Authorization': 'Bearer $tk',
            'Content-Type': 'application/json',
            'Accept': '*/*',
          },
          body: jsonEncode({
            'image': imageBase64,
            'width': width,
            'height': height,
            'scale': scale == 2 ? 2 : 4,
          }),
        )
        .timeout(const Duration(seconds: 180));
    if (r.statusCode != 200 && r.statusCode != 201) {
      var msg = 'HTTP ${r.statusCode}';
      try {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map) msg = (j['message'] ?? j['error'] ?? msg).toString();
      } catch (_) {}
      throw Exception(_friendly(r.statusCode, msg));
    }
    final bytes = r.bodyBytes;
    if (bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50) {
      return bytes;
    }
    return _unzipFirstImage(bytes);
  }

  static Uint8List _unzipFirstImage(List<int> bytes) {
    final Archive ar;
    try {
      ar = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw Exception('返回数据解不开（不是 ZIP）：$e');
    }
    ArchiveFile? pick;
    for (final f in ar.files) {
      if (!f.isFile) continue;
      final n = f.name.toLowerCase();
      if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.webp')) {
        pick = f;
        break;
      }
      pick ??= f;
    }
    if (pick == null) throw Exception('ZIP 里没有图片');
    return Uint8List.fromList(pick.content as List<int>);
  }

  static String _friendly(int code, String msg) {
    switch (code) {
      case 401:
        return 'Token 无效或已过期，请前往 NovelAI 官网重新生成 Persistent Token';
      case 402:
        return '当前账号 Anlas 点数不足，或订阅已到期';
      case 403:
        return '请求被 NovelAI 拒绝（可能是地区限制或代理问题）';
      case 429:
        return '请求过于频繁或账号正在并发生成，请稍后再试';
      case 500:
        return 'NovelAI 服务器内部错误，请稍后重试';
      default:
        return msg;
    }
  }
}
