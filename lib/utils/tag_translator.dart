import 'dart:async';

import '../store.dart';
import '../tagdict.dart';

/// Tag 中英双语翻译服务（100% 纯本地离线版，零网络请求）
/// 1. 内置 160+ 条 NAI 高频正面/负面核心词典（0ms 离线秒出）
/// 2. 内置完整 Danbooru SQLite 离线词库精确/别名匹配（零流量）
class TagTranslator {
  static final Map<String, String> _mem = <String, String>{};
  static final Map<String, Future<String>> _inFlight =
      <String, Future<String>>{};
  static bool _loadedDisk = false;
  static Timer? _saveTimer;

  static final RegExp _hasCjk = RegExp(r'[\u4e00-\u9fff]');

  /// 内置高频 NAI / 二次元正面与负面词典（全部小写、空格分隔）
  static const Map<String, String> _builtin = {
    // 常见负面防坑词
    'worst quality': '极差画质',
    'bad quality': '差画质',
    'low quality': '低画质',
    'normal quality': '普通画质',
    'lowres': '低分辨率',
    'very displeasing': '观感极差',
    'displeasing': '观感不佳',
    'artistic error': '绘画错误',
    'film grain': '胶片噪点',
    'scan artifacts': '扫描伪影',
    'jpeg artifacts': '压缩伪影',
    'compression artifacts': '压缩伪影',
    'chromatic aberration': '色差',
    'dithering': '色彩抖动',
    'halftone': '网点印刷',
    'bad anatomy': '解剖错误',
    'bad hands': '手部崩坏',
    'bad feet': '脚部崩坏',
    'bad proportions': '比例失调',
    'bad perspective': '透视错误',
    'extra digits': '多余手指',
    'fewer digits': '缺少手指',
    'missing fingers': '缺手指',
    'extra fingers': '多手指',
    'extra limbs': '多余肢体',
    'extra arms': '多余手臂',
    'extra legs': '多余腿部',
    'fused fingers': '手指粘连',
    'mutated hands': '畸形手',
    'long neck': '长脖子',
    'pointy chin': '尖下巴',
    'cropped': '画面裁切',
    'out of frame': '超出画框',
    'blurry': '模糊',
    'blurry background': '模糊背景',
    'watermark': '水印',
    'weibo watermark': '微博水印',
    'twitter username': '推特账号水印',
    'signature': '签名',
    'username': '用户名水印',
    'artist name': '画师名水印',
    'logo': '标志',
    'logo print': '标志印花',
    'text': '文字',
    'no text': '无文字',
    'english text': '英文文字',
    'chinese text': '中文文字',
    'speech bubble': '对话气泡',
    'error': '错误',
    'ugly': '丑陋',
    'duplicate': '重复',
    'morbid': '病态',
    'mutilated': '残缺',
    'deformed': '畸形',
    'disfigured': '毁容',
    'floral background': '花卉背景',
    'flower': '花朵',
    'censored': '有马赛克',
    'bar censor': '黑条打码',
    'mosaic censoring': '马赛克打码',
    '3d': '3D风格',
    'realistic': '写实风格',
    'sketch': '草图',
    'unfinished': '未完成',
    'monochrome': '单色',
    'greyscale': '灰度',
    'comic': '漫画分镜',
    '4koma': '四格漫画',
    'multiple views': '多视图',
    'character sheet': '设定集',

    // 常见正面画质 / 光影 / 构图
    'masterpiece': '杰作',
    'best quality': '最佳画质',
    'high quality': '高画质',
    'absurdres': '超高分辨率',
    'highres': '高分辨率',
    'very aesthetic': '极高美感',
    'aesthetic': '美感',
    'amazing quality': '惊艳画质',
    'detailed': '细节丰富',
    'detailed background': '精细背景',
    'intricate details': '精致细节',
    'cinematic lighting': '电影级光影',
    'volumetric lighting': '体积光',
    'dramatic lighting': '戏剧光影',
    'soft lighting': '柔和光照',
    'warm lighting': '暖色调光',
    'backlighting': '逆光',
    'rim light': '轮廓光',
    'lens flare': '镜头光晕',
    'depth of field': '景深虚化',
    'bokeh': '散景光斑',
    'ray tracing': '光线追踪',
    'moody atmosphere': '氛围感',
    'atmospheric': '氛围感',
    'dynamic angle': '动态视角',
    'dynamic pose': '动态姿势',
    'dutch angle': '倾斜构图',
    'from above': '俯视',
    'from below': '仰视',
    'from behind': '背影视角',
    'close-up': '特写',
    'portrait': '肖像',
    'upper body': '上半身',
    'cowboy shot': '七分身',
    'full body': '全身',
    'looking at viewer': '看着镜头',
    'looking away': '看向别处',
    'looking back': '回头看',

    // 常见人物 / 表情 / 动作 / 服饰
    '1girl': '单人女孩',
    '2girls': '两名女孩',
    '3girls': '三名女孩',
    '1boy': '单人男孩',
    '2boys': '两名男孩',
    'solo': '单人',
    'multiple girls': '多名女孩',
    'nsfw': '成人向',
    'sexually suggestive': '性暗示',
    'suggestive': '挑逗暗示',
    'empty eyes': '空洞眼神',
    'expressionless': '面无表情',
    'blush': '脸红',
    'smile': '微笑',
    'open mouth': '张嘴',
    'closed eyes': '闭眼',
    'tears': '眼泪',
    'crying': '哭泣',
    'heterochromia': '异色瞳',
    'salute': '敬礼',
    'sitting': '坐姿',
    'standing': '站姿',
    'lying': '躺姿',
    'on back': '仰躺',
    'on stomach': '趴着',
    'kneeling': '跪姿',
    'pantyhose': '连裤袜',
    'black pantyhose': '黑丝连裤袜',
    'white pantyhose': '白丝连裤袜',
    'thighhighs': '过膝袜',
    'no panties': '没穿内裤',
    'no pants': '没穿裤子',
    'no bra': '没穿内衣',
    'barefoot': '赤脚',
    'bare shoulders': '露肩',
    'school uniform': '校服',
    'sailor uniform': '水手服',
    'maid': '女仆装',
    'dress': '连衣裙',
    'white dress': '白裙',
    'swimsuit': '泳装',
    'bikini': '比基尼',
    'kimono': '和服',
    'hoodie': '连帽卫衣',
    'long hair': '长发',
    'short hair': '短发',
    'twintails': '双马尾',
    'ponytail': '马尾辫',
    'silver hair': '银发',
    'white hair': '白发',
    'black hair': '黑发',
    'blonde hair': '金发',
    'pink hair': '粉发',
    'blue hair': '蓝发',
    'red hair': '红发',
    'cat ears': '猫耳',
    'animal ears': '兽耳',
    'halo': '光环',
    'wings': '翅膀',
    'indoors': '室内',
    'outdoors': '室外',
    'night': '夜晚',
    'bedroom': '卧室',
    'sunset': '日落',
    'rain': '雨天',
    'snow': '下雪',
    'cherry blossoms': '樱花',
  };

  static void _ensureLoaded() {
    if (_loadedDisk) return;
    _loadedDisk = true;
    // 只加载非空有效缓存，丢弃旧版可能写入的空串
    Store.tagCnCache.forEach((k, v) {
      if (v.trim().isNotEmpty) _mem[k] = v.trim();
    });
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      if (_mem.length > 800) {
        final keys = _mem.keys.toList();
        for (int i = 0; i < keys.length - 700; i++) {
          _mem.remove(keys[i]);
        }
      }
      Store.setTagCnCache(Map<String, String>.from(_mem));
    });
  }

  static String _normKey(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// 同步读取内置词表或已缓存的中文翻译（0ms，无则返回 null）
  static String? peek(String rawTag) {
    _ensureLoaded();
    final key = _normKey(rawTag);
    if (key.isEmpty) return null;
    final b = _builtin[key];
    if (b != null) return b;
    final c = _mem[key];
    return (c != null && c.isNotEmpty) ? c : null;
  }

  /// 异步获取中文翻译（内置词典 -> 本地离线词典 -> 批量在线翻译 -> MyMemory 降级）
  static Future<String> translate(String rawTag) async {
    _ensureLoaded();
    final trimmed = rawTag.trim();
    if (trimmed.isEmpty) return '';
    if (_hasCjk.hasMatch(trimmed)) return '';
    if (trimmed.startsWith('__') && trimmed.endsWith('__')) return '';
    if (trimmed.contains('{') && trimmed.contains('|')) return '';

    final key = _normKey(trimmed);
    final b = _builtin[key];
    if (b != null) return b;

    final cached = _mem[key];
    if (cached != null && cached.isNotEmpty) return cached;

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final fut = _doTranslate(trimmed, key);
    _inFlight[key] = fut;
    try {
      return await fut;
    } finally {
      _inFlight.remove(key);
    }
  }

  static Future<String> _doTranslate(String raw, String cacheKey) async {
    String prefixCn = '';
    var clean = raw
        .replaceAll(RegExp(r'^-?\d+(?:\.\d+)?::'), '')
        .replaceAll('::', '')
        .replaceAll(RegExp(r'^[\{\[\(]+|[\}\]\)]+$'), '')
        .trim();

    final lower = clean.toLowerCase();
    if (lower.startsWith('artist:')) {
      prefixCn = '画师·';
      clean = clean.substring(7).trim();
    } else if (lower.startsWith('source#')) {
      prefixCn = '主动·';
      clean = clean.substring(7).trim();
    } else if (lower.startsWith('target#')) {
      prefixCn = '被动·';
      clean = clean.substring(7).trim();
    } else if (lower.startsWith('mutual#')) {
      prefixCn = '互相·';
      clean = clean.substring(7).trim();
    } else if (lower.startsWith('year ')) {
      final y = clean.substring(5).trim();
      final res = '$y年画风';
      _mem[cacheKey] = res;
      return res;
    }

    if (clean.isEmpty) return '';

    final cleanNorm = _normKey(clean);
    final b = _builtin[cleanNorm];
    if (b != null) {
      final full = '$prefixCn$b';
      _mem[cacheKey] = full;
      return full;
    }

    // 1. 本地内置 Danbooru 词典查询（100% 离线，零联网）
    final dictCn = await _lookupDict(clean);
    if (dictCn.isNotEmpty) {
      final full = '$prefixCn$dictCn';
      _mem[cacheKey] = full;
      _scheduleSave();
      return full;
    }

    // 画师 ID 不做机翻
    if (prefixCn == '画师·') {
      return '画师';
    }

    return '';
  }

  static Future<String> _lookupDict(String clean) async {
    final targetSpace = clean.toLowerCase().replaceAll('_', ' ').trim();
    final targetUnder = targetSpace.replaceAll(' ', '_');
    try {
      final res = await TagDictService.suggest(
        targetUnder,
        limit: 6,
      );
      for (final it in res) {
        final t = (it['tag'] ?? '')
            .toString()
            .toLowerCase()
            .replaceAll('_', ' ')
            .trim();
        final cn = (it['cn'] ?? '').toString().trim();
        if (cn.isEmpty) continue;
        if (t == targetSpace) return _shortenCn(cn);
      }
      // 兼容带括号皮肤/作品名：如 blue_poison_(shoal_beat)_(arknights) 查主词
      final parenIdx = targetUnder.indexOf('_(');
      if (parenIdx > 2) {
        final base = targetUnder.substring(0, parenIdx);
        final res2 = await TagDictService.suggest(
          base,
          limit: 4,
        );
        for (final it in res2) {
          final t = (it['tag'] ?? '')
              .toString()
              .toLowerCase()
              .replaceAll('_', ' ')
              .trim();
          final cn = (it['cn'] ?? '').toString().trim();
          if (cn.isNotEmpty && t == base.replaceAll('_', ' ')) {
            return _shortenCn(cn);
          }
        }
      }
    } catch (_) {}
    return '';
  }

  static String _shortenCn(String cn) {
    final first = cn
        .split(RegExp(r'[，,；;、/]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(2)
        .join('·');
    if (first.length > 16) return '${first.substring(0, 16)}…';
    return first;
  }
}
