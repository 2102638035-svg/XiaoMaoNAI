import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 本地小仓库：Token、昵称、上次用的尺寸等
///
/// 设计成「拿不到存储也不崩」：_sp 允许为 null，读不到就给默认值，
/// 写不进去就静默放弃。宁可少记一点，也不能让首屏变灰屏。
class Store {
  static SharedPreferences? _sp;

  static Future<void> init() async {
    try {
      _sp = await SharedPreferences.getInstance();
    } catch (_) {
      _sp = null;
    }
  }

  static bool get ready => _sp != null;

  static String? get token => _sp?.getString('token');
  static Future<void> setToken(String? v) async {
    final sp = _sp;
    if (sp == null) return;
    try {
      if (v == null || v.isEmpty) {
        await sp.remove('token');
      } else {
        await sp.setString('token', v);
      }
    } catch (_) {}
  }

  static String get nickname => _sp?.getString('nickname') ?? '';
  static Future<void> setNickname(String v) async {
    try {
      await _sp?.setString('nickname', v);
    } catch (_) {}
  }

  static String get uid => _sp?.getString('uid') ?? '';
  static Future<void> setUid(String v) async {
    try {
      await _sp?.setString('uid', v);
    } catch (_) {}
  }

  static int get width => _sp?.getInt('w') ?? 832;
  static int get height => _sp?.getInt('h') ?? 1216;
  static Future<void> setSize(int w, int h) async {
    try {
      await _sp?.setInt('w', w);
      await _sp?.setInt('h', h);
    } catch (_) {}
  }

  static int get steps => _sp?.getInt('steps') ?? 28;
  static Future<void> setSteps(int v) async {
    try {
      await _sp?.setInt('steps', v);
    } catch (_) {}
  }

  static String get sampler => _sp?.getString('sampler') ?? 'k_euler';
  static Future<void> setSampler(String v) async {
    try {
      await _sp?.setString('sampler', v);
    } catch (_) {}
  }

  static String get model => _sp?.getString('model') ?? '';
  static Future<void> setModel(String v) async {
    try {
      await _sp?.setString('model', v);
    } catch (_) {}
  }

  /// 0 跟随系统 / 1 浅色 / 2 深色
  static int get themeMode => _sp?.getInt('themeMode') ?? 0;
  static Future<void> setThemeMode(int v) async {
    try {
      await _sp?.setInt('themeMode', v);
    } catch (_) {}
  }

  /// 是否启用 Studio 光学毛玻璃新版 UI（默认 true，随时可切回经典原版）
  static bool get studioUi => _sp?.getBool('studioUi') ?? true;
  static Future<void> setStudioUi(bool v) async {
    try {
      await _sp?.setBool('studioUi', v);
    } catch (_) {}
  }

  /// 用户自带的 NovelAI 原生 Token（混淆后存本机）
  static String get naiToken => _deobf(_sp?.getString('naiToken') ?? '');
  static Future<void> setNaiToken(String v) async {
    try {
      await _sp?.setString('naiToken', _obf(v.trim()));
    } catch (_) {}
  }

  /// 自定义 NovelAI 出图反代基址（留空走官方 https://image.novelai.net）
  static String get naiImageBase => _sp?.getString('naiImageBase') ?? '';
  static Future<void> setNaiImageBase(String v) async {
    try {
      await _sp?.setString('naiImageBase', v.trim());
    } catch (_) {}
  }

  /// 自定义 NovelAI 账号查询反代基址（留空走官方 https://api.novelai.net）
  static String get naiAccountBase => _sp?.getString('naiAccountBase') ?? '';
  static Future<void> setNaiAccountBase(String v) async {
    try {
      await _sp?.setString('naiAccountBase', v.trim());
    } catch (_) {}
  }

  /// 本地预设列表（替代原服务端 user_presets）
  static List<Map<String, dynamic>> get localPresets {
    final raw = _sp?.getString('local_presets_v1') ?? '';
    if (raw.isEmpty) {
      return [
        {
          'id': 1,
          'name': 'NAI V4.5 / V5 通用精致起手',
          'content': 'masterpiece, best quality, absurdres, very aesthetic, detailed lighting',
          'negative': 'lowres, bad anatomy, bad hands, text, error, missing fingers, extra digit, fewer digits, cropped, worst quality, low quality, jpeg artifacts, signature, watermark, username, blurry',
        },
        {
          'id': 2,
          'name': '厚涂光影氛围',
          'content': 'impasto, painterly, cinematic lighting, rich texture, dramatic shadows, atmospheric',
          'negative': 'flat color, simple background, lowres, worst quality',
        },
      ];
    }
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> setLocalPresets(List<Map<String, dynamic>> list) async {
    try {
      await _sp?.setString('local_presets_v1', jsonEncode(list));
    } catch (_) {}
  }

  /// 本地出图历史记录（纯本地持久化，与本地图库双向联动）
  static List<Map<String, dynamic>> get localHistory {
    final raw = _sp?.getString('local_history_v1') ?? '';
    if (raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> addLocalHistory(Map<String, dynamic> entry) async {
    final list = localHistory;
    list.insert(0, entry);
    if (list.length > 500) {
      list.removeRange(500, list.length);
    }
    try {
      await _sp?.setString('local_history_v1', jsonEncode(list));
    } catch (_) {}
  }

  static Future<void> setLocalHistory(List<Map<String, dynamic>> list) async {
    try {
      await _sp?.setString('local_history_v1', jsonEncode(list));
    } catch (_) {}
  }

  // ---- 出图页的其他偏好，顺手记一下 ----

  static String get noise => _sp?.getString('noise') ?? 'native';
  static Future<void> setNoise(String v) async {
    try {
      await _sp?.setString('noise', v);
    } catch (_) {}
  }

  static String get wmPos => _sp?.getString('wmPos') ?? 'br';
  static Future<void> setWmPos(String v) async {
    try {
      await _sp?.setString('wmPos', v);
    } catch (_) {}
  }

  static String get wmStyle => _sp?.getString('wmStyle') ?? 'seal';
  static Future<void> setWmStyle(String v) async {
    try {
      await _sp?.setString('wmStyle', v);
    } catch (_) {}
  }

  static String get preset => _sp?.getString('preset') ?? '';
  static Future<void> setPreset(String v) async {
    try {
      await _sp?.setString('preset', v);
    } catch (_) {}
  }

  static int get userPresetId => _sp?.getInt('userPresetId') ?? 0;
  static Future<void> setUserPresetId(int v) async {
    try {
      await _sp?.setInt('userPresetId', v);
    } catch (_) {}
  }

  /// 预设拼接位置：prepend 前置 / append 后置
  static String get presetMode {
    final v = _sp?.getString('presetMode') ?? 'prepend';
    return v == 'append' ? 'append' : 'prepend';
  }

  static Future<void> setPresetMode(String v) async {
    try {
      await _sp?.setString('presetMode', v == 'append' ? 'append' : 'prepend');
    } catch (_) {}
  }

  // ---- 输入框与画布高度 ----

  static int get promptLines => _sp?.getInt('promptLines') ?? 4;
  static Future<void> setPromptLines(int v) async {
    try {
      await _sp?.setInt('promptLines', v);
    } catch (_) {}
  }

  /// 手机端出图画布自定义高度（0 表示按屏幕比例自动）
  static double get canvasHeight => _sp?.getDouble('canvasHeight') ?? 0.0;
  static Future<void> setCanvasHeight(double v) async {
    try {
      await _sp?.setDouble('canvasHeight', v);
    } catch (_) {}
  }

  static int get negLines => _sp?.getInt('negLines') ?? 2;
  static Future<void> setNegLines(int v) async {
    try {
      await _sp?.setInt('negLines', v);
    } catch (_) {}
  }

  // ---- 参数区是否展开 ----

  static bool get paramsOpen => _sp?.getBool('paramsOpen') ?? false;
  static Future<void> setParamsOpen(bool v) async {
    try {
      await _sp?.setBool('paramsOpen', v);
    } catch (_) {}
  }

  // ---- 提示词正文与 CFG ----

  static String get prompt => _sp?.getString('prompt') ?? '';
  static Future<void> setPrompt(String v) async {
    try {
      await _sp?.setString('prompt', v);
    } catch (_) {}
  }

  static String get negative => _sp?.getString('negative') ?? '';
  static Future<void> setNegative(String v) async {
    try {
      await _sp?.setString('negative', v);
    } catch (_) {}
  }

  static double get scale => _sp?.getDouble('scale') ?? 6;
  static Future<void> setScale(double v) async {
    try {
      await _sp?.setDouble('scale', v);
    } catch (_) {}
  }
  // ---- 用户自带水印 ----

  static bool get wmCustomOn => _sp?.getBool('wmCustomOn') ?? false;
  static Future<void> setWmCustomOn(bool v) async {
    try {
      await _sp?.setBool('wmCustomOn', v);
    } catch (_) {}
  }

  static double get wmCustomOpacity => _sp?.getDouble('wmCustomOpacity') ?? 0.75;
  static Future<void> setWmCustomOpacity(double v) async {
    try {
      await _sp?.setDouble('wmCustomOpacity', v);
    } catch (_) {}
  }

  static double get wmCustomScale => _sp?.getDouble('wmCustomScale') ?? 0.22;
  static Future<void> setWmCustomScale(double v) async {
    try {
      await _sp?.setDouble('wmCustomScale', v);
    } catch (_) {}
  }

  static int get wmCustomPos => _sp?.getInt('wmCustomPos') ?? 0;
  static Future<void> setWmCustomPos(int v) async {
    try {
      await _sp?.setInt('wmCustomPos', v);
    } catch (_) {}
  }
  // ---- 本地组合库 ----

  static String get comboJson => _sp?.getString('comboJson') ?? '';
  static Future<void> setComboJson(String v) async {
    try {
      await _sp?.setString('comboJson', v);
    } catch (_) {}
  }

  static String get annDismissedId => _sp?.getString('annDismissedId') ?? '';
  static Future<void> setAnnDismissedId(String v) async {
    try {
      await _sp?.setString('annDismissedId', v);
    } catch (_) {}
  }
  // ---- 开屏只弹一次 ----

  static bool get splashSeen => _sp?.getBool('splashSeen') ?? false;
  static Future<void> setSplashSeen(bool v) async {
    try {
      await _sp?.setBool('splashSeen', v);
    } catch (_) {}
  }
  // ---- 流式预览（默认关，容易失败）----

  static bool get useStream => _sp?.getBool('useStream') ?? false;
  static Future<void> setUseStream(bool v) async {
    try {
      await _sp?.setBool('useStream', v);
    } catch (_) {}
  }

  // ===== 自带 OpenAI 兼容接口（2026-11-23）=====
  static const String _obfKey = 'xm2026ownapi';

  /// Key 简单混淆后存本地（不是加密，只是别让人一眼看到）
  static String _obf(String raw) {
    if (raw.isEmpty) return '';
    final k = utf8.encode(_obfKey);
    final b = utf8.encode(raw);
    for (var i = 0; i < b.length; i++) {
      b[i] = b[i] ^ k[i % k.length];
    }
    return base64Encode(b);
  }

  static String _deobf(String enc) {
    if (enc.isEmpty) return '';
    try {
      final b = base64Decode(enc);
      final k = utf8.encode(_obfKey);
      for (var i = 0; i < b.length; i++) {
        b[i] = b[i] ^ k[i % k.length];
      }
      return utf8.decode(b);
    } catch (_) {
      return '';
    }
  }

  static bool get ownApiOn => _sp?.getBool('ownApiOn') ?? false;
  static bool get guestMode => _sp?.getBool('guestMode') ?? false;
  static bool get tagDictWifiOnly => _sp?.getBool('tagDictWifiOnly') ?? true;
  static String get saveDir => _sp?.getString('saveDir') ?? '';
  static bool get autoSaveDesktop => _sp?.getBool('autoSaveDesktop') ?? false;
  static String get adminPassword => _deobf(_sp?.getString('adminPwd') ?? '');
  static String get ownApiUrl => _sp?.getString('ownApiUrl') ?? '';

  static Future<void> setAdminPassword(String v) async {
    try {
      await _sp?.setString('adminPwd', _obf(v.trim()));
    } catch (_) {}
  }

  static Future<void> setSaveDir(String v) async {
    try {
      await _sp?.setString('saveDir', v.trim());
    } catch (_) {}
  }

  static Future<void> setAutoSaveDesktop(bool v) async {
    try {
      await _sp?.setBool('autoSaveDesktop', v);
    } catch (_) {}
  }

  static Future<void> setGuestMode(bool v) async {
    try {
      await _sp?.setBool('guestMode', v);
    } catch (_) {}
  }

  static Future<void> setTagDictWifiOnly(bool v) async {
    try {
      await _sp?.setBool('tagDictWifiOnly', v);
    } catch (_) {}
  }
  static String get ownApiKey => _deobf(_sp?.getString('ownApiKey') ?? '');
  static String get ownApiModel => _sp?.getString('ownApiModel') ?? '';
  static bool get ownApiPass => _sp?.getBool('ownApiPass') ?? false;

  static Future<void> setOwnApiOn(bool v) async {
    try {
      await _sp?.setBool('ownApiOn', v);
    } catch (_) {}
  }

  static Future<void> setOwnApiUrl(String v) async {
    try {
      await _sp?.setString('ownApiUrl', v);
    } catch (_) {}
  }

  static Future<void> setOwnApiKey(String v) async {
    try {
      await _sp?.setString('ownApiKey', _obf(v));
    } catch (_) {}
  }

  static Future<void> setOwnApiModel(String v) async {
    try {
      await _sp?.setString('ownApiModel', v);
    } catch (_) {}
  }

  static Future<void> setOwnApiPass(bool v) async {
    try {
      await _sp?.setBool('ownApiPass', v);
    } catch (_) {}
  }

  // ===== v3.0.0 图库收藏 / 词典收藏 / 个人词包 / 自定义通配符 =====

  static Set<String> get favoriteImageIds {
    final list = _sp?.getStringList('v3_fav_img_ids');
    return list == null ? <String>{} : list.toSet();
  }

  static Future<bool> toggleFavoriteImage(String id) async {
    final s = favoriteImageIds;
    final added = !s.contains(id);
    if (added) {
      s.add(id);
    } else {
      s.remove(id);
    }
    try {
      await _sp?.setStringList('v3_fav_img_ids', s.toList());
    } catch (_) {}
    return added;
  }

  static List<Map<String, dynamic>> get codexFavorites {
    final raw = _sp?.getString('v3_codex_favs') ?? '';
    if (raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> toggleCodexFavorite(Map<String, dynamic> item) async {
    final key = (item['id'] ?? item['prompt'] ?? item['title'] ?? '').toString();
    if (key.isEmpty) return false;
    final list = codexFavorites;
    final idx = list.indexWhere(
      (e) => (e['id'] ?? e['prompt'] ?? e['title'] ?? '').toString() == key,
    );
    final added = idx < 0;
    if (added) {
      list.insert(0, item);
    } else {
      list.removeAt(idx);
    }
    try {
      await _sp?.setString('v3_codex_favs', jsonEncode(list));
    } catch (_) {}
    return added;
  }

  static List<Map<String, String>> get promptSnippets {
    final raw = _sp?.getString('v3_prompt_snippets') ?? '';
    if (raw.isEmpty) {
      return [
        {
          'name': '精致二次元起手式',
          'prompt': 'masterpiece, best quality, absurdres, very aesthetic, detailed lighting',
          'negative': 'lowres, bad anatomy, bad hands, text, error, worst quality, jpeg artifacts',
        },
        {
          'name': '电影感逆光氛围',
          'prompt': 'cinematic lighting, backlighting, lens flare, depth of field, atmospheric',
          'negative': '',
        },
      ];
    }
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v.toString())))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> setPromptSnippets(List<Map<String, String>> list) async {
    try {
      await _sp?.setString('v3_prompt_snippets', jsonEncode(list));
    } catch (_) {}
  }

  static Map<String, List<String>> get customWildcards {
    final raw = _sp?.getString('v3_wildcards') ?? '';
    if (raw.isEmpty) {
      return {
        '发色': ['silver hair', 'blonde hair', 'black hair', 'pink hair', 'blue hair', 'red hair'],
        '瞳色': ['blue eyes', 'red eyes', 'golden eyes', 'purple eyes', 'green eyes'],
        '光影': ['cinematic lighting', 'sunlight', 'moonlight', 'neon lights', 'warm lighting'],
        '服装': ['school uniform', 'white dress', 'maid', 'hoodie', 'kimono', 'cyberpunk outfit'],
      };
    }
    try {
      final m = jsonDecode(raw) as Map;
      return m.map(
        (k, v) => MapEntry(
          k.toString(),
          (v as List).map((x) => x.toString()).where((x) => x.trim().isNotEmpty).toList(),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  static Future<void> setCustomWildcards(Map<String, List<String>> map) async {
    try {
      await _sp?.setString('v3_wildcards', jsonEncode(map));
    } catch (_) {}
  }

  /// 是否在出图页显示「词包与随机通配符」入口（默认关闭，可在设置页开启）
  static bool get showPromptSnippets =>
      _sp?.getBool('v3_show_snippets') ?? false;
  static Future<void> setShowPromptSnippets(bool v) async {
    try {
      await _sp?.setBool('v3_show_snippets', v);
    } catch (_) {}
  }

  /// 自动翻译 Tag 中文缓存（减少重复网络请求）
  static Map<String, String> get tagCnCache {
    final raw = _sp?.getString('v3_tag_cn_cache') ?? '';
    if (raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map;
      return m.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  static Future<void> setTagCnCache(Map<String, String> map) async {
    try {
      await _sp?.setString('v3_tag_cn_cache', jsonEncode(map));
    } catch (_) {}
  }

  /// 是否已经看过游戏式分步新手引导（仅新用户首次自动提示，随时可手动重播）
  static bool get tourSeen => _sp?.getBool('v3_tour_seen') ?? false;
  static Future<void> setTourSeen(bool v) async {
    try {
      await _sp?.setBool('v3_tour_seen', v);
    } catch (_) {}
  }
}
