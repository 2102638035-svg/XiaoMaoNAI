import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// 本地 AI 超分三档模型描述
class AiUpscaleModelSpec {
  final String key;
  final String short;
  final String title;
  final String fileName;
  final String sizeText;
  final int minValidBytes;
  final int pcTile;
  final int mobileTile;
  final String desc;

  const AiUpscaleModelSpec({
    required this.key,
    required this.short,
    required this.title,
    required this.fileName,
    required this.sizeText,
    required this.minValidBytes,
    required this.pcTile,
    required this.mobileTile,
    required this.desc,
  });

  String get assetPath => 'assets/models/$fileName';
}

class _TileJob {
  final Float32List chw;
  final int tile;
  final int ox;
  final int oy;
  final int validW;
  final int validH;
  final int pad;
  const _TileJob(
      this.chw, this.tile, this.ox, this.oy, this.validW, this.validH, this.pad);
}

class _DecodedSrc {
  final int sw;
  final int sh;
  final Uint8List rgba;
  const _DecodedSrc(this.sw, this.sh, this.rgba);
}

/// 本地原生 ONNX 三档 AI 二次元超分引擎（Android / Windows 全离线分块推理）
class AiUpscaleEngine {
  static const Map<String, AiUpscaleModelSpec> models = {
    'animev3': AiUpscaleModelSpec(
      key: 'animev3',
      short: 'AnimeV3',
      title: 'Real-ESRGAN AnimeV3（极速档）',
      fileName: 'animev3_256.onnx',
      sizeText: '2.4 MB',
      minValidBytes: 2 * 1024 * 1024,
      pcTile: 256,
      mobileTile: 256, // 固定 256 导出
      desc: '轻量高速二次元超分，手机/电脑都能流畅跑，赛璐璐线稿干净锐利。',
    ),
    'anime6b': AiUpscaleModelSpec(
      key: 'anime6b',
      short: 'Anime_6B',
      title: 'Real-ESRGAN x4plus_anime_6B（高画质档）',
      fileName: 'anime_6b.onnx',
      sizeText: '17.1 MB',
      minValidBytes: 15 * 1024 * 1024,
      pcTile: 192,
      mobileTile: 128,
      desc: '二次元公认高画质神模（6 层 RRDB），发丝、蕾丝、皮肤与厚涂光影大幅增强。',
    ),
    'animesharp': AiUpscaleModelSpec(
      key: 'animesharp',
      short: '4x-AnimeSharp',
      title: '4x-AnimeSharp（旗舰重型档）',
      fileName: 'animesharp_4x.onnx',
      sizeText: '68.3 MB',
      minValidBytes: 60 * 1024 * 1024,
      pcTile: 192,
      mobileTile: 128,
      desc: '满血 23 层 RRDB 旗舰超分，纹理锐度与复杂厚涂还原天花板（推荐 PC / 旗舰机）。',
    ),
  };

  static OrtSession? _session;
  static String _sessionKey = '';
  static final Map<String, Completer<String>> _downloadLocks =
      <String, Completer<String>>{};
  static Completer<OrtSession>? _initLock;
  static String _initKey = '';
  static int _activeRuns = 0;
  static final List<OrtSession> _deferredClose = <OrtSession>[];

  static Future<void> _closeOrDefer(OrtSession? s) async {
    if (s == null) return;
    if (_activeRuns > 0) {
      if (!_deferredClose.contains(s)) _deferredClose.add(s);
      return;
    }
    try {
      await s.close();
    } catch (_) {}
  }

  static Future<void> _flushDeferredClose() async {
    if (_activeRuns > 0 || _deferredClose.isEmpty) return;
    final list = List<OrtSession>.from(_deferredClose);
    _deferredClose.clear();
    for (final s in list) {
      try {
        await s.close();
      } catch (_) {}
    }
  }

  static AiUpscaleModelSpec specOf(String key) =>
      models[key] ?? models['animev3']!;

  static Future<Directory> _modelsDir() async {
    final dir = await getApplicationSupportDirectory();
    final sub = Directory('${dir.path}${Platform.pathSeparator}models');
    if (!await sub.exists()) {
      await sub.create(recursive: true);
    }
    return sub;
  }

  static Future<File> _modelFile(String key) async {
    final sp = specOf(key);
    final dir = await _modelsDir();
    return File('${dir.path}${Platform.pathSeparator}${sp.fileName}');
  }

  static Future<Map<String, bool>> cachedMap() async {
    final res = <String, bool>{};
    for (final k in models.keys) {
      try {
        final f = await _modelFile(k);
        res[k] = await f.exists() &&
            (await f.length()) >= models[k]!.minValidBytes;
      } catch (_) {
        res[k] = false;
      }
    }
    return res;
  }

  static Future<void> clearAllCache() async {
    final old = _session;
    _session = null;
    _sessionKey = '';
    await _closeOrDefer(old);
    for (final k in models.keys) {
      try {
        final f = await _modelFile(k);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  static Future<String> ensureModelFile(
    String key,
    void Function(double pct, String status)? onProg,
    bool Function()? isCancelled,
  ) async {
    final sp = specOf(key);
    final f = await _modelFile(sp.key);
    if (await f.exists() && (await f.length()) >= sp.minValidBytes) {
      onProg?.call(0.28, '${sp.short} 已命中本地缓存');
      return f.path;
    }

    final existing = _downloadLocks[sp.key];
    if (existing != null) {
      onProg?.call(0.10, '正在等待 ${sp.short} 下载完成…');
      return existing.future;
    }

    final lock = Completer<String>();
    _downloadLocks[sp.key] = lock;
    try {
      final path = await _downloadModelFile(sp, f, onProg, isCancelled);
      if (!lock.isCompleted) lock.complete(path);
      return path;
    } catch (e, st) {
      if (!lock.isCompleted) lock.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_downloadLocks[sp.key], lock)) {
        _downloadLocks.remove(sp.key);
      }
    }
  }

  static Future<String> _downloadModelFile(
    AiUpscaleModelSpec sp,
    File f,
    void Function(double pct, String status)? onProg,
    bool Function()? isCancelled,
  ) async {
    final tmp = File('${f.path}.part');
    try {
      onProg?.call(0.05, '正在从内置资源释放 ${sp.short}（${sp.sizeText}）…');
      if (isCancelled?.call() == true) {
        throw Exception('已取消超分');
      }
      final bd = await rootBundle.load(sp.assetPath);
      final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      onProg?.call(0.20, '正在写入本地模型缓存…');
      if (await tmp.exists()) await tmp.delete();
      await tmp.writeAsBytes(bytes, flush: true);
      if (bytes.length < sp.minValidBytes) {
        throw Exception('内置模型文件不完整（${bytes.length} 字节）');
      }
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
      onProg?.call(0.28, '${sp.short} 已就绪（纯离线内置）');
      return f.path;
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      if (e.toString().contains('已取消')) rethrow;
      throw Exception('释放内置 ${sp.short} 模型失败：$e');
    }
  }

  static Future<OrtSession> _ensureSession(
    String key,
    void Function(double pct, String status)? onProg,
    bool Function()? isCancelled,
  ) async {
    final sp = specOf(key);
    if (_session != null && _sessionKey == sp.key) return _session!;

    while (_initLock != null) {
      if (_initKey == sp.key) {
        return _initLock!.future;
      }
      try {
        await _initLock!.future;
      } catch (_) {}
      if (_session != null && _sessionKey == sp.key) return _session!;
    }

    final lock = Completer<OrtSession>();
    _initLock = lock;
    _initKey = sp.key;
    try {
      if (_session != null && _sessionKey != sp.key) {
        final old = _session;
        _session = null;
        _sessionKey = '';
        await _closeOrDefer(old);
      }
      final path = await ensureModelFile(sp.key, onProg, isCancelled);
      if (isCancelled?.call() == true) {
        throw Exception('已取消超分');
      }
      onProg?.call(0.32, '初始化 ${sp.short} 原生神经网络…');
      final ort = OnnxRuntime();
      final sess = await ort.createSession(path);
      _session = sess;
      _sessionKey = sp.key;
      if (!lock.isCompleted) lock.complete(sess);
      return sess;
    } catch (e, st) {
      if (!lock.isCompleted) lock.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_initLock, lock)) {
        _initLock = null;
        _initKey = '';
      }
    }
  }

  static _DecodedSrc _decodeIsolate(Uint8List bytes) {
    var im = img.decodeImage(bytes);
    if (im == null) throw Exception('无法解码图片');
    if (im.format != img.Format.uint8) {
      im = im.convert(format: img.Format.uint8);
    }
    final w = im.width, h = im.height;
    final rgba = Uint8List(w * h * 4);
    int p = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final px = im.getPixel(x, y);
        rgba[p++] = px.r.toInt();
        rgba[p++] = px.g.toInt();
        rgba[p++] = px.b.toInt();
        rgba[p++] = px.a.toInt();
      }
    }
    return _DecodedSrc(w, h, rgba);
  }

  static _TileJob _extractTile(
    Uint8List srcRgba,
    int sw,
    int sh,
    int ox,
    int oy,
    int tile,
    int pad,
    int step,
  ) {
    final area = tile * tile;
    final chw = Float32List(3 * area);
    final validW = math.min(step, sw - ox);
    final validH = math.min(step, sh - oy);
    for (int ty = 0; ty < tile; ty++) {
      final sy = (oy + ty - pad).clamp(0, sh - 1);
      final rowOff = sy * sw;
      final dstRow = ty * tile;
      for (int tx = 0; tx < tile; tx++) {
        final sx = (ox + tx - pad).clamp(0, sw - 1);
        final sp4 = (rowOff + sx) * 4;
        final di = dstRow + tx;
        chw[di] = srcRgba[sp4] / 255.0;
        chw[area + di] = srcRgba[sp4 + 1] / 255.0;
        chw[2 * area + di] = srcRgba[sp4 + 2] / 255.0;
      }
    }
    return _TileJob(chw, tile, ox, oy, validW, validH, pad);
  }

  static Uint8List _encodePngIsolate(
    TransferableTypedData outRgbaData,
    int outW,
    int outH,
    int targetScale,
    int sw,
    int sh,
  ) {
    final outRgba = outRgbaData.materialize().asUint8List();
    final full = img.Image.fromBytes(
      width: outW,
      height: outH,
      bytes: outRgba.buffer,
      bytesOffset: outRgba.offsetInBytes,
      numChannels: 4,
    );
    final res = targetScale == 2
        ? img.copyResize(
            full,
            width: sw * 2,
            height: sh * 2,
            interpolation: img.Interpolation.cubic,
          )
        : full;
    return Uint8List.fromList(img.encodePng(res));
  }

  /// 执行本地原生 AI 分块超分（输出 PNG 字节，scale 支持 2 或 4）
  static Future<Uint8List> upscale(
    Uint8List imageBytes, {
    required String modelKey,
    int scale = 2,
    void Function(double pct, String status)? onProg,
    bool Function()? isCancelled,
  }) async {
    final sp = specOf(modelKey);
    final targetScale = scale == 4 ? 4 : 2;
    onProg?.call(0.02, '解码原图…');
    final decoded = await Isolate.run(() => _decodeIsolate(imageBytes));
    final sw = decoded.sw, sh = decoded.sh;
    if (sw * targetScale > 8192 || sh * targetScale > 8192) {
      throw Exception('目标分辨率 ${sw * targetScale}×${sh * targetScale} 超过 8192px 上限');
    }

    final sess = await _ensureSession(sp.key, onProg, isCancelled);
    _activeRuns++;
    final tile = Platform.isAndroid || Platform.isIOS ? sp.mobileTile : sp.pcTile;
    final pad = tile <= 128 ? 12 : 16;
    final step = tile - pad * 2;
    final cols = (sw / step).ceil();
    final rows = (sh / step).ceil();
    final total = cols * rows;

    // 统一在 4x 缓冲区写入，若用户选 2x 最后由后台 Isolate 双三次下采样（最锐利清晰）
    // 为防手机 4x 巨图爆内存，若 2x 且原图超大则直接按 2x 写入
    final bool direct2x = targetScale == 2 && (sw * sh > 900 * 900);
    final int bufScale = direct2x ? 2 : 4;
    final int outW = sw * bufScale;
    final int outH = sh * bufScale;
    final outRgba = Uint8List(outW * outH * 4);

    try {
      final inName = sess.inputNames.first;
      final outName = sess.outputNames.first;
      final int outTile = tile * 4;
      final int oArea = outTile * outTile;
      int done = 0;

      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          if (isCancelled?.call() == true) {
            throw Exception('已取消超分');
          }
          final ox = math.min(c * step, math.max(0, sw - step));
          final oy = math.min(r * step, math.max(0, sh - step));
          final job = _extractTile(decoded.rgba, sw, sh, ox, oy, tile, pad, step);
          final inTensor = await OrtValue.fromList(job.chw, [1, 3, tile, tile]);
          Map<String, OrtValue>? outputs;
          try {
            outputs = await sess.run({inName: inTensor});
            final outTensor = outputs[outName];
            if (outTensor == null) throw Exception('模型未返回有效张量');
            final flat = await outTensor.asFlattenedList();

            if (direct2x) {
              // 2×2 盒式降采样直接写入 2x 缓冲区，省 75% 内存
              final vw = job.validW * 2;
              final vh = job.validH * 2;
              final pad4 = pad * 4;
              for (int y = 0; y < vh; y++) {
                final dy = oy * 2 + y;
                if (dy >= outH) break;
                final sy0 = pad4 + y * 2;
                final sy1 = sy0 + 1;
                final dRow = dy * outW;
                for (int x = 0; x < vw; x++) {
                  final dx = ox * 2 + x;
                  if (dx >= outW) break;
                  final sx0 = pad4 + x * 2;
                  final sx1 = sx0 + 1;
                  final i00 = sy0 * outTile + sx0;
                  final i01 = sy0 * outTile + sx1;
                  final i10 = sy1 * outTile + sx0;
                  final i11 = sy1 * outTile + sx1;
                  final rv = (((flat[i00] as num) + (flat[i01] as num) + (flat[i10] as num) + (flat[i11] as num)) * 63.75).round().clamp(0, 255);
                  final gv = (((flat[oArea + i00] as num) + (flat[oArea + i01] as num) + (flat[oArea + i10] as num) + (flat[oArea + i11] as num)) * 63.75).round().clamp(0, 255);
                  final bv = (((flat[2 * oArea + i00] as num) + (flat[2 * oArea + i01] as num) + (flat[2 * oArea + i10] as num) + (flat[2 * oArea + i11] as num)) * 63.75).round().clamp(0, 255);
                  final p4 = (dRow + dx) * 4;
                  outRgba[p4] = rv;
                  outRgba[p4 + 1] = gv;
                  outRgba[p4 + 2] = bv;
                  outRgba[p4 + 3] = 255;
                }
              }
            } else {
              final vw = job.validW * 4;
              final vh = job.validH * 4;
              final pad4 = pad * 4;
              for (int y = 0; y < vh; y++) {
                final dy = oy * 4 + y;
                if (dy >= outH) break;
                final sy = pad4 + y;
                final sRow = sy * outTile;
                final dRow = dy * outW;
                for (int x = 0; x < vw; x++) {
                  final dx = ox * 4 + x;
                  if (dx >= outW) break;
                  final si = sRow + pad4 + x;
                  final rv = ((flat[si] as num).toDouble() * 255.0).round().clamp(0, 255);
                  final gv = ((flat[oArea + si] as num).toDouble() * 255.0).round().clamp(0, 255);
                  final bv = ((flat[2 * oArea + si] as num).toDouble() * 255.0).round().clamp(0, 255);
                  final p4 = (dRow + dx) * 4;
                  outRgba[p4] = rv;
                  outRgba[p4 + 1] = gv;
                  outRgba[p4 + 2] = bv;
                  outRgba[p4 + 3] = 255;
                }
              }
            }
          } finally {
            try {
              await inTensor.dispose();
            } catch (_) {}
            if (outputs != null) {
              for (final v in outputs.values) {
                try {
                  await v.dispose();
                } catch (_) {}
              }
            }
          }

          done++;
          onProg?.call(
            0.34 + (done / total) * 0.60,
            '${sp.short} 推理中 $done / $total 块…',
          );
        }
      }
    } finally {
      _activeRuns--;
      await _flushDeferredClose();
    }

    onProg?.call(0.96, '正在编码高清成图…');
    final transferable = TransferableTypedData.fromList([outRgba]);
    return Isolate.run(
      () => _encodePngIsolate(
          transferable, outW, outH, direct2x ? 4 : targetScale, sw, sh),
    );
  }
}
