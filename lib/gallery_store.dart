import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

/// 图库单条记录（合并服务器实时列表 + 本地持久化索引 + 本地 imgcache 存量缓存）
class GalleryEntry {
  final String id;
  final String url;
  final String thumb;
  final String? localFullPath;
  final String? localThumbPath;
  final int createdAt; // Unix 秒级时间戳
  final String prompt;
  final Map<String, dynamic> params;
  final bool fromServer;

  const GalleryEntry({
    required this.id,
    required this.url,
    required this.thumb,
    this.localFullPath,
    this.localThumbPath,
    required this.createdAt,
    required this.prompt,
    required this.params,
    required this.fromServer,
  });

  DateTime get createdDate =>
      DateTime.fromMillisecondsSinceEpoch(createdAt * 1000);

  String get dayKey => GalleryStore.dayKeyOfDate(createdDate);

  bool get hasLocalCache =>
      (localFullPath != null && localFullPath!.isNotEmpty) ||
      (localThumbPath != null && localThumbPath!.isNotEmpty);

  /// 网格缩略图显示用：有本地缩略图用本地缩略图，其次本地原图，否则走服务器 thumb/url
  String get displayThumbUrl => thumb.isNotEmpty ? thumb : url;
  String? get displayThumbLocal => localThumbPath ?? localFullPath;

  /// 全屏大图显示用：优先原图，过期降级到缩略图
  String get displayFullUrl => url.isNotEmpty ? url : thumb;
  String? get displayFullLocal => localFullPath;
  String? get displayFallbackLocal => localThumbPath;

  Map<String, dynamic> toIndexJson() => {
        'id': id,
        if (url.isNotEmpty) 'url': url,
        if (thumb.isNotEmpty) 'thumb': thumb,
        'time': createdAt,
        if (prompt.isNotEmpty) 'prompt': prompt,
        if (params.isNotEmpty) 'params': params,
      };
}

/// 按天分组结构
class DayGroup<T> {
  final String dayKey; // YYYY-MM-DD
  final String label; // 今天 · 12月5日
  final String shortLabel; // 今天 / 昨天 / 12/03
  final List<T> items;

  const DayGroup({
    required this.dayKey,
    required this.label,
    required this.shortLabel,
    required this.items,
  });
}

/// 图库本地索引与按天分组管理
///
/// 解决「服务器 3 天自动清理旧图，但手机本地已经缓存了 1GB+ 图片却显示不出来」的问题：
/// 1. 每次从服务器拉到图库清单后，合并持久化到 `gallery_index.json`（不设数量上限）
/// 2. 每次加载图库时，自动扫描 `imgcache/` 目录下所有历史缓存图片（排除画风预览等非图库缓存）
/// 3. 将「服务器最新列表 + 本地索引 + 存量扫描缓存」按归一化 ID 去重合并
/// 4. 按生成日期（天）倒序分组，供图库页按天分类浏览
class GalleryStore {
  static final RegExp _cacheNameRe =
      RegExp(r'^v2__(img|thumb)_(.+)_(\d+)\.img$');
  static final RegExp _tsInBodyRe = RegExp(r'(?:^|_)([12]\d{9})(?:_|\.)');
  static Future<void> _writeChain = Future<void>.value();
  static final math.Random _rng = math.Random();

  static Future<File> _indexFile() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}gallery_index.json');
  }

  /// 从 imgcache 缓存文件名提取 `(kind: 'img'|'thumb', body)`
  /// 非图库图片（如 `/api/style_preview`）返回 null。
  static ({String kind, String body})? extractCacheIdentity(String fileName) {
    final m = _cacheNameRe.firstMatch(fileName);
    if (m == null) return null;
    final kind = m.group(1)!;
    final body = m.group(2)!;
    if (body.isEmpty) return null;
    return (kind: kind, body: body);
  }

  static String _keyOf(String url) {
    final clean =
        url.split('?').first.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return 'v2_$clean';
  }

  static Future<Directory> _cacheDir() async {
    final root = await getApplicationSupportDirectory();
    final d = Directory('${root.path}${Platform.pathSeparator}imgcache');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// 把服务器路径（`/img/...` 或 `/thumb/...`）归一化为与 imgcache 一致的主键
  static String normalizeServerPath(String path) {
    if (path.isEmpty) return '';
    final key = _keyOf(path);
    final id = extractCacheIdentity(key);
    if (id != null) return id.body;
    return path;
  }

  /// 从缓存体文件名里提取 10 位 Unix 秒级时间戳（如 `u_xxx_1764000000_1234.png`）
  static int? extractTimestampFromBody(String body) {
    final matches = _tsInBodyRe.allMatches(body).toList();
    if (matches.isEmpty) return null;
    // 取最后一个合法时间戳（通常文件名在用户ID后面）
    for (var i = matches.length - 1; i >= 0; i--) {
      final raw = int.tryParse(matches[i].group(1) ?? '');
      if (raw != null && raw >= 1577836800 && raw <= 2524608000) {
        return raw;
      }
    }
    return null;
  }

  /// 兼容解析各种时间戳字段（秒、毫秒、数字串、日期字符串）
  static int parseTimestamp(dynamic raw, {int fallback = 0}) {
    if (raw == null) return fallback;
    if (raw is int) {
      return raw > 100000000000 ? raw ~/ 1000 : raw;
    }
    if (raw is double) {
      final v = raw.toInt();
      return v > 100000000000 ? v ~/ 1000 : v;
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return fallback;
    final n = num.tryParse(s);
    if (n != null) {
      final v = n.toInt();
      return v > 100000000000 ? v ~/ 1000 : v;
    }
    final dt = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    if (dt != null) return dt.millisecondsSinceEpoch ~/ 1000;
    return fallback;
  }

  static Map<String, dynamic> _parseParams(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final v = jsonDecode(raw);
        if (v is Map) return Map<String, dynamic>.from(v);
      } catch (_) {}
    }
    return const {};
  }

  static Future<Map<String, Map<String, dynamic>>> _readIndex(
      File indexFile) async {
    try {
      if (!await indexFile.exists()) return {};
      final raw = jsonDecode(await indexFile.readAsString());
      if (raw is! List) return {};
      final out = <String, Map<String, dynamic>>{};
      for (final e in raw) {
        if (e is Map) {
          final m = Map<String, dynamic>.from(e);
          final id = (m['id'] ?? '').toString();
          if (id.isNotEmpty) out[id] = m;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _writeIndex(
      File indexFile, List<GalleryEntry> entries) {
    final list = entries.map((e) => e.toIndexJson()).toList();
    final payload = jsonEncode(list);
    final next = _writeChain.then((_) async {
      final suffix =
          '${DateTime.now().microsecondsSinceEpoch}_${_rng.nextInt(1 << 30)}';
      final tmp = File('${indexFile.path}.$suffix.tmp');
      try {
        await tmp.writeAsString(payload, flush: true);
        if (await indexFile.exists()) {
          await indexFile.delete();
        }
        await tmp.rename(indexFile.path);
      } catch (_) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  /// 扫描指定缓存目录，找出所有已缓存的图库图片（自动将同图的原图与缩略图配对）
  static Future<Map<String, _ScannedCache>> _scanCacheDir(Directory dir) async {
    final map = <String, _ScannedCache>{};
    if (!await dir.exists()) return map;
    try {
      await for (final ent in dir.list(followLinks: false)) {
        if (ent is! File) continue;
        final name = ent.path.split(Platform.pathSeparator).last;
        final id = extractCacheIdentity(name);
        if (id == null) continue;
        final cur = map.putIfAbsent(id.body, () => _ScannedCache());
        if (id.kind == 'img') {
          cur.fullPath = ent.path;
        } else {
          cur.thumbPath = ent.path;
        }
        if (cur.ts == 0) {
          final fromName = extractTimestampFromBody(id.body);
          if (fromName != null) {
            cur.ts = fromName;
          } else {
            try {
              cur.ts = (await ent.stat()).modified.millisecondsSinceEpoch ~/ 1000;
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return map;
  }

  /// 合并「服务器列表 + 本地索引 + 本地 imgcache 存量文件」，不设数量上限
  static Future<List<GalleryEntry>> loadMerged({
    List<Map<String, dynamic>>? serverItems,
    Directory? cacheDirOverride,
    File? indexFileOverride,
  }) async {
    final cacheDir = cacheDirOverride ?? await _cacheDir();
    final idxFile = indexFileOverride ?? await _indexFile();

    final scanned = await _scanCacheDir(cacheDir);
    final savedIndex = await _readIndex(idxFile);

    final merged = <String, _MutableEntry>{};

    // 1. 先载入本地索引中保留的历史条目
    for (final e in savedIndex.entries) {
      final id = e.key;
      final m = e.value;
      final url = (m['url'] ?? '').toString();
      final thumb = (m['thumb'] ?? '').toString();
      final ts = parseTimestamp(m['time']);
      merged[id] = _MutableEntry(
        id: id,
        url: url,
        thumb: thumb,
        createdAt: ts,
        prompt: (m['prompt'] ?? '').toString(),
        params: _parseParams(m['params']),
        fromServer: false,
      );
    }

    // 2. 用本次服务器返回的最新列表更新/补充
    if (serverItems != null) {
      for (final m in serverItems) {
        final url = (m['url'] ?? '').toString();
        final thumb = (m['thumb'] ?? '').toString();
        final id = normalizeServerPath(url.isNotEmpty ? url : thumb);
        if (id.isEmpty) continue;
        final ts = parseTimestamp(
          m['time'] ?? m['created_at'],
          fallback: extractTimestampFromBody(id) ??
              (DateTime.now().millisecondsSinceEpoch ~/ 1000),
        );
        final prompt = (m['prompt'] ?? '').toString();
        final params = _parseParams(m['params']);
        final prev = merged[id];
        if (prev == null) {
          merged[id] = _MutableEntry(
            id: id,
            url: url,
            thumb: thumb,
            createdAt: ts,
            prompt: prompt,
            params: params,
            fromServer: true,
          );
        } else {
          if (url.isNotEmpty) prev.url = url;
          if (thumb.isNotEmpty) prev.thumb = thumb;
          if (ts > 0) prev.createdAt = ts;
          if (prompt.isNotEmpty) prev.prompt = prompt;
          if (params.isNotEmpty) prev.params = params;
          prev.fromServer = true;
        }
      }
    }

    // 3. 把本地 imgcache 里扫出来的存量老图全部捞出来并关联本地路径
    for (final e in scanned.entries) {
      final id = e.key;
      final sc = e.value;
      final cur = merged[id];
      if (cur == null) {
        merged[id] = _MutableEntry(
          id: id,
          url: '',
          thumb: '',
          localFullPath: sc.fullPath,
          localThumbPath: sc.thumbPath,
          createdAt: sc.ts,
          prompt: '',
          params: const {},
          fromServer: false,
        );
      } else {
        cur.localFullPath = sc.fullPath;
        cur.localThumbPath = sc.thumbPath;
        if (cur.createdAt <= 0 && sc.ts > 0) {
          cur.createdAt = sc.ts;
        }
      }
    }

    // 4. 过滤：仅保留「服务器还存在」或「本地缓存文件还存在」的条目（防止显示死图）
    //    若本次 serverItems 为 null（断网离线），只保留本地有缓存的条目。
    final result = <GalleryEntry>[];
    for (final e in merged.values) {
      final hasLocal = (e.localFullPath != null && e.localFullPath!.isNotEmpty) ||
          (e.localThumbPath != null && e.localThumbPath!.isNotEmpty);
      if (!e.fromServer && !hasLocal) continue;
      final ts = e.createdAt > 0
          ? e.createdAt
          : (extractTimestampFromBody(e.id) ?? 0);
      result.add(GalleryEntry(
        id: e.id,
        url: e.url,
        thumb: e.thumb,
        localFullPath: e.localFullPath,
        localThumbPath: e.localThumbPath,
        createdAt: ts,
        prompt: e.prompt,
        params: e.params,
        fromServer: e.fromServer,
      ));
    }

    // 5. 按生成时间倒序排列（最新的在最前）
    result.sort((a, b) {
      final c = b.createdAt.compareTo(a.createdAt);
      if (c != 0) return c;
      return b.id.compareTo(a.id);
    });

    // 6. 仅在在线拉取到服务器列表时持久化全量索引；离线时不覆写以免抹掉历史 prompt
    if (serverItems != null) {
      await _writeIndex(idxFile, result);
    }
    return result;
  }

  /// 生成 YYYY-MM-DD 日期键
  static String dayKeyOfDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// 格式化日期分组标题（如 `今天 · 12月5日`）与短标签（如 `今天` / `12/03`）
  static ({String label, String shortLabel}) formatDayKey(
    String dayKey, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final parts = dayKey.split('-');
    if (parts.length != 3) {
      return (label: dayKey, shortLabel: dayKey);
    }
    final y = int.tryParse(parts[0]) ?? 1970;
    final m = int.tryParse(parts[1]) ?? 1;
    final d = int.tryParse(parts[2]) ?? 1;
    if (y <= 1971) {
      return (label: '更早缓存', shortLabel: '更早');
    }
    final today = DateTime(ref.year, ref.month, ref.day);
    final target = DateTime(y, m, d);
    final diff = today.difference(target).inDays;

    if (diff == 0) {
      return (label: '今天 · $m月$d日', shortLabel: '今天');
    }
    if (diff == 1) {
      return (label: '昨天 · $m月$d日', shortLabel: '昨天');
    }
    if (diff == 2) {
      return (label: '前天 · $m月$d日', shortLabel: '前天');
    }
    if (y == ref.year) {
      return (
        label: '$m月$d日',
        shortLabel: '$m/$d',
      );
    }
    return (
      label: '$y年$m月$d日',
      shortLabel: '${y % 100}/$m/$d',
    );
  }

  /// 通用按生成天数分组（保留原倒序）
  static List<DayGroup<T>> groupByDay<T>(
    List<T> items,
    DateTime Function(T) getDate, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final map = <String, List<T>>{};
    for (final it in items) {
      final dt = getDate(it);
      final key = dt.year <= 1971 ? '0000-00-00' : dayKeyOfDate(dt);
      map.putIfAbsent(key, () => <T>[]).add(it);
    }
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return keys.map((k) {
      final fmt = formatDayKey(k, now: ref);
      return DayGroup<T>(
        dayKey: k,
        label: fmt.label,
        shortLabel: fmt.shortLabel,
        items: map[k]!,
      );
    }).toList();
  }
}

class _ScannedCache {
  String? fullPath;
  String? thumbPath;
  int ts = 0;
}

class _MutableEntry {
  final String id;
  String url;
  String thumb;
  String? localFullPath;
  String? localThumbPath;
  int createdAt;
  String prompt;
  Map<String, dynamic> params;
  bool fromServer;

  _MutableEntry({
    required this.id,
    required this.url,
    required this.thumb,
    this.localFullPath,
    this.localThumbPath,
    required this.createdAt,
    required this.prompt,
    required this.params,
    required this.fromServer,
  });
}
