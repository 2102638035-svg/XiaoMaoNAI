import 'dart:math';

/// Tag 语义类别，用于芯片着色区分
enum PromptCategory {
  artist,    // 画师 / 画风
  character, // 角色 / 人数
  quality,   // 画质 / 年份 / 修饰
  action,    // 动作 / 互动 / 表情
  wildcard,  // 随机分支 / 通配符
  general,   // 通用词条
}

/// 单个解析后的提示词芯片
class PromptToken {
  String text;
  double weight; // 1.0 为默认；!= 1.0 时输出 `1.2::text::`
  bool muted;    // 临时静音：序列化保留为 `/*...*/`，生图前自动剔除，绝不丢失

  PromptToken({
    required this.text,
    this.weight = 1.0,
    this.muted = false,
  });

  PromptCategory get category => PromptTools.classify(text);

  String _coreSyntax() {
    final t = text.trim();
    if (t.isEmpty) return '';
    if ((weight - 1.0).abs() < 0.01) return t;
    final wStr = weight.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '$wStr::$t::';
  }

  String toSyntax() {
    final core = _coreSyntax();
    if (core.isEmpty) return '';
    if (muted) return '/*$core*/';
    return core;
  }
}

/// 通配符/随机分支展开结果
class WildcardExpandResult {
  final String text;
  final List<String> picks;
  const WildcardExpandResult(this.text, this.picks);
}

/// NovelAI V4 / V4.5 提示词解析、清洗、语法校验与抽卡随机展开工具
class PromptTools {
  static final _rng = Random();

  /// 判断字符串是否被同一对开闭括号完整包裹（中途深度不归零）
  static bool _isSingleWrapped(String s, String open, String close) {
    if (s.length < 2 || !s.startsWith(open) || !s.endsWith(close)) return false;
    int depth = 0;
    for (int i = 0; i < s.length; i++) {
      if (s[i] == open) {
        depth++;
      } else if (s[i] == close) {
        depth--;
        if (depth == 0 && i < s.length - 1) return false;
      }
    }
    return depth == 0;
  }

  /// 将逗号分隔的提示词拆分为芯片列表（完整保留 `{a|b}`、`1.5::a, b::`、`/*muted*/` 不误切）
  static List<PromptToken> parseTokens(String raw) {
    final parts = _splitTopLevel(raw);
    final out = <PromptToken>[];
    final weightRe = RegExp(r'^(-?\d+(?:\.\d+)?)::(.*?)::$', dotAll: true);
    for (final p in parts) {
      var s = p.trim();
      if (s.isEmpty) continue;

      bool muted = false;
      if (s.startsWith('/*') && s.endsWith('*/') && s.length > 4) {
        muted = true;
        s = s.substring(2, s.length - 2).trim();
        if (s.isEmpty) continue;
      }

      final m = weightRe.firstMatch(s);
      if (m != null) {
        final w = double.tryParse(m.group(1)!) ?? 1.0;
        final inner = (m.group(2) ?? '').trim();
        if (inner.isNotEmpty) {
          out.add(PromptToken(text: inner, weight: w.clamp(-5.0, 5.0), muted: muted));
        }
        continue;
      }

      // 仅当整段被对称的同一对 `{}` 完整包裹且不含 `|` 时，才转为加权芯片
      if (!s.contains('|') && _isSingleWrapped(s, '{', '}')) {
        int depth = 0;
        var cur = s;
        while (_isSingleWrapped(cur, '{', '}')) {
          depth++;
          cur = cur.substring(1, cur.length - 1).trim();
        }
        if (cur.isNotEmpty && depth > 0) {
          final w = double.parse(pow(1.05, depth).toStringAsFixed(2));
          out.add(PromptToken(text: cur, weight: w.clamp(0.1, 3.0), muted: muted));
          continue;
        }
      }

      // 兼容旧版 [[tag]] 降权（仅整段对称包裹）
      if (_isSingleWrapped(s, '[', ']')) {
        int depth = 0;
        var cur = s;
        while (_isSingleWrapped(cur, '[', ']')) {
          depth++;
          cur = cur.substring(1, cur.length - 1).trim();
        }
        if (cur.isNotEmpty && depth > 0) {
          final w = double.parse(pow(0.95, depth).toStringAsFixed(2));
          out.add(PromptToken(text: cur, weight: w.clamp(0.1, 3.0), muted: muted));
          continue;
        }
      }

      out.add(PromptToken(text: s, muted: muted));
    }
    return out;
  }

  /// 将芯片列表还原为标准提示词（静音词条保留为 `/*...*/`）
  static String serializeTokens(List<PromptToken> tokens) {
    return tokens
        .map((t) => t.toSyntax())
        .where((s) => s.isNotEmpty)
        .join(', ');
  }

  /// 发送给生图后端前调用：彻底剔除所有 `/*...*/` 静音片段并整理多余逗号
  static String stripMuted(String raw) {
    if (!raw.contains('/*')) return raw;
    final parts = _splitTopLevel(raw);
    final active = <String>[];
    for (final p in parts) {
      final s = p.trim();
      if (s.isEmpty) continue;
      if (s.startsWith('/*') && s.endsWith('*/')) continue;
      active.add(s);
    }
    return active.join(', ');
  }

  /// 一键智能整理：在顶层拆分去重，绝不破坏 `{a|\nb}` 或 `1.5::a,\nb::` 内部结构
  static String smartClean(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n');
    final parts = _splitTopLevel(normalized, splitNewlines: true);
    final seen = <String>{};
    final out = <String>[];
    for (final p in parts) {
      final cleaned = p
          .replaceAll('\n', ' ')
          .trim()
          .replaceAll(RegExp(r'\s{2,}'), ' ');
      if (cleaned.isEmpty) continue;
      final key = cleaned.toLowerCase();
      if (seen.add(key)) {
        out.add(cleaned);
      }
    }
    return out.join(', ');
  }

  /// 检测未闭合的 `::`、`{}`、`[]`、`()` 与可疑语法，返回中文警告列表
  static List<String> validateSyntax(String raw) {
    final warnings = <String>[];
    final active = stripMuted(raw);
    if (active.trim().isEmpty) return warnings;

    final dcCount = '::'.allMatches(active).length;
    if (dcCount.isOdd) {
      warnings.add('存在未闭合的权重符号 "::"（当前共 $dcCount 个，建议成对出现）');
    }

    int curly = 0, square = 0, paren = 0;
    for (int i = 0; i < active.length; i++) {
      switch (active[i]) {
        case '{':
          curly++;
          break;
        case '}':
          curly--;
          break;
        case '[':
          square++;
          break;
        case ']':
          square--;
          break;
        case '(':
          paren++;
          break;
        case ')':
          paren--;
          break;
      }
    }
    if (curly != 0) warnings.add('花括号 "{ }" 未闭合（差值 $curly）');
    if (square != 0) warnings.add('方括号 "[ ]" 未闭合（差值 $square）');
    if (paren != 0) warnings.add('圆括号 "( )" 未闭合（差值 $paren）');
    return warnings;
  }

  /// 展开 `{选项A|选项B|选项C}` 随机分支与 `__通配符名__`（自动先剔除静音词条）
  static WildcardExpandResult expandWildcards(
    String raw,
    Map<String, List<String>> wildcards,
  ) {
    final cleanedRaw = stripMuted(raw);
    if (cleanedRaw.isEmpty) return const WildcardExpandResult('', []);
    final picks = <String>[];
    var out = cleanedRaw;

    // 1. 展开 __name__（最多 3 轮支持轻度嵌套）
    final wcRe = RegExp(r'__([^\s_,|{}]+)__');
    for (int round = 0; round < 3; round++) {
      bool changed = false;
      out = out.replaceAllMapped(wcRe, (m) {
        final name = m.group(1)!;
        final list = wildcards[name];
        if (list == null || list.isEmpty) return m.group(0)!;
        changed = true;
        final pick = list[_rng.nextInt(list.length)].trim();
        picks.add('$name→$pick');
        return pick;
      });
      if (!changed) break;
    }

    // 2. 展开 {a|b|c}（必须包含 | 才视为随机分支，以免误伤 NAI 的 {加权} 括号）
    final choiceRe = RegExp(r'\{([^{}]+\|[^{}]+)\}');
    for (int round = 0; round < 3; round++) {
      bool changed = false;
      out = out.replaceAllMapped(choiceRe, (m) {
        final options = m
            .group(1)!
            .split('|')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (options.isEmpty) return '';
        changed = true;
        final pick = options[_rng.nextInt(options.length)];
        picks.add(pick);
        return pick;
      });
      if (!changed) break;
    }

    return WildcardExpandResult(out, picks);
  }

  /// 按语义粗分类（用于芯片不同色彩高亮）
  static PromptCategory classify(String token) {
    final s = token.trim().toLowerCase();
    if (s.contains('__') || (s.contains('{') && s.contains('|'))) {
      return PromptCategory.wildcard;
    }
    if (s.startsWith('artist:') ||
        s.contains('artist:') ||
        s.startsWith('style:') ||
        s.contains('aesthetic') ||
        s.contains('anime style') ||
        s.contains('watercolor') ||
        s.contains('impasto')) {
      return PromptCategory.artist;
    }
    if (s.startsWith('source#') ||
        s.startsWith('target#') ||
        s.startsWith('mutual#') ||
        s.contains('smiling') ||
        s.contains('looking at') ||
        s.contains('holding') ||
        s.contains('sitting') ||
        s.contains('standing') ||
        s.contains('blush') ||
        s.contains('hugging')) {
      return PromptCategory.action;
    }
    if (s == '1girl' ||
        s == '1boy' ||
        s == '2girls' ||
        s == '2boys' ||
        s == 'solo' ||
        s.contains('girl') ||
        s.contains('boy') ||
        (s.contains('(') && s.contains(')'))) {
      return PromptCategory.character;
    }
    if (s.contains('masterpiece') ||
        s.contains('best quality') ||
        s.contains('absurdres') ||
        s.contains('highres') ||
        s.contains('year 20') ||
        s.contains('lighting') ||
        s.contains('no text')) {
      return PromptCategory.quality;
    }
    return PromptCategory.general;
  }

  /// 顶层逗号拆分：忽略 `{...}`、`(...)`、`[...]`、`/*...*/` 及成对 `w::...::` 内部的逗号
  /// 若存在未闭合的单 `::`，不会吞掉后续全部词条
  static List<String> _splitTopLevel(String raw, {bool splitNewlines = false}) {
    final res = <String>[];
    final buf = StringBuffer();
    int curly = 0, square = 0, paren = 0;
    bool inWeightBlock = false;
    bool inComment = false;

    for (int i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (!inComment && ch == '/' && i + 1 < raw.length && raw[i + 1] == '*') {
        final closeIdx = raw.indexOf('*/', i + 2);
        if (closeIdx != -1) {
          inComment = true;
          buf.write('/*');
          i++;
          continue;
        }
      }
      if (inComment && ch == '*' && i + 1 < raw.length && raw[i + 1] == '/') {
        inComment = false;
        buf.write('*/');
        i++;
        continue;
      }
      if (!inComment && ch == ':' && i + 1 < raw.length && raw[i + 1] == ':') {
        if (inWeightBlock) {
          inWeightBlock = false;
        } else if (raw.indexOf('::', i + 2) != -1) {
          inWeightBlock = true;
        }
        buf.write('::');
        i++;
        continue;
      }
      if (!inComment) {
        if (ch == '{') curly++;
        if (ch == '}' && curly > 0) curly--;
        if (ch == '[') square++;
        if (ch == ']' && square > 0) square--;
        if (ch == '(') paren++;
        if (ch == ')' && paren > 0) paren--;
      }

      final isTop = curly == 0 &&
          square == 0 &&
          paren == 0 &&
          !inWeightBlock &&
          !inComment;
      final isSep = ch == ',' ||
          ch == '，' ||
          ch == '；' ||
          (splitNewlines && ch == '\n');

      if (isSep && isTop) {
        res.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) res.add(buf.toString());
    return res;
  }
}
