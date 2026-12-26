import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'studio_lab_engine.dart';

/// 单个检测到的隐私部位框（原图像素坐标 + 归一化坐标）
class AiCensorBox {
  final double x0;
  final double y0;
  final double x1;
  final double y1;
  final int cls;
  final String label;
  final double score;
  final int imgW;
  final int imgH;

  const AiCensorBox({
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.cls,
    required this.label,
    required this.score,
    required this.imgW,
    required this.imgH,
  });

  /// 转为 StudioLabEngine.applyCensor 可直接渲染的矩形笔触（归一化坐标 0..1）
  LabCensorStroke toStroke({required String mode, required int grain}) {
    return LabCensorStroke(
      shape: 'rect',
      mode: mode,
      brushRatio: 0.05,
      grain: grain,
      points: [
        Offset(x0 / imgW, y0 / imgH),
        Offset(x1 / imgW, y1 / imgH),
      ],
    );
  }
}

class AiCensorOptions {
  final bool nipple;
  final bool pussy;
  final bool penis;
  final bool tta;
  final double conf;
  final int padPct;

  const AiCensorOptions({
    this.nipple = true,
    this.pussy = true,
    this.penis = true,
    this.tta = true,
    this.conf = 0.24,
    this.padPct = 18,
  });

  bool get anyEnabled => nipple || pussy || penis;

  bool isClassEnabled(String lbl) {
    switch (lbl) {
      case 'nipple_f':
        return nipple;
      case 'pussy':
        return pussy;
      case 'penis':
        return penis;
      default:
        return false;
    }
  }
}

class _PrepOut {
  final Float32List chw;
  final int sw;
  final int sh;
  final double scale;
  final int dx;
  final int dy;
  const _PrepOut(this.chw, this.sw, this.sh, this.scale, this.dx, this.dy);
}

/// 本地原生 AI 动漫隐私部位检测与自动打码引擎
/// 模型：DeepGHS anime_censor_detection (censor_detect_v1.0_s, FP32 ONNX 42.5MB)
/// 首次按需下载并缓存至 App 本地目录，后续全程离线原生多线程推理。
class AiCensorEngine {
  static const List<String> labels = ['nipple_f', 'penis', 'pussy'];
  static const Map<String, String> labelCn = {
    'nipple_f': '乳头',
    'penis': '男性私处',
    'pussy': '女性私处',
  };

  /// 内置离线模型资产路径（零联网）
  static const String _modelAssetPath = 'assets/models/censor_v1_s.onnx';
  static const String _modelFileName = 'censor_v1_s.onnx';
  static const int _minValidBytes = 40 * 1024 * 1024; // 约 42.5MB

  static OrtSession? _session;
  static Completer<String>? _downloadLock;
  static Completer<OrtSession>? _initLock;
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

  static Future<File> _modelFile() async {
    final dir = await getApplicationSupportDirectory();
    final sub = Directory('${dir.path}${Platform.pathSeparator}models');
    if (!await sub.exists()) {
      await sub.create(recursive: true);
    }
    return File('${sub.path}${Platform.pathSeparator}$_modelFileName');
  }

  static Future<bool> isModelCached() async {
    try {
      final f = await _modelFile();
      if (!await f.exists()) return false;
      return (await f.length()) >= _minValidBytes;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearCache() async {
    final s = _session;
    _session = null;
    await _closeOrDefer(s);
    try {
      final f = await _modelFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// 确保模型已释放到本地并返回文件路径（单飞锁防并发冲突）
  static Future<String> ensureModelFile(
    void Function(double pct, String status)? onProg,
  ) async {
    final f = await _modelFile();
    if (await f.exists() && (await f.length()) >= _minValidBytes) {
      onProg?.call(0.35, '命中本地打码模型缓存');
      return f.path;
    }

    final existing = _downloadLock;
    if (existing != null) {
      onProg?.call(0.10, '正在等待打码模型下载完成…');
      return existing.future;
    }

    final lock = Completer<String>();
    _downloadLock = lock;
    try {
      final path = await _downloadModelFile(f, onProg);
      if (!lock.isCompleted) lock.complete(path);
      return path;
    } catch (e, st) {
      if (!lock.isCompleted) lock.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_downloadLock, lock)) {
        _downloadLock = null;
      }
    }
  }

  static Future<String> _downloadModelFile(
    File f,
    void Function(double pct, String status)? onProg,
  ) async {
    final tmp = File('${f.path}.tmp');
    try {
      onProg?.call(0.10, '正在从内置资源释放 AI 打码模型…');
      final bd = await rootBundle.load(_modelAssetPath);
      final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      onProg?.call(0.55, '正在写入本地模型缓存…');
      if (await tmp.exists()) await tmp.delete();
      await tmp.writeAsBytes(bytes, flush: true);
      if (bytes.length < _minValidBytes) {
        throw Exception('内置打码模型不完整（${bytes.length} 字节）');
      }
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
      onProg?.call(0.72, 'AI 打码模型已就绪（纯离线内置）');
      return f.path;
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      throw Exception('释放内置 AI 打码模型失败：$e');
    }
  }

  static Future<OrtSession> _ensureSession(
    void Function(double pct, String status)? onProg,
  ) async {
    if (_session != null) return _session!;
    final existing = _initLock;
    if (existing != null) {
      return existing.future;
    }
    final lock = Completer<OrtSession>();
    _initLock = lock;
    try {
      final path = await ensureModelFile(onProg);
      onProg?.call(0.76, '初始化原生 ONNX 神经网络…');
      final ort = OnnxRuntime();
      final sess = await ort.createSession(path);
      _session = sess;
      if (!lock.isCompleted) lock.complete(sess);
      return sess;
    } catch (e, st) {
      if (!lock.isCompleted) lock.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_initLock, lock)) {
        _initLock = null;
      }
    }
  }

  /// 在后台 Isolate 中完成解码 + 640x640 letterbox + RGB NCHW Float32 归一化
  static _PrepOut _preprocessIsolate(Uint8List imageBytes, bool flipX) {
    var decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw Exception('无法解码图片');
    }
    if (decoded.format != img.Format.uint8) {
      decoded = decoded.convert(format: img.Format.uint8);
    }
    final sw = decoded.width;
    final sh = decoded.height;
    const s = 640;
    final r = math.min(s / sw, s / sh);
    final nw = math.max(1, (sw * r).round());
    final nh = math.max(1, (sh * r).round());
    final dx = (s - nw) ~/ 2;
    final dy = (s - nh) ~/ 2;

    img.Image resized = img.copyResize(
      decoded,
      width: nw,
      height: nh,
      interpolation: img.Interpolation.linear,
    );
    if (flipX) {
      resized = img.flipHorizontal(resized);
    }

    const area = s * s;
    final chw = Float32List(3 * area);
    const padVal = 114.0 / 255.0;
    chw.fillRange(0, chw.length, padVal);

    for (int y = 0; y < nh; y++) {
      final dstRow = (y + dy) * s + dx;
      for (int x = 0; x < nw; x++) {
        final px = resized.getPixel(x, y);
        final idx = dstRow + x;
        chw[idx] = px.r / 255.0;
        chw[area + idx] = px.g / 255.0;
        chw[2 * area + idx] = px.b / 255.0;
      }
    }
    return _PrepOut(chw, sw, sh, r, dx, dy);
  }

  static double _iou(AiCensorBox a, AiCensorBox b) {
    final ix0 = math.max(a.x0, b.x0);
    final iy0 = math.max(a.y0, b.y0);
    final ix1 = math.min(a.x1, b.x1);
    final iy1 = math.min(a.y1, b.y1);
    final iw = math.max(0.0, ix1 - ix0);
    final ih = math.max(0.0, iy1 - iy0);
    final inter = iw * ih;
    if (inter <= 0) return 0;
    final ua = (a.x1 - a.x0) * (a.y1 - a.y0) +
        (b.x1 - b.x0) * (b.y1 - b.y0) -
        inter;
    return ua > 0 ? inter / ua : 0;
  }

  static List<AiCensorBox> _nms(List<AiCensorBox> boxes, double iouThr) {
    final sorted = List<AiCensorBox>.from(boxes)
      ..sort((a, b) => b.score.compareTo(a.score));
    final keep = <AiCensorBox>[];
    for (final b in sorted) {
      bool dup = false;
      for (final k in keep) {
        if (k.cls == b.cls && _iou(k, b) > iouThr) {
          dup = true;
          break;
        }
      }
      if (!dup) keep.add(b);
    }
    return keep;
  }

  static Future<List<AiCensorBox>> _runPass(
    OrtSession sess,
    Uint8List imageBytes,
    bool flipX,
    AiCensorOptions opts,
  ) async {
    final prep = await Isolate.run(() => _preprocessIsolate(imageBytes, flipX));
    final inName = sess.inputNames.first;
    final outName = sess.outputNames.first;
    final inTensor = await OrtValue.fromList(prep.chw, [1, 3, 640, 640]);
    Map<String, OrtValue>? outputs;
    try {
      outputs = await sess.run({inName: inTensor});
      final outTensor = outputs[outName];
      if (outTensor == null) return const [];
      final dims = outTensor.shape;
      final flat = await outTensor.asFlattenedList();

      const nCls = 3;
      const stride = 4 + nCls;
      final bool transposed = dims.length >= 3 && dims[1] == stride;
      final int nAnchors =
          dims.length >= 3 ? (transposed ? dims[2] : dims[1]) : 0;
      if (nAnchors <= 0) return const [];

      double readVal(int ch, int anchor) {
        final v = transposed
            ? flat[ch * nAnchors + anchor]
            : flat[anchor * stride + ch];
        return (v as num).toDouble();
      }

      final boxes = <AiCensorBox>[];
      final confThr = opts.conf.clamp(0.05, 0.95);
      for (int i = 0; i < nAnchors; i++) {
        int bestCls = -1;
        double bestScore = confThr;
        for (int c = 0; c < nCls; c++) {
          final sc = readVal(4 + c, i);
          if (sc > bestScore) {
            bestScore = sc;
            bestCls = c;
          }
        }
        if (bestCls < 0) continue;
        final lbl = labels[bestCls];
        if (!opts.isClassEnabled(lbl)) continue;

        double cx = readVal(0, i);
        double cy = readVal(1, i);
        double bw = readVal(2, i);
        double bh = readVal(3, i);
        if (bw <= 1.5 && bh <= 1.5 && cx <= 1.5 && cy <= 1.5) {
          cx *= 640;
          cy *= 640;
          bw *= 640;
          bh *= 640;
        }
        double x0 = (cx - bw / 2 - prep.dx) / prep.scale;
        double y0 = (cy - bh / 2 - prep.dy) / prep.scale;
        double x1 = (cx + bw / 2 - prep.dx) / prep.scale;
        double y1 = (cy + bh / 2 - prep.dy) / prep.scale;
        if (flipX) {
          final nx0 = prep.sw - x1;
          final nx1 = prep.sw - x0;
          x0 = nx0;
          x1 = nx1;
        }
        x0 = x0.clamp(0.0, prep.sw.toDouble());
        y0 = y0.clamp(0.0, prep.sh.toDouble());
        x1 = x1.clamp(0.0, prep.sw.toDouble());
        y1 = y1.clamp(0.0, prep.sh.toDouble());
        if (x1 - x0 < 2 || y1 - y0 < 2) continue;
        boxes.add(AiCensorBox(
          x0: x0,
          y0: y0,
          x1: x1,
          y1: y1,
          cls: bestCls,
          label: lbl,
          score: bestScore,
          imgW: prep.sw,
          imgH: prep.sh,
        ));
      }
      return boxes;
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
  }

  /// 检测图片中的二次元隐私部位，支持 TTA 镜像复检 + 外扩边距
  static Future<List<AiCensorBox>> detect(
    Uint8List imageBytes, {
    AiCensorOptions opts = const AiCensorOptions(),
    void Function(double pct, String status)? onProg,
  }) async {
    if (!opts.anyEnabled) {
      throw Exception('请至少勾选一个要打码的隐私部位');
    }
    final sess = await _ensureSession(onProg);
    _activeRuns++;
    try {
      onProg?.call(opts.tta ? 0.80 : 0.88, '正在本地识别隐私部位…');
      final all = <AiCensorBox>[];
      all.addAll(await _runPass(sess, imageBytes, false, opts));
      if (opts.tta) {
        onProg?.call(0.90, '正在执行高精度 TTA 镜像复检…');
        all.addAll(await _runPass(sess, imageBytes, true, opts));
      }
      final kept = _nms(all, 0.45);
      final padRatio = (opts.padPct / 100.0).clamp(0.0, 0.5);
      return kept.map((b) {
        final pw = (b.x1 - b.x0) * padRatio;
        final ph = (b.y1 - b.y0) * padRatio;
        return AiCensorBox(
          x0: (b.x0 - pw).clamp(0.0, b.imgW.toDouble()),
          y0: (b.y0 - ph).clamp(0.0, b.imgH.toDouble()),
          x1: (b.x1 + pw).clamp(0.0, b.imgW.toDouble()),
          y1: (b.y1 + ph).clamp(0.0, b.imgH.toDouble()),
          cls: b.cls,
          label: b.label,
          score: b.score,
          imgW: b.imgW,
          imgH: b.imgH,
        );
      }).toList();
    } finally {
      _activeRuns--;
      await _flushDeferredClose();
    }
  }

  /// 一步完成「AI 自动识别 + 应用所选材质打码」，返回 (处理后 PNG, 检测结果列表)
  static Future<(Uint8List, List<AiCensorBox>)> autoCensor(
    Uint8List imageBytes, {
    required String mode,
    required int grain,
    AiCensorOptions opts = const AiCensorOptions(),
    void Function(double pct, String status)? onProg,
  }) async {
    final boxes = await detect(imageBytes, opts: opts, onProg: onProg);
    if (boxes.isEmpty) {
      return (imageBytes, boxes);
    }
    onProg?.call(0.96, '正在对 ${boxes.length} 处隐私部位应用打码…');
    final strokes =
        boxes.map((b) => b.toStroke(mode: mode, grain: grain)).toList();
    final out = await StudioLabEngine.applyCensor(imageBytes, strokes);
    onProg?.call(1.0, 'AI 打码完成');
    return (out, boxes);
  }

  /// 生成可读的部位统计摘要，例如「乳头×2、女性私处×1」
  static String summarize(List<AiCensorBox> boxes) {
    final map = <String, int>{};
    for (final b in boxes) {
      final k = labelCn[b.label] ?? b.label;
      map[k] = (map[k] ?? 0) + 1;
    }
    return map.entries.map((e) => '${e.key}×${e.value}').join('、');
  }
}
