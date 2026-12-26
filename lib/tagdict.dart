import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tagdict_win.dart';

/// 本地标签词库运行状态（纯离线内置版，零联网）
enum TagDictPhase {
  idle,
  checking,
  waitingWifi,
  downloading,
  verifying,
  paused,
  ready,
  error,
}

class TagDictState {
  final TagDictPhase phase;
  final bool hasLocalDb;
  final bool silentUpdate;
  final String localVersion;
  final String remoteVersion;
  final int downloadedBytes;
  final int totalBytes;
  final double speedBytesPerSec;
  final String? error;

  const TagDictState({
    this.phase = TagDictPhase.idle,
    this.hasLocalDb = false,
    this.silentUpdate = false,
    this.localVersion = '',
    this.remoteVersion = '',
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.error,
  });

  double get progress =>
      totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  int get remainingBytes =>
      totalBytes > downloadedBytes ? (totalBytes - downloadedBytes) : 0;

  bool get isDownloading =>
      phase == TagDictPhase.downloading || phase == TagDictPhase.verifying;

  TagDictState copyWith({
    TagDictPhase? phase,
    bool? hasLocalDb,
    bool? silentUpdate,
    String? localVersion,
    String? remoteVersion,
    int? downloadedBytes,
    int? totalBytes,
    double? speedBytesPerSec,
    String? error,
    bool clearError = false,
  }) {
    return TagDictState(
      phase: phase ?? this.phase,
      hasLocalDb: hasLocalDb ?? this.hasLocalDb,
      silentUpdate: silentUpdate ?? this.silentUpdate,
      localVersion: localVersion ?? this.localVersion,
      remoteVersion: remoteVersion ?? this.remoteVersion,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class _CacheHit {
  final List<Map<String, dynamic>> tags;
  final DateTime at;

  const _CacheHit(this.tags, this.at);
}

/// 纯本地离线标签词库服务（内置完整 SQLite 词库，首次自动解压释放，零网络请求）
class TagDictService {
  static const _ch = MethodChannel('io.github.xiaomaonai.app/tagdict');
  static const _assetParts = <String>[
    'assets/data/tagdict.db.gz.part0',
    'assets/data/tagdict.db.gz.part1',
  ];
  static const _bundledVersion = '20261226-bundled';
  static const _kVersion = 'tagdict_bundled_version';

  static final ValueNotifier<TagDictState> state =
      ValueNotifier<TagDictState>(const TagDictState());

  static final ValueNotifier<String> notice = ValueNotifier<String>('');

  static final Map<String, _CacheHit> _queryCache = <String, _CacheHit>{};

  static bool _inited = false;
  static bool _ready = false;
  static String _dbPath = '';
  static bool _busy = false;

  static bool get isLocalReady => _ready;

  static bool get _isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isWindows);

  static bool get _isWin => !kIsWeb && Platform.isWindows;

  static void _emitNotice(String msg) {
    if (msg.isEmpty) return;
    notice.value = '';
    notice.value = msg;
  }

  static Future<bool> isOnWifi() async => true;

  static Future<int> freeSpaceBytes() async {
    if (!_isSupported || _isWin) return -1;
    try {
      return (await _ch.invokeMethod<int>('getFreeSpaceBytes')) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  static Future<String> _resolveDbPath() async {
    if (_dbPath.isNotEmpty) return _dbPath;
    if (_isWin) {
      _dbPath = await TagDictWin.getDbPath();
    } else if (Platform.isAndroid) {
      _dbPath = (await _ch.invokeMethod<String>('getDbPath')) ?? '';
    }
    return _dbPath;
  }

  /// 启动时初始化内置离线词库（若尚未释放则从 assets/data/tagdict.db.gz 自动解压）
  static Future<void> initAndCheck() async {
    if (!_isSupported) return;
    if (_inited && _ready) return;
    _inited = true;

    try {
      final path = await _resolveDbPath();
      if (path.isEmpty) return;

      final sp = await SharedPreferences.getInstance();
      final savedVer = sp.getString(_kVersion) ?? '';
      final f = File(path);

      if (await f.exists() &&
          (await f.length()) > 10 * 1024 * 1024 &&
          savedVer == _bundledVersion) {
        final ok = await _openDb(path);
        if (ok) {
          _ready = true;
          state.value = TagDictState(
            phase: TagDictPhase.ready,
            hasLocalDb: true,
            localVersion: _bundledVersion,
            remoteVersion: _bundledVersion,
          );
          return;
        }
      }

      await _extractBundled(path, sp);
    } catch (e) {
      state.value = TagDictState(
        phase: TagDictPhase.error,
        hasLocalDb: _ready,
        error: '初始化内置词库失败：$e',
      );
    }
  }

  static Future<bool> _openDb(String path) async {
    if (_isWin) {
      return await TagDictWin.isReady(path);
    }
    if (Platform.isAndroid) {
      return (await _ch.invokeMethod<bool>('init', {'path': path})) ?? false;
    }
    return false;
  }

  static Future<void> _extractBundled(
      String path, SharedPreferences sp) async {
    if (_busy) return;
    _busy = true;
    try {
      state.value = const TagDictState(
        phase: TagDictPhase.verifying,
        hasLocalDb: false,
        downloadedBytes: 20,
        totalBytes: 100,
      );

      final targetFile = File(path);
      final parent = targetFile.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final tmpGzPath = '$path.bundled.gz';
      final tmpPath = '$path.extracting';

      // 分片读取内置分卷并顺序拼装写入临时 .gz，避免单次大内存分配与 GitHub 100MB 单文件限制
      final gzSink = File(tmpGzPath).openWrite();
      try {
        for (int i = 0; i < _assetParts.length; i++) {
          final bd = await rootBundle.load(_assetParts[i]);
          gzSink.add(bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes));
          state.value = TagDictState(
            phase: TagDictPhase.verifying,
            hasLocalDb: false,
            downloadedBytes: 25 * (i + 1),
            totalBytes: 100,
          );
        }
        await gzSink.flush();
      } finally {
        await gzSink.close();
      }

      // 在独立 Isolate 中流式解压，内存峰值 < 10MB
      await compute(_gunzipFileStreaming, <String, String>{
        'in': tmpGzPath,
        'out': tmpPath,
      });
      try {
        final gzF = File(tmpGzPath);
        if (await gzF.exists()) await gzF.delete();
      } catch (_) {}

      if (_isWin) {
        final replaced = await TagDictWin.replaceDb(tmpPath, path);
        if (!replaced) throw Exception('Windows 词库原子替换失败');
      } else {
        final tmpFile = File(tmpPath);
        if (await targetFile.exists()) {
          try {
            if (Platform.isAndroid) {
              await _ch.invokeMethod('close');
            }
          } catch (_) {}
          await targetFile.delete();
        }
        await tmpFile.rename(path);
      }

      final ok = await _openDb(path);
      if (!ok) throw Exception('SQLite 引擎加载词库失败');

      await sp.setString(_kVersion, _bundledVersion);
      _ready = true;
      _queryCache.clear();
      state.value = TagDictState(
        phase: TagDictPhase.ready,
        hasLocalDb: true,
        localVersion: _bundledVersion,
        remoteVersion: _bundledVersion,
        downloadedBytes: 100,
        totalBytes: 100,
      );
      _emitNotice('内置离线标签词库已就绪');
    } finally {
      _busy = false;
    }
  }

  static Future<void> _gunzipFileStreaming(Map<String, String> args) async {
    final inPath = args['in']!;
    final outPath = args['out']!;
    final outSink = File(outPath).openWrite();
    try {
      await File(inPath).openRead().transform(gzip.decoder).pipe(outSink);
    } catch (_) {
      try {
        await outSink.close();
      } catch (_) {}
      rethrow;
    }
  }

  /// 兼容旧 UI 的触发按钮：重新校验/释放内置词库
  static Future<void> startDownload({
    bool force = false,
    bool allowCellular = true,
  }) async {
    if (!_isSupported) return;
    final path = await _resolveDbPath();
    if (path.isEmpty) return;
    final sp = await SharedPreferences.getInstance();
    await _extractBundled(path, sp);
  }

  static Future<void> checkForUpdate({bool manual = false}) async {
    if (!_ready) {
      await initAndCheck();
    } else if (manual) {
      _emitNotice('当前已使用内置完整离线词库（无需联网更新）');
    }
  }

  static Future<void> pauseDownload() async {}
  static void pause() {}
  static Future<void> resume({bool allowCellular = true}) async => initAndCheck();
  static Future<void> checkAndUpdate({bool manual = false, bool allowCellular = true}) async =>
      checkForUpdate(manual: manual);

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static Future<void> deleteLocal() async {
    if (!_isSupported) return;
    try {
      final path = await _resolveDbPath();
      if (_isWin) {
        if (path.isNotEmpty) await TagDictWin.deleteDb(path);
      } else if (Platform.isAndroid) {
        await _ch.invokeMethod('close');
        if (path.isNotEmpty) {
          final f = File(path);
          if (await f.exists()) await f.delete();
        }
      }
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_kVersion);
      _ready = false;
      _queryCache.clear();
      state.value = const TagDictState(phase: TagDictPhase.idle);
    } catch (_) {}
  }

  /// 查询标签补全（100% 纯本地 SQLite，零联网）
  static Future<List<Map<String, dynamic>>> suggest(
    String q, {
    int limit = 10,
    bool allowRemoteFallback = false,
  }) async {
    final query = q.trim();
    if (query.isEmpty || !_isSupported) return const [];

    if (!_ready) {
      await initAndCheck();
      if (!_ready) return const [];
    }

    final cacheKey = '${query.toLowerCase()}#$limit';
    final hit = _queryCache[cacheKey];
    if (hit != null &&
        DateTime.now().difference(hit.at) < const Duration(seconds: 10)) {
      return hit.tags;
    }

    try {
      List<Map<String, dynamic>> tags = const [];
      if (_isWin) {
        tags = await TagDictWin.search(_dbPath, query, limit);
      } else if (Platform.isAndroid) {
        final res = await _ch.invokeMethod<List<dynamic>>('query', {
          'q': query,
          'limit': limit,
        });
        if (res != null) {
          tags = res
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
      if (_queryCache.length > 120) _queryCache.clear();
      _queryCache[cacheKey] = _CacheHit(tags, DateTime.now());
      return tags;
    } catch (_) {
      return const [];
    }
  }

  static Future<int> dbSizeBytes() async {
    try {
      final path = await _resolveDbPath();
      if (path.isEmpty) return 0;
      final f = File(path);
      if (!await f.exists()) return 0;
      return await f.length();
    } catch (_) {
      return 0;
    }
  }
}
