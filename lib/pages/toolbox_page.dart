import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

import '../ai_censor_engine.dart';
import '../ai_upscale_engine.dart';
import '../nai_client.dart';
import '../store.dart';
import '../bus.dart';
import '../desktop_utils.dart';
import '../image_toolbox.dart';
import '../pick_image.dart';
import '../png_meta.dart';
import '../save.dart';
import '../studio_lab_engine.dart';
import '../studio_ui.dart';
import '../tagdict.dart';
import '../theme.dart';
import '../utils/nuclear_strip.dart';
import '../widgets/before_after_slider.dart';
import 'batch_censor_dialog.dart';

/// 小猫原生后期工作台 · Studio Lab + 全能批量流水线（Android / Windows 双端全离线）
class ToolboxPage extends StatefulWidget {
  final Uint8List? initialImage;

  const ToolboxPage({super.key, this.initialImage});

  @override
  State<ToolboxPage> createState() => _ToolboxPageState();
}

class _ToolboxPageState extends State<ToolboxPage> {
  // 'studio' | 'batch'
  String _mode = 'studio';
  bool _dropHover = false;
  // 'export' | 'upscale' | 'tune' | 'crop' | 'censor' | 'wm' | 'comic' | 'crypto' | 'meta' | 'tag'
  String _tool = 'export';

  // ---- 单图精修状态 ----
  Uint8List? _origBytes;
  Uint8List? _workBytes;
  String _srcName = '';
  int _origW = 0;
  int _origH = 0;
  int _imgW = 0;
  int _imgH = 0;
  final List<Uint8List> _hist = [];
  bool _busy = false;
  String _busyText = '';
  bool _compareMode = false;
  bool _peekingOrig = false;

  // 纯净导出
  StripFormat _expFormat = StripFormat.jpg;
  int _expMaxSide = 0;
  bool _expNuclear = true;
  String _expInfo = '';

  // 超分（本地三档 ONNX AI / NAI 官方云端 0.25 积分 / 极速锐化）
  String _upEngine = 'ai'; // 'ai' | 'nai' | 'fast'
  String _upModel = 'animev3'; // 'animev3' | 'anime6b' | 'animesharp'
  int _upScale = 2;
  double _upSharp = 45;
  Map<String, bool> _upCachedMap = {};
  bool _upBusy = false;
  bool _upCancel = false;
  double _upPct = 0;
  String _upStatus = '';

  // 调色
  double _bright = 100;
  double _contrast = 100;
  double _sat = 100;
  double _warm = 0;
  double _vignette = 0;

  // 手动与 AI 打码（直接作用于主画布）
  String _cenShape = 'brush'; // 'brush' | 'rect'
  String _cenMode = 'mosaic'; // 'mosaic' | 'blur' | 'black' | 'light'
  double _cenBrush = 28;
  int _cenGrain = 14;
  bool _aiCenNipple = true;
  bool _aiCenPussy = true;
  bool _aiCenPenis = true;
  bool _aiCenTta = true;
  double _aiCenConf = 0.24;
  int _aiCenPad = 18;
  bool _aiCenCached = false;
  bool _aiCenBusy = false;
  double _aiCenPct = 0;
  String _aiCenStatus = '';
  bool _bAiCensor = false;
  List<Offset> _livePts = [];
  bool _cenPanMode = false;
  bool _cenDrawing = false;
  final TransformationController _cenTxCtl = TransformationController();
  double _cenZoom = 1.0;
  Size _cenViewport = Size.zero;
  Offset? _cenHoverRel;
  final GlobalKey _cenImgKey = GlobalKey();

  // 专属水印
  LabWatermarkConfig _wmCfg = const LabWatermarkConfig();
  final _wmTextCtl = TextEditingController(text: 'XiaoMaoNAI');

  // 漫画嵌字
  final _comicCtl = TextEditingController(text: '你好呀！');
  double _comicX = 0.5;
  double _comicY = 0.24;
  double _comicScale = 1.0;
  bool _comicBubble = true;
  bool _comicVert = false;

  // 混淆与伪装
  PickedImage? _apSecret;
  String _cryptoInfo = '';

  // 读图探针
  Map<String, String> _metaMap = const {};

  // Tag 批量翻译
  final _tagCtl = TextEditingController();
  bool _tagBusy = false;
  List<({String tag, String cn})> _tagRows = const [];

  // ---- 批量流水线状态 ----
  final List<LabBatchItem> _batchItems = [];
  int _batchSeq = 1;
  String _batchOpen = 'basic';
  bool _batchRunning = false;
  bool _batchSaving = false;
  int _batchDone = 0;
  String _batchHint = '';

  bool get _singleBusy => _busy || _upBusy || _aiCenBusy;
  bool get _batchLocked => _batchRunning || _batchSaving;

  String _bUp = 'none'; // 'none'|'fast2'|'fast4'|'ai2'|'ai4'|'ai6b2'|'ai6b4'|'aisharp2'|'aisharp4'|'nai2'|'nai4'
  bool _bTuneOn = false;
  double _bBright = 100, _bContrast = 100, _bSat = 100, _bWarm = 0, _bVig = 0;
  String _bCrop = 'none';
  String _bTrans = 'none';
  bool _bWmOn = false;
  bool _bComicOn = false;
  final _bComicCtl = TextEditingController();
  String _bExtra = 'none'; // 'none'|'enc'|'dec'|'disguise'|'extract'
  PickedImage? _bCover;
  bool _bNuclear = true;
  StripFormat _bFmt = StripFormat.jpg;
  int _bMaxSide = 0;
  String _bNaming = 'rand'; // 'rand'|'date'

  @override
  void initState() {
    super.initState();
    _cenTxCtl.addListener(_onCenTxChanged);
    pendingToolboxImage.addListener(_onPendingToolboxImage);
    _refreshUpscaleCacheState();
    _refreshAiCensorCacheState();
    if (widget.initialImage != null) {
      final initBytes = widget.initialImage!;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (_mode != 'studio') {
          setState(() => _mode = 'studio');
        }
        await _setSingleImage(initBytes, 'gallery_${_randHex(4)}.png');
        if (!mounted) return;
        _snack('已载入图片到工具箱');
      });
    } else if (pendingToolboxImage.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _consumePendingToolboxImage();
      });
    }
  }

  @override
  void dispose() {
    pendingToolboxImage.removeListener(_onPendingToolboxImage);
    _cenTxCtl.removeListener(_onCenTxChanged);
    _cenTxCtl.dispose();
    _wmTextCtl.dispose();
    _comicCtl.dispose();
    _tagCtl.dispose();
    _bComicCtl.dispose();
    super.dispose();
  }

  void _onPendingToolboxImage() {
    if (pendingToolboxImage.value != null) {
      _consumePendingToolboxImage();
    }
  }

  Future<void> _consumePendingToolboxImage() async {
    final bytes = pendingToolboxImage.value;
    if (bytes == null) return;
    pendingToolboxImage.value = null;
    if (!mounted) return;
    if (_mode != 'studio') {
      setState(() => _mode = 'studio');
    }
    await _setSingleImage(bytes, 'gallery_${_randHex(4)}.png');
    if (!mounted) return;
    _snack('已从图库载入图片');
  }

  void _onCenTxChanged() {
    final s = _cenTxCtl.value.getMaxScaleOnAxis().clamp(1.0, 4.0);
    if ((s - _cenZoom).abs() > 0.01 && mounted) {
      setState(() => _cenZoom = s);
    }
  }

  void _resetCenZoom() {
    _cenTxCtl.value = Matrix4.identity();
    if (mounted) setState(() => _cenZoom = 1.0);
  }

  void _stepCenZoom(double factor) {
    final curMat = _cenTxCtl.value;
    final curScale = curMat.getMaxScaleOnAxis().clamp(1.0, 4.0);
    final next = (curScale * factor).clamp(1.0, 4.0);
    if (next <= 1.001) {
      _resetCenZoom();
      return;
    }
    final curTx = curMat.storage[12];
    final curTy = curMat.storage[13];
    final cx = _cenViewport.width / 2.0;
    final cy = _cenViewport.height / 2.0;
    final ratio = next / curScale;
    final ntx = cx - (cx - curTx) * ratio;
    final nty = cy - (cy - curTy) * ratio;
    _cenTxCtl.value = Matrix4.translationValues(ntx, nty, 0.0)
      ..multiply(Matrix4.diagonal3Values(next, next, 1.0));
    setState(() => _cenZoom = next);
  }

  Offset? _cenToRel(Offset localPos) {
    final rb = _cenImgKey.currentContext?.findRenderObject() as RenderBox?;
    if (rb == null || rb.size.width <= 0 || rb.size.height <= 0) return null;
    return Offset(
      (localPos.dx / rb.size.width).clamp(0.0, 1.0),
      (localPos.dy / rb.size.height).clamp(0.0, 1.0),
    );
  }

  bool get _hasSameAspectRatio {
    if (_origW <= 0 || _origH <= 0 || _imgW <= 0 || _imgH <= 0) return true;
    final rOrig = _origW / _origH;
    final rWork = _imgW / _imgH;
    return ((rOrig - rWork).abs() / math.max(rOrig, rWork)) <= 0.02;
  }

  bool get _hasEdited =>
      _origBytes != null &&
      _workBytes != null &&
      !identical(_origBytes, _workBytes) &&
      _tool != 'censor';

  bool get _canCompare => _hasEdited && _hasSameAspectRatio;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmtSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }

  String _randHex(int len) {
    final r = math.Random.secure();
    return List.generate(len, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  Future<void> _setSingleImage(Uint8List bytes, String name) async {
    final sz = await StudioLabEngine.probeSize(bytes);
    final meta = readImageText(bytes);
    if (!mounted) return;
    setState(() {
      _origBytes = bytes;
      _workBytes = bytes;
      _srcName = name;
      _origW = sz?.width ?? 0;
      _origH = sz?.height ?? 0;
      _imgW = _origW;
      _imgH = _origH;
      _hist
        ..clear()
        ..add(bytes);
      _compareMode = false;
      _peekingOrig = false;
      _cenPanMode = false;
      _cenDrawing = false;
      _cenHoverRel = null;
      _cenTxCtl.value = Matrix4.identity();
      _cenZoom = 1.0;
      _expInfo = '';
      _cryptoInfo = '';
      _metaMap = meta;
      _bright = 100;
      _contrast = 100;
      _sat = 100;
      _warm = 0;
      _vignette = 0;
    });
  }

  Future<void> _pickSingle() async {
    if (_singleBusy) return;
    final picked = await pickImage(context);
    if (!mounted || picked == null) return;
    await _setSingleImage(picked.bytes, picked.name);
  }

  Future<void> _pushWork(Uint8List nextBytes, {String? toastMsg}) async {
    final sz = await StudioLabEngine.probeSize(nextBytes);
    if (!mounted) return;
    final wasCompare = _compareMode;
    setState(() {
      _workBytes = nextBytes;
      if (sz != null) {
        _imgW = sz.width;
        _imgH = sz.height;
      }
      _hist.add(nextBytes);
      if (_hist.length > 16) _hist.removeAt(0);
      if (!_hasSameAspectRatio && _compareMode) {
        _compareMode = false;
        _peekingOrig = false;
      }
    });
    if (wasCompare && !_hasSameAspectRatio) {
      _snack('裁切或旋转改变了画面比例，已切换为长按对比原图');
    } else if (toastMsg != null) {
      _snack(toastMsg);
    }
  }

  Future<void> _undo() async {
    if (_singleBusy) return;
    if (_hist.length <= 1) {
      _snack('已经回到最初原图');
      return;
    }
    _hist.removeLast();
    final prev = _hist.last;
    final sz = await StudioLabEngine.probeSize(prev);
    if (!mounted) return;
    setState(() {
      _workBytes = prev;
      if (sz != null) {
        _imgW = sz.width;
        _imgH = sz.height;
      }
      if (_hist.length <= 1 ||
          identical(_origBytes, prev) ||
          !_hasSameAspectRatio) {
        _compareMode = false;
        _peekingOrig = false;
      }
    });
    _snack('已撤销一步');
  }

  Future<void> _resetOrig() async {
    if (_singleBusy || _origBytes == null) return;
    await _setSingleImage(_origBytes!, _srcName);
    _snack('已重置为原图');
  }

  Future<void> _runBusy(String text, Future<void> Function() task) async {
    if (_singleBusy) return;
    setState(() {
      _busy = true;
      _busyText = text;
    });
    try {
      await task();
    } catch (e) {
      _snack('处理失败：$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyText = '';
        });
      }
    }
  }

  // ==================== 单图精修核心动作 ====================
  Future<void> _quickSaveWork() async {
    final src = _workBytes;
    if (src == null) {
      _snack('当前画布还没有图片');
      return;
    }
    if (_busy || _upBusy || _aiCenBusy) return;
    try {
      final res = await saveBytesToGallery(
        src,
        prefix: 'xiaomao_$_tool',
        format: StripFormat.png,
        nuclearClean: false,
        category: SaveCategory.toolbox,
      );
      _snack('${res.message}（${_fmtSize(src.length)}）');
    } catch (e) {
      _snack('保存失败：$e');
    }
  }

  Future<void> _doExport() async {
    final src = _workBytes;
    if (src == null) {
      _snack('请先打开一张图片');
      return;
    }
    await _runBusy('正在执行六重核弹去数据并导出…', () async {
      Uint8List out;
      if (_expNuclear) {
        out = await NuclearStrip.clean(
          src,
          format: _expFormat,
          maxSide: _expMaxSide,
        );
      } else {
        out = (await ImageToolbox.compressAndStrip(
          src,
          maxSide: _expMaxSide,
          asJpg: _expFormat == StripFormat.jpg,
        ))
            .bytes;
      }
      final res = await saveBytesToGallery(
        out,
        prefix: 'pixiv',
        format: _expFormat,
        nuclearClean: false,
        category: SaveCategory.toolbox,
      );
      if (!mounted) return;
      setState(() => _expInfo = '${res.message}（${_fmtSize(out.length)}）');
      _snack(res.message);
    });
  }

  Future<void> _refreshUpscaleCacheState() async {
    final m = await AiUpscaleEngine.cachedMap();
    if (!mounted) return;
    bool diff = m.length != _upCachedMap.length;
    if (!diff) {
      for (final e in m.entries) {
        if (_upCachedMap[e.key] != e.value) {
          diff = true;
          break;
        }
      }
    }
    if (diff) setState(() => _upCachedMap = m);
  }

  Future<(Uint8List, double)> _runNaiCloudUpscale(
    Uint8List src,
    int scale, {
    void Function(double pct, String status)? onProg,
  }) async {
    onProg?.call(0.12, '编码原图并直连 NovelAI 官方超分…');
    final sz = await StudioLabEngine.probeSize(src);
    final b64 = base64Encode(src);
    onProg?.call(0.38, 'NovelAI 官方云端超分推理中（约 5~15 秒）…');
    final bytes = await NaiClient.upscale(
      token: Store.naiToken,
      imageBase64: b64,
      width: sz?.width ?? 832,
      height: sz?.height ?? 1216,
      scale: scale == 2 ? 2 : 4,
      accountBase: Store.naiAccountBase,
    );
    onProg?.call(0.90, '超分完成');
    return (bytes, 0.0);
  }

  Future<void> _doUpscale() async {
    final src = _workBytes;
    if (src == null) {
      _snack('请先打开一张图片');
      return;
    }
    if (_singleBusy) return;
    setState(() {
      _upBusy = true;
      _upCancel = false;
      _upPct = 0.02;
      _upStatus = '准备超分…';
    });
    final sw = Stopwatch()..start();
    try {
      Uint8List out;
      String tag;
      if (_upEngine == 'fast') {
        setState(() {
          _upPct = 0.35;
          _upStatus = '正在执行极速 $_upScale× 线条重构…';
        });
        out = await StudioLabEngine.upscale(
          src,
          scale: _upScale,
          sharpPct: _upSharp,
        );
        tag = '极速锐化';
      } else if (_upEngine == 'nai') {
        final (bytes, cost) = await _runNaiCloudUpscale(
          src,
          _upScale,
          onProg: (p, st) {
            if (mounted) {
              setState(() {
                _upPct = p;
                _upStatus = st;
              });
            }
          },
        );
        out = bytes;
        tag = cost > 0 ? 'NAI 官方 · 扣 $cost 分' : 'NAI 官方 · 白名单免扣';
      } else {
        final sp = AiUpscaleEngine.specOf(_upModel);
        out = await AiUpscaleEngine.upscale(
          src,
          modelKey: _upModel,
          scale: _upScale,
          onProg: (p, st) {
            if (mounted) {
              setState(() {
                _upPct = p;
                _upStatus = st;
              });
            }
          },
          isCancelled: () => _upCancel,
        );
        tag = '${sp.short} 原生 AI';
        _refreshUpscaleCacheState();
      }
      sw.stop();
      final sec = (sw.elapsedMilliseconds / 1000.0).toStringAsFixed(1);
      await _pushWork(out);
      if (mounted) {
        setState(() {
          _upBusy = false;
          _upPct = 1.0;
          _upStatus = '超分完成 · $_imgW×$_imgH · ${sec}s（$tag）';
          _compareMode = _canCompare;
        });
      }
      _snack(_compareMode
          ? '$_upScale× 超分完成（$tag），已自动开启拉杆对比'
          : '$_upScale× 超分完成（$tag）');
    } catch (e) {
      if (mounted) {
        final cancelled = e.toString().contains('已取消');
        setState(() {
          _upBusy = false;
          _upStatus = cancelled ? '已取消超分' : '超分失败：$e';
        });
        _snack(_upStatus);
      }
    }
  }

  Future<void> _doApplyTune() async {
    final src = _workBytes;
    if (src == null) return;
    final p = LabTuneParams(
      brightness: _bright,
      contrast: _contrast,
      saturation: _sat,
      warmth: _warm,
      vignette: _vignette,
    );
    if (p.isIdentity) {
      _snack('当前未调整参数');
      return;
    }
    await _runBusy('正在应用调色增强…', () async {
      final out = await StudioLabEngine.adjustColor(src, p);
      await _pushWork(out, toastMsg: '调色已应用到画布');
      if (mounted) {
        setState(() {
          _bright = 100;
          _contrast = 100;
          _sat = 100;
          _warm = 0;
          _vignette = 0;
        });
      }
    });
  }

  Future<void> _doCrop(int rw, int rh) async {
    final src = _workBytes;
    if (src == null) return;
    await _runBusy('正在裁切…', () async {
      final out = await StudioLabEngine.cropRatio(src, rw, rh);
      await _pushWork(out, toastMsg: '已居中裁切为 $rw:$rh');
    });
  }

  Future<void> _doTransform(String op) async {
    final src = _workBytes;
    if (src == null) return;
    await _runBusy('正在变换…', () async {
      final out = await StudioLabEngine.transform(src, op);
      await _pushWork(out);
    });
  }

  Future<void> _refreshAiCensorCacheState() async {
    final c = await AiCensorEngine.isModelCached();
    if (mounted && c != _aiCenCached) {
      setState(() => _aiCenCached = c);
    }
  }

  AiCensorOptions get _curAiCensorOpts => AiCensorOptions(
        nipple: _aiCenNipple,
        pussy: _aiCenPussy,
        penis: _aiCenPenis,
        tta: _aiCenTta,
        conf: _aiCenConf,
        padPct: _aiCenPad,
      );

  Future<void> _runSingleAiCensor() async {
    final src = _workBytes;
    if (src == null) {
      _snack('请先选择一张图片');
      return;
    }
    if (_singleBusy) return;
    setState(() {
      _aiCenBusy = true;
      _aiCenPct = 0.02;
      _aiCenStatus = '准备启动本地 AI 打码引擎…';
    });
    final sw = Stopwatch()..start();
    try {
      final (out, boxes) = await AiCensorEngine.autoCensor(
        src,
        mode: _cenMode,
        grain: _cenGrain,
        opts: _curAiCensorOpts,
        onProg: (p, st) {
          if (mounted) {
            setState(() {
              _aiCenPct = p;
              _aiCenStatus = st;
            });
          }
        },
      );
      sw.stop();
      final sec = (sw.elapsedMilliseconds / 1000.0).toStringAsFixed(2);
      final cached = await AiCensorEngine.isModelCached();
      if (!mounted) return;
      if (boxes.isEmpty) {
        setState(() {
          _aiCenBusy = false;
          _aiCenCached = cached;
          _aiCenPct = 1.0;
          _aiCenStatus = '未检出隐私部位（耗时 ${sec}s，可调低灵敏度重试）';
        });
        _snack('未检出需要打码的隐私部位，可适当调低灵敏度');
        return;
      }
      await _pushWork(out);
      if (!mounted) return;
      final sum = AiCensorEngine.summarize(boxes);
      setState(() {
        _aiCenBusy = false;
        _aiCenCached = cached;
        _aiCenPct = 1.0;
        _aiCenStatus = '已自动打码 ${boxes.length} 处（$sum）· ${sec}s';
      });
      _snack('AI 已自动打码 ${boxes.length} 处（$sum），不满意可随时撤销或手动补画');
    } catch (e) {
      if (mounted) {
        setState(() {
          _aiCenBusy = false;
          _aiCenStatus = '识别失败：$e';
        });
        _snack('AI 打码失败：$e');
      }
    }
  }

  Future<void> _doCensorStroke(List<Offset> pts) async {
    final src = _workBytes;
    if (src == null || pts.isEmpty || _singleBusy) {
      if (mounted && _livePts.isNotEmpty) setState(() => _livePts = []);
      return;
    }
    try {
      await _runBusy('打码渲染中…', () async {
        final out = await StudioLabEngine.applyCensor(src, [
          LabCensorStroke(
            shape: _cenShape,
            mode: _cenMode,
            brushRatio: (_cenBrush / 600.0).clamp(0.015, 0.2),
            grain: _cenGrain,
            points: pts,
          ),
        ]);
        await _pushWork(out);
      });
    } finally {
      if (mounted) {
        setState(() {
          _livePts = [];
          _cenDrawing = false;
        });
      }
    }
  }

  Future<void> _doCommitWatermark() async {
    final src = _workBytes;
    if (src == null) {
      _snack('请先打开一张图片');
      return;
    }
    final cfg = _wmCfg.copyWith(text: _wmTextCtl.text);
    await _runBusy('正在盖上专属水印…', () async {
      final out = await StudioLabEngine.applyWatermark(src, cfg);
      await _pushWork(out, toastMsg: '已盖上水印，可继续编辑或导出');
    });
  }

  Future<void> _doCommitComic() async {
    final src = _workBytes;
    if (src == null || _comicCtl.text.trim().isEmpty) {
      _snack('请先选图并输入台词');
      return;
    }
    await _runBusy('正在渲染漫画气泡…', () async {
      final out = await ImageToolbox.renderComicCaption(
        src,
        text: _comicCtl.text,
        relX: _comicX,
        relY: _comicY,
        fontScale: _comicScale,
        bubble: _comicBubble,
        vertical: _comicVert,
      );
      await _pushWork(out, toastMsg: '已印上台词，可继续叠加');
    });
  }

  Future<void> _doGilbert(bool decrypt) async {
    final src = _workBytes;
    if (src == null) {
      _snack('请先打开一张图片');
      return;
    }
    await _runBusy(decrypt ? '正在 Gilbert2D 还原…' : '正在 Gilbert2D 混淆加密…',
        () async {
      final out = await ImageToolbox.gilbertScramble(src, decrypt: decrypt);
      await _pushWork(out);
      if (mounted) {
        setState(() =>
            _cryptoInfo = decrypt ? 'Gilbert2D 像素还原完成' : 'Gilbert2D 混淆加密完成');
      }
      _snack(_cryptoInfo);
    });
  }

  Future<void> _doDisguiseSave() async {
    final cov = _workBytes;
    final sec = _apSecret?.bytes;
    if (cov == null || sec == null) {
      _snack('请先载入封面图到画布，并选择秘密原图');
      return;
    }
    await _runBusy('正在合成 XMPK 伪装 PNG…', () async {
      final out = await ImageToolbox.disguisePng(cov, sec);
      final r = await saveBytesToGallery(
        out,
        prefix: 'disguise',
        format: StripFormat.png,
        nuclearClean: false,
        category: SaveCategory.toolbox,
      );
      if (mounted) setState(() => _cryptoInfo = r.message);
      _snack(r.message);
    });
  }

  Future<void> _doExtractDisguise() async {
    if (_singleBusy) return;
    final picked = await pickImage(context);
    if (!mounted || picked == null) return;
    await _runBusy('正在扫描 PNG 尾部隐藏内容…', () async {
      final extracted = ImageToolbox.extractDisguisedPng(picked.bytes);
      if (extracted == null) {
        _snack('未检测到隐藏内容');
        return;
      }
      await _setSingleImage(extracted, 'extracted_${_randHex(4)}.png');
      if (mounted) {
        setState(() => _cryptoInfo = '提取成功，已载入主画布（${_fmtSize(extracted.length)}）');
      }
      _snack('提取成功并已载入画布');
    });
  }

  Future<void> _runTagTranslate() async {
    final raw = _tagCtl.text.trim();
    if (raw.isEmpty) return;
    setState(() => _tagBusy = true);
    final parts = raw
        .split(RegExp(r'[,，\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final rows = <({String tag, String cn})>[];
    for (final p in parts) {
      final clean = p
          .replaceAll(RegExp(r'^-?\d+(\.\d+)?::'), '')
          .replaceAll('::', '')
          .replaceAll(RegExp(r'^[\{\[\(]+|[\}\]\)]+$'), '')
          .trim();
      String cn = '';
      if (clean.isNotEmpty && TagDictService.isLocalReady) {
        try {
          final res = await TagDictService.suggest(
            clean,
            limit: 3,
            allowRemoteFallback: false,
          );
          for (final it in res) {
            final t =
                (it['tag'] ?? '').toString().toLowerCase().replaceAll('_', ' ');
            final target = clean.toLowerCase().replaceAll('_', ' ');
            if (t == target || cn.isEmpty) {
              cn = (it['cn'] ?? '').toString();
              if (t == target) break;
            }
          }
        } catch (_) {}
      }
      rows.add((tag: p, cn: cn));
    }
    if (mounted) {
      setState(() {
        _tagRows = rows;
        _tagBusy = false;
      });
    }
  }

  static const _dropImgExts = {'.png', '.jpg', '.jpeg', '.webp', '.bmp'};

  bool _isDropImgFile(String path) {
    final lo = path.toLowerCase();
    for (final ext in _dropImgExts) {
      if (lo.endsWith(ext)) return true;
    }
    return false;
  }

  Future<void> _handleDroppedPaths(List<String> rawPaths) async {
    if (rawPaths.isEmpty || !mounted) return;
    final files = <File>[];
    for (final p in rawPaths) {
      try {
        final type = FileSystemEntity.typeSync(p);
        if (type == FileSystemEntityType.file) {
          if (_isDropImgFile(p)) files.add(File(p));
        } else if (type == FileSystemEntityType.directory) {
          final dir = Directory(p);
          await for (final ent in dir.list(recursive: false, followLinks: false)) {
            if (ent is File && _isDropImgFile(ent.path)) {
              files.add(ent);
            }
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (files.isEmpty) {
      _snack('未检测到支持的图片文件（支持 PNG / JPG / WebP / BMP）');
      return;
    }

    if (_mode == 'studio' && files.length == 1) {
      if (_singleBusy) {
        _snack('当前正在处理图片，请稍后再拖入');
        return;
      }
      try {
        final f = files.first;
        final bytes = await f.readAsBytes();
        final name = f.path.split(Platform.pathSeparator).last;
        await _setSingleImage(bytes, name);
        _snack('已拖入图片：$name');
      } catch (e) {
        _snack('读取拖入图片失败：$e');
      }
      return;
    }

    if (_batchLocked) {
      _snack('批量流水线正在运行或保存中，请等待完成后再拖入');
      return;
    }

    final added = <LabBatchItem>[];
    for (final f in files) {
      try {
        final bytes = await f.readAsBytes();
        final name = f.path.split(Platform.pathSeparator).last;
        added.add(LabBatchItem(
          id: _batchSeq++,
          name: name,
          origBytes: bytes,
        ));
      } catch (_) {}
    }
    if (!mounted || added.isEmpty) return;
    final switched = _mode != 'batch';
    setState(() {
      if (switched) _mode = 'batch';
      _batchItems.addAll(added);
    });
    _snack(switched
        ? '已自动切换至批量流水线，并拖入 ${added.length} 张图片'
        : '已拖入 ${added.length} 张图片到批量队列');
  }

  // ==================== 批量流水线核心动作 ====================
  Future<void> _batchAddMulti() async {
    if (_batchLocked) return;
    final list = await pickMultipleImages(context: context, allowServer: true);
    if (list.isEmpty || !mounted) return;
    setState(() {
      for (final f in list) {
        _batchItems.add(LabBatchItem(
          id: _batchSeq++,
          name: f.name,
          origBytes: f.bytes,
        ));
      }
    });
    _snack('已添加 ${list.length} 张图片到批量队列');
  }

  Future<void> _openBatchCensor(int index) async {
    if (_batchLocked) return;
    if (_batchItems.isEmpty) {
      _snack('请先批量添加图片');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BatchCensorDialog(
        items: _batchItems,
        initialIndex: index,
        aiOptions: _curAiCensorOpts,
      ),
    );
    if (changed == true && mounted) {
      setState(() {
        _batchDone = _batchItems
            .where((e) => e.status == 'done' || e.status == 'err')
            .length;
      });
    }
  }

  Future<bool> _validateBatchConfig() async {
    if (_bAiCensor && !_aiCenNipple && !_aiCenPussy && !_aiCenPenis) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Cat.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('未选择打码部位', style: TextStyle(fontSize: 16)),
          content: Text(
            '已开启「批量 AI 自动隐私打码」，但「乳头 / 女性私处 / 男性私处」已全部取消勾选。\n\n请至少勾选一个部位，或关闭批量 AI 自动打码后再开始。',
            style: TextStyle(fontSize: 13, color: Cat.ink, height: 1.5),
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return false;
    }
    if (_bExtra == 'disguise' && _bCover == null) {
      setState(() => _batchOpen = 'crypto');
      _snack('请先在「⑦ 批量混淆与伪装」中上传表面封面图');
      return false;
    }
    return true;
  }

  Future<void> _processSingleBatchItem(
    LabBatchItem it,
    int seqNum,
    int total, {
    required String dayStr,
    required String ext,
  }) async {
    if (!mounted) return;
    setState(() {
      it.status = 'run';
      _batchHint = '正在处理 $seqNum/$total：${it.name}';
    });
    try {
      if (_bExtra == 'extract') {
        final extracted = ImageToolbox.extractDisguisedPng(it.origBytes);
        if (extracted == null) throw Exception('未检测到隐藏图');
        it.outBytes = extracted;
        it.outName = _bNaming == 'date'
            ? '${dayStr}_${seqNum.toString().padLeft(3, '0')}.png'
            : 'extract_${_randHex(6)}.png';
        it.status = 'done';
        return;
      }

      Uint8List cur = it.activeBytes;

      // 批量 AI 自动隐私打码（未手动打码的图自动运行）
      if (_bAiCensor && !it.censored) {
        if (mounted) {
          setState(
              () => _batchHint = 'AI 自动识别隐私部位 ($seqNum/$total)…');
        }
        final (censoredBytes, _) = await AiCensorEngine.autoCensor(
          cur,
          mode: _cenMode,
          grain: _cenGrain,
          opts: _curAiCensorOpts,
          onProg: (_, st) {
            if (mounted) {
              setState(() => _batchHint = '($seqNum/$total) $st');
            }
          },
        );
        cur = censoredBytes;
      }

      // 裁切
      if (_bCrop != 'none') {
        final sp = _bCrop.split(':').map(int.parse).toList();
        cur = await StudioLabEngine.cropRatio(cur, sp[0], sp[1]);
      }
      // 旋转镜像
      if (_bTrans != 'none') {
        cur = await StudioLabEngine.transform(cur, _bTrans);
      }
      // 调色
      if (_bTuneOn) {
        cur = await StudioLabEngine.adjustColor(
          cur,
          LabTuneParams(
            brightness: _bBright,
            contrast: _bContrast,
            saturation: _bSat,
            warmth: _bWarm,
            vignette: _bVig,
          ),
        );
      }
      // 超分（极速 / 本地三档 ONNX AI / NAI 官方云端）
      if (_bUp == 'fast2' || _bUp == 'fast4') {
        cur = await StudioLabEngine.upscale(
          cur,
          scale: _bUp == 'fast4' ? 4 : 2,
          sharpPct: _upSharp,
        );
      } else if (_bUp == 'nai2' || _bUp == 'nai4') {
        final (bytes, _) = await _runNaiCloudUpscale(
          cur,
          _bUp == 'nai4' ? 4 : 2,
          onProg: (_, st) {
            if (mounted) {
              setState(() => _batchHint = '($seqNum/$total) $st');
            }
          },
        );
        cur = bytes;
      } else if (_bUp != 'none') {
        final sc = _bUp.endsWith('4') ? 4 : 2;
        final mk = _bUp.startsWith('ai6b')
            ? 'anime6b'
            : (_bUp.startsWith('aisharp') ? 'animesharp' : 'animev3');
        cur = await AiUpscaleEngine.upscale(
          cur,
          modelKey: mk,
          scale: sc,
          onProg: (_, st) {
            if (mounted) {
              setState(() => _batchHint = '($seqNum/$total) $st');
            }
          },
        );
      }
      // 漫画嵌字
      if (_bComicOn && _bComicCtl.text.trim().isNotEmpty) {
        cur = await ImageToolbox.renderComicCaption(
          cur,
          text: _bComicCtl.text,
          relX: _comicX,
          relY: _comicY,
          fontScale: _comicScale,
          bubble: _comicBubble,
          vertical: _comicVert,
        );
      }
      // 印水印
      if (_bWmOn) {
        cur = await StudioLabEngine.applyWatermark(
          cur,
          _wmCfg.copyWith(text: _wmTextCtl.text),
        );
      }
      // 混淆 / 伪装 / 去数据
      Uint8List out;
      if (_bExtra == 'enc' || _bExtra == 'dec') {
        out = await ImageToolbox.gilbertScramble(cur, decrypt: _bExtra == 'dec');
      } else if (_bExtra == 'disguise' && _bCover != null) {
        final inner = _bNuclear
            ? await NuclearStrip.clean(cur, format: _bFmt, maxSide: _bMaxSide)
            : cur;
        out = await ImageToolbox.disguisePng(_bCover!.bytes, inner);
      } else {
        out = _bNuclear
            ? await NuclearStrip.clean(cur, format: _bFmt, maxSide: _bMaxSide)
            : (await ImageToolbox.compressAndStrip(
                cur,
                maxSide: _bMaxSide,
                asJpg: _bFmt == StripFormat.jpg,
              ))
                .bytes;
      }
      it.outBytes = out;
      it.outName = _bNaming == 'date'
          ? '${dayStr}_${seqNum.toString().padLeft(3, '0')}.$ext'
          : 'pixiv_${_randHex(6)}.$ext';
      it.status = 'done';
    } catch (_) {
      it.status = 'err';
    }
  }

  Future<void> _runBatchPipeline() async {
    if (_batchItems.isEmpty || _batchLocked) return;
    if (!await _validateBatchConfig()) return;
    if (!mounted) return;

    setState(() {
      _batchRunning = true;
      _batchDone = 0;
      _batchHint = '正在启动流水线…';
    });
    final now = DateTime.now();
    final dayStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final forcePng = _bExtra != 'none';
    final ext = forcePng ? 'png' : (_bFmt == StripFormat.jpg ? 'jpg' : 'png');

    for (int i = 0; i < _batchItems.length; i++) {
      if (!mounted) break;
      await _processSingleBatchItem(
        _batchItems[i],
        i + 1,
        _batchItems.length,
        dayStr: dayStr,
        ext: ext,
      );
      _batchDone++;
      if (mounted) setState(() {});
    }
    if (mounted) {
      final errCnt = _batchItems.where((e) => e.status == 'err').length;
      setState(() {
        _batchRunning = false;
        _batchHint = errCnt > 0
            ? '处理完成，其中 $errCnt 张失败，可一键重试'
            : '全部 ${_batchItems.length} 张处理完成';
      });
      _refreshUpscaleCacheState();
      _refreshAiCensorCacheState();
      _snack(errCnt > 0
          ? '批量流水线完成，$errCnt 张失败，可点「重试失败项」单独重跑'
          : '批量流水线处理完成，可批量保存或导出 ZIP');
    }
  }

  Future<void> _retryFailedBatchItems() async {
    if (_batchLocked) return;
    final failedIndices = <int>[];
    for (int i = 0; i < _batchItems.length; i++) {
      if (_batchItems[i].status == 'err') failedIndices.add(i);
    }
    if (failedIndices.isEmpty) return;
    if (!await _validateBatchConfig()) return;
    if (!mounted) return;

    setState(() {
      _batchRunning = true;
      _batchDone = _batchItems.where((e) => e.status == 'done').length;
      _batchHint = '正在重试 ${failedIndices.length} 个失败项…';
    });
    final now = DateTime.now();
    final dayStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final forcePng = _bExtra != 'none';
    final ext = forcePng ? 'png' : (_bFmt == StripFormat.jpg ? 'jpg' : 'png');

    int ok = 0;
    for (int k = 0; k < failedIndices.length; k++) {
      if (!mounted) break;
      final idx = failedIndices[k];
      if (idx >= _batchItems.length) continue;
      await _processSingleBatchItem(
        _batchItems[idx],
        idx + 1,
        _batchItems.length,
        dayStr: dayStr,
        ext: ext,
      );
      if (_batchItems[idx].status == 'done') ok++;
      _batchDone++;
      if (mounted) setState(() {});
    }
    if (mounted) {
      setState(() {
        _batchRunning = false;
        _batchDone =
            _batchItems.where((e) => e.status == 'done' || e.status == 'err').length;
        _batchHint = '重试完成：成功 $ok / ${failedIndices.length} 张';
      });
      _refreshUpscaleCacheState();
      _refreshAiCensorCacheState();
      _snack('失败项重试完成：成功 $ok / ${failedIndices.length} 张');
    }
  }

  Future<void> _rerunSingleBatchItem(int idx) async {
    if (_batchLocked || idx < 0 || idx >= _batchItems.length) return;
    if (!await _validateBatchConfig()) return;
    if (!mounted) return;

    final it = _batchItems[idx];
    setState(() {
      _batchRunning = true;
      _batchHint = '正在单独重跑：${it.name}';
    });
    final now = DateTime.now();
    final dayStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final forcePng = _bExtra != 'none';
    final ext = forcePng ? 'png' : (_bFmt == StripFormat.jpg ? 'jpg' : 'png');

    await _processSingleBatchItem(
      it,
      idx + 1,
      _batchItems.length,
      dayStr: dayStr,
      ext: ext,
    );
    if (!mounted) return;
    setState(() {
      _batchRunning = false;
      _batchHint = it.status == 'done'
          ? '单张重跑完成：${it.name}'
          : '单张重跑失败：${it.name}';
    });
    _refreshUpscaleCacheState();
    _refreshAiCensorCacheState();
    _snack(it.status == 'done' ? '已重新处理「${it.name}」' : '重新处理「${it.name}」失败');
  }

  Future<void> _showBatchCompareDialog(int idx) async {
    if (_batchLocked || idx < 0 || idx >= _batchItems.length) return;
    final it = _batchItems[idx];
    final out = it.outBytes;
    if (out == null) return;

    final origSz = await StudioLabEngine.probeSize(it.origBytes);
    final outSz = await StudioLabEngine.probeSize(out);
    if (!mounted) return;
    bool canSlider = true;
    if (origSz != null &&
        outSz != null &&
        origSz.width > 0 &&
        origSz.height > 0 &&
        outSz.width > 0 &&
        outSz.height > 0) {
      final r1 = origSz.width / origSz.height;
      final r2 = outSz.width / outSz.height;
      canSlider = ((r1 - r2).abs() / math.max(r1, r2)) <= 0.02;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        bool showOrig = false;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final sz = MediaQuery.sizeOf(ctx);
            final w = (sz.width * 0.9).clamp(300.0, 920.0);
            final h = (sz.height * 0.82).clamp(360.0, 760.0);
            return Dialog(
              backgroundColor: Cat.card,
              insetPadding: const EdgeInsets.all(14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: Cat.line),
              ),
              child: SizedBox(
                width: w,
                height: h,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  it.outName.isNotEmpty ? it.outName : it.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Cat.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  canSlider
                                      ? '${_fmtSize(it.origBytes.length)} → ${_fmtSize(out.length)} · 左右拖动拉杆对比，双指或滚轮缩放'
                                      : '${_fmtSize(it.origBytes.length)} → ${_fmtSize(out.length)} · 裁切/旋转已改变比例，点击上方切换原图与处理后',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(fontSize: 11, color: Cat.muted),
                                ),
                              ],
                            ),
                          ),
                          if (!canSlider) ...[
                            const SizedBox(width: 6),
                            _choiceChip(
                              '原图',
                              showOrig,
                              () => setDlgState(() => showOrig = true),
                            ),
                            const SizedBox(width: 4),
                            _choiceChip(
                              '处理后',
                              !showOrig,
                              () => setDlgState(() => showOrig = false),
                            ),
                          ],
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(Icons.close_rounded, color: Cat.ink),
                            tooltip: '关闭',
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.35),
                            child: canSlider
                                ? BeforeAfterSlider(
                                    beforeBytes: it.origBytes,
                                    afterBytes: out,
                                    beforeLabel: '原图',
                                    afterLabel: '处理后',
                                    enableZoom: true,
                                  )
                                : InteractiveViewer(
                                    minScale: 1.0,
                                    maxScale: 4.0,
                                    child: Center(
                                      child: Image.memory(
                                        showOrig ? it.origBytes : out,
                                        fit: BoxFit.contain,
                                        gaplessPlayback: true,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            onPressed: _batchLocked
                                ? null
                                : () {
                                    Navigator.of(ctx).pop();
                                    _rerunSingleBatchItem(idx);
                                  },
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('单独重跑此张'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _batchSaveAllToGallery() async {
    if (_batchLocked) return;
    final done = _batchItems.where((e) => e.status == 'done' && e.outBytes != null).toList();
    if (done.isEmpty) return;
    setState(() => _batchSaving = true);
    try {
      final batchSub = makeBatchFolderName(done.length, label: '批次');
      int ok = 0;
      String? lastPath;
      for (final it in done) {
        final isPng = it.outName.toLowerCase().endsWith('.png');
        final r = await saveBytesToGallery(
          it.outBytes!,
          prefix: it.outName.replaceAll(RegExp(r'\.[^.]+$'), ''),
          format: isPng ? StripFormat.png : StripFormat.jpg,
          nuclearClean: false,
          category: SaveCategory.batch,
          subFolder: batchSub,
        );
        if (r.ok) {
          ok++;
          if (r.savedPath != null) lastPath = r.savedPath;
        }
      }
      if (!mounted) return;
      if (DesktopUtils.isDesktop && ok > 0) {
        final targetDir = lastPath != null
            ? File(lastPath).parent.path
            : (await desktopCategoryDayDir(SaveCategory.batch, subFolder: batchSub)).path;
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('已保存 $ok / ${done.length} 张到：$targetDir'),
            action: SnackBarAction(
              label: '打开目录',
              onPressed: () => DesktopUtils.openFolder(targetDir),
            ),
          ));
      } else {
        _snack('已保存 $ok / ${done.length} 张到相册「${SaveCategory.batch.albumName}」');
      }
    } finally {
      if (mounted) setState(() => _batchSaving = false);
    }
  }

  Future<void> _batchExportZip() async {
    if (_batchLocked || _singleBusy) return;
    final done = _batchItems.where((e) => e.status == 'done' && e.outBytes != null).toList();
    if (done.isEmpty) return;
    setState(() => _batchSaving = true);
    try {
      await _runBusy('正在本地打包 ZIP（${done.length} 张）…', () async {
        final zipBytes = await StudioLabEngine.buildZip(
          done.map((e) => (name: e.outName, bytes: e.outBytes!)).toList(),
        );
        final batchName = makeBatchFolderName(done.length, label: '批量成品');
        final fn = '$batchName.zip';
        final dir = await desktopCategoryDayDir(SaveCategory.batchZip);
        final file = File('${dir.path}${Platform.pathSeparator}$fn');
        await file.writeAsBytes(zipBytes, flush: true);
        if (DesktopUtils.isDesktop && mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text('ZIP 已导出：${file.path}（${_fmtSize(zipBytes.length)}）'),
              action: SnackBarAction(
                label: '打开位置',
                onPressed: () => DesktopUtils.revealFile(file.path),
              ),
            ));
        } else {
          _snack('ZIP 已导出：${file.path}（${_fmtSize(zipBytes.length)}）');
          await OpenFilex.open(file.path);
        }
      });
    } finally {
      if (mounted) setState(() => _batchSaving = false);
    }
  }

  Future<void> _batchExportPromptsTxt() async {
    if (_batchLocked || _batchItems.isEmpty) return;
    final buf = StringBuffer();
    for (final it in _batchItems) {
      final meta = readImageText(it.origBytes);
      final prompt = meta['Description'] ?? meta['Prompt'] ?? meta['Comment'] ?? '';
      buf.writeln('=== ${it.name} ===');
      buf.writeln(prompt.isEmpty ? '（未检测到明文 PNG 提示词）' : prompt);
      buf.writeln();
    }
    final now = DateTime.now();
    String p2(int n) => n.toString().padLeft(2, '0');
    final fn = 'prompts_${p2(now.hour)}${p2(now.minute)}${p2(now.second)}.txt';
    final dir = await desktopCategoryDayDir(SaveCategory.prompts);
    final file = File('${dir.path}${Platform.pathSeparator}$fn');
    await file.writeAsString(buf.toString(), flush: true);
    if (DesktopUtils.isDesktop && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('提示词汇总已保存：${file.path}'),
          action: SnackBarAction(
            label: '打开位置',
            onPressed: () => DesktopUtils.revealFile(file.path),
          ),
        ));
    } else {
      _snack('提示词汇总已保存：${file.path}');
    }
  }

  // ==================== UI 渲染 ====================
  @override
  Widget build(BuildContext context) {
    final studio = Cat.studio;
    final wide = MediaQuery.sizeOf(context).width >= 860;

    final body = SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          wide ? 16 : 12,
          10,
          wide ? 16 : 12,
          wide ? 14 : 10,
        ),
        child: Column(
          children: [
            _buildTopBar(wide),
            const SizedBox(height: 12),
            Expanded(
              child: _mode == 'studio'
                  ? _buildStudioMode(wide)
                  : _buildBatchMode(wide),
            ),
          ],
        ),
      ),
    );

    final scaffold = Scaffold(
      backgroundColor: Cat.cream,
      body: Stack(
        fit: StackFit.expand,
        children: [
          studio ? StudioBackdrop(child: body) : body,
          if (_dropHover)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xCC0C0E16),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.65),
                      width: 2,
                    ),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.file_download_outlined,
                          size: 46,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _mode == 'studio'
                              ? '松手即可拖入图片到工具箱'
                              : '松手即可批量拖入图片到流水线',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '支持单张、多选图片或直接拖入整个文件夹（多图将自动切到批量流水线）',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (!DesktopUtils.isDesktop) return scaffold;
    return DropTarget(
      onDragEntered: (_) {
        if (!_dropHover && mounted) setState(() => _dropHover = true);
      },
      onDragExited: (_) {
        if (_dropHover && mounted) setState(() => _dropHover = false);
      },
      onDragDone: (detail) {
        if (mounted) setState(() => _dropHover = false);
        final paths = detail.files
            .map((x) => x.path)
            .where((p) => p.isNotEmpty)
            .toList();
        _handleDroppedPaths(paths);
      },
      child: scaffold,
    );
  }

  Widget _buildTopBar(bool wide) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(Icons.arrow_back_rounded, color: Cat.ink),
          tooltip: '返回',
        ),
        const SizedBox(width: 4),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Cat.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Cat.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _modePill('单图精修台', _mode == 'studio',
                  () => setState(() => _mode = 'studio')),
              _modePill('批量流水线', _mode == 'batch',
                  () => setState(() => _mode = 'batch')),
            ],
          ),
        ),
        const Spacer(),
        if (_mode == 'studio')
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: Cat.blushSoft,
              foregroundColor: Cat.ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: Cat.line),
              ),
            ),
            onPressed: _singleBusy ? null : _pickSingle,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
            label: Text(wide ? '打开图片' : '选图',
                style: const TextStyle(fontSize: 12.5)),
          )
        else
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: Cat.blushSoft,
              foregroundColor: Cat.ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: Cat.line),
              ),
            ),
            onPressed: _batchLocked ? null : _batchAddMulti,
            icon: const Icon(Icons.library_add_outlined, size: 17),
            label: Text(wide ? '批量选图' : '加图',
                style: const TextStyle(fontSize: 12.5)),
          ),
      ],
    );
  }

  Widget _modePill(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: on
              ? (Cat.studio ? Colors.white : Cat.roseDeep)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on
                ? (Cat.studio ? const Color(0xFF090A0F) : Colors.white)
                : Cat.muted,
          ),
        ),
      ),
    );
  }

  // ==================== 单图精修模式布局 ====================
  Widget _buildStudioMode(bool wide) {
    final stage = _buildStudioStage(wide);
    final dock = _buildStudioDock();
    final panel = _buildStudioPanel();

    if (wide) {
      return Row(
        children: [
          Expanded(
            child: Column(
              children: [
                Expanded(child: stage),
                const SizedBox(height: 10),
                dock,
              ],
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(width: 342, child: panel),
        ],
      );
    }

    return ListView(
      physics: _cenDrawing ? const NeverScrollableScrollPhysics() : null,
      children: [
        SizedBox(height: 310, child: stage),
        const SizedBox(height: 10),
        dock,
        const SizedBox(height: 10),
        panel,
      ],
    );
  }

  Widget _buildStudioStage(bool wide) {
    final studio = Cat.studio;
    final inner = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: studio
            ? const Color(0x660C0E14)
            : Cat.card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Cat.line),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 画布内容
          Center(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: _workBytes == null
                  ? _buildEmptyDrop()
                  : _buildActiveCanvas(),
            ),
          ),

          // 顶部悬浮 HUD
          if (_workBytes != null)
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Row(
                children: [
                  Flexible(
                    child: _hudPill(
                        '$_imgW×$_imgH · ${math.max(0, _hist.length - 1)}步'),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: _hudPillWidget(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _hudBtn('保存', true, _quickSaveWork),
                              if (_canCompare)
                                _hudBtn(
                                  '拉杆对比',
                                  _compareMode,
                                  () => setState(() {
                                    _compareMode = !_compareMode;
                                    _peekingOrig = false;
                                  }),
                                ),
                              _hudBtn('撤销', false, _undo),
                              _hudBtn('重置', false, _resetOrig),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // 运算中浮层
          if (_singleBusy)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Center(
                  child: _hudPillWidget(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              _busy
                                  ? (_busyText.isEmpty ? '处理中…' : _busyText)
                                  : (_upBusy
                                      ? (_upStatus.isEmpty
                                          ? 'AI 超分中…'
                                          : _upStatus)
                                      : (_aiCenStatus.isEmpty
                                          ? 'AI 打码中…'
                                          : _aiCenStatus)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return inner;
  }

  Widget _buildEmptyDrop() {
    return InkWell(
      onTap: _singleBusy ? null : _pickSingle,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 28),
        decoration: BoxDecoration(
          color: Cat.blushSoft.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Cat.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Cat.blushSoft,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: Cat.line),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.auto_fix_high_rounded,
                  color: Cat.roseDeep, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              '打开一张图片开始连续精修',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: Cat.ink,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '支持相册/本地文件与站内图库，全程离线零上传',
              style: TextStyle(fontSize: 12, color: Cat.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveCanvas() {
    final work = _workBytes!;
    final orig = _origBytes;

    // Upscayl 级 Before / After 拉杆对比
    if (_compareMode && _canCompare && orig != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BeforeAfterSlider(
          beforeBytes: orig,
          afterBytes: work,
          beforeLabel: '处理前',
          afterLabel: '当前效果',
          enableZoom: true,
        ),
      );
    }

    // 手动打码模式（支持缩放/平移 + 精准涂抹 + 实时画笔大小预览圈）
    if (_tool == 'censor') {
      final brushRatio = (_cenBrush / 600.0).clamp(0.015, 0.2);
      final canDraw = !_singleBusy && !_cenPanMode;
      return LayoutBuilder(
        builder: (_, box) {
          _cenViewport = Size(box.maxWidth, box.maxHeight);
          final rb =
              _cenImgKey.currentContext?.findRenderObject() as RenderBox?;
          final imgSide =
              (rb != null && rb.hasSize && rb.size.shortestSide > 0)
                  ? rb.size.shortestSide
                  : 0.0;
          final refSide = imgSide > 0
              ? imgSide
              : (_cenViewport.shortestSide > 0
                  ? _cenViewport.shortestSide
                  : 300.0);
          final badgeDia =
              (brushRatio * refSide * 2 * _cenZoom).clamp(8.0, 64.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              InteractiveViewer(
                transformationController: _cenTxCtl,
                panEnabled: _cenPanMode,
                scaleEnabled: _cenPanMode,
                minScale: 1.0,
                maxScale: 4.0,
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Listener(
                      onPointerDown: canDraw
                          ? (_) {
                              if (!_cenDrawing) {
                                setState(() => _cenDrawing = true);
                              }
                            }
                          : null,
                      onPointerUp: (_) {
                        if (_cenDrawing) setState(() => _cenDrawing = false);
                      },
                      onPointerCancel: (_) {
                        if (_cenDrawing || _livePts.isNotEmpty) {
                          setState(() {
                            _cenDrawing = false;
                            _livePts = [];
                          });
                        }
                      },
                      child: MouseRegion(
                        cursor: _cenPanMode
                            ? SystemMouseCursors.grab
                            : SystemMouseCursors.precise,
                        onHover: (e) {
                          final rel = _cenToRel(e.localPosition);
                          if (rel != null) setState(() => _cenHoverRel = rel);
                        },
                        onExit: (_) {
                          if (_cenHoverRel != null) {
                            setState(() => _cenHoverRel = null);
                          }
                        },
                        child: RawGestureDetector(
                          gestures: canDraw
                              ? <Type, GestureRecognizerFactory>{
                                  _EagerPanGestureRecognizer:
                                      GestureRecognizerFactoryWithHandlers<
                                          _EagerPanGestureRecognizer>(
                                    () => _EagerPanGestureRecognizer(),
                                    (_EagerPanGestureRecognizer inst) {
                                      inst
                                        ..onStart = (d) {
                                          final p = _cenToRel(d.localPosition);
                                          if (p == null) return;
                                          setState(() {
                                            _cenDrawing = true;
                                            _livePts = [p];
                                          });
                                        }
                                        ..onUpdate = (d) {
                                          final p = _cenToRel(d.localPosition);
                                          if (p == null) return;
                                          setState(() {
                                            if (_cenShape == 'rect' &&
                                                _livePts.isNotEmpty) {
                                              _livePts = [_livePts.first, p];
                                            } else {
                                              _livePts = [..._livePts, p];
                                            }
                                          });
                                        }
                                        ..onEnd = (_) {
                                          if (_cenDrawing) {
                                            setState(() => _cenDrawing = false);
                                          }
                                          if (_livePts.isNotEmpty) {
                                            _doCensorStroke(
                                                List<Offset>.from(_livePts));
                                          }
                                        }
                                        ..onCancel = () {
                                          setState(() {
                                            _cenDrawing = false;
                                            _livePts = [];
                                          });
                                        };
                                    },
                                  ),
                                }
                              : const <Type, GestureRecognizerFactory>{},
                          child: Stack(
                            key: _cenImgKey,
                            fit: StackFit.passthrough,
                            children: [
                              Image.memory(work,
                                  fit: BoxFit.contain, gaplessPlayback: true),
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _StudioCensorOverlay(
                                    _cenShape,
                                    _livePts,
                                    brushRatio: brushRatio,
                                    zoom: _cenZoom,
                                    hoverRel: canDraw ? _cenHoverRel : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 底部悬浮涂抹/缩放模式切换与缩放控制条
              Positioned(
                bottom: 6,
                left: 6,
                right: 6,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _hudPillWidget(
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _hudBtn(
                              '🖌 涂抹模式',
                              !_cenPanMode,
                              () => setState(() => _cenPanMode = false),
                            ),
                            _hudBtn(
                              '🔍 缩放平移',
                              _cenPanMode,
                              () => setState(() => _cenPanMode = true),
                            ),
                            Container(
                              width: 1,
                              height: 15,
                              margin: const EdgeInsets.symmetric(horizontal: 5),
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                            InkWell(
                              onTap: _cenZoom > 1.02
                                  ? () => _stepCenZoom(1 / 1.4)
                                  : null,
                              borderRadius: BorderRadius.circular(99),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.remove_rounded,
                                  size: 15,
                                  color: _cenZoom > 1.02
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: _resetCenZoom,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 2),
                                child: Text(
                                  _cenZoom <= 1.02
                                      ? '1:1'
                                      : '${_cenZoom.toStringAsFixed(1)}×',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: _cenZoom < 3.98
                                  ? () => _stepCenZoom(1.4)
                                  : null,
                              borderRadius: BorderRadius.circular(99),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.add_rounded,
                                  size: 15,
                                  color: _cenZoom < 3.98
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 右下角画笔实际粗细预览圈
              if (!_cenPanMode && _cenShape == 'brush')
                Positioned(
                  right: 6,
                  bottom: 44,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xCC11141E),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: badgeDia,
                            height: badgeDia,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.25),
                              border:
                                  Border.all(color: Colors.white, width: 1.5),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '笔刷 ${_cenBrush.round()}px',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    // 默认高质感画作展示（支持长按瞬间预览原图）
    final imgWidget = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.memory(
        (_peekingOrig && orig != null) ? orig : work,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ),
    );
    if (!_hasEdited || orig == null) return imgWidget;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (_) => setState(() => _peekingOrig = true),
      onLongPressEnd: (_) => setState(() => _peekingOrig = false),
      onLongPressCancel: () => setState(() => _peekingOrig = false),
      child: Stack(
        alignment: Alignment.center,
        children: [
          imgWidget,
          Positioned(
            bottom: 8,
            child: IgnorePointer(
              child: _hudPill(_peekingOrig ? '原图（松开返回）' : '长按对比原图'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudioDock() {
    const tools = <(String, String)>[
      ('export', '纯净导出'),
      ('upscale', '本地超分'),
      ('tune', '调色增强'),
      ('crop', '裁切翻转'),
      ('censor', 'AI打码'),
      ('wm', '印水印'),
      ('comic', '漫画嵌字'),
      ('crypto', '混淆·伪装'),
      ('meta', '读图探针'),
      ('tag', 'Tag翻译'),
    ];
    final row = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tools.map((t) {
          final on = _tool == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: _singleBusy
                  ? null
                  : () {
                      setState(() {
                        _tool = t.$1;
                        if (t.$1 == 'censor') {
                          _compareMode = false;
                          _peekingOrig = false;
                        } else {
                          _cenHoverRel = null;
                          _cenPanMode = false;
                          _cenDrawing = false;
                          _cenTxCtl.value = Matrix4.identity();
                          _cenZoom = 1.0;
                        }
                      });
                      if (t.$1 == 'upscale') _refreshUpscaleCacheState();
                      if (t.$1 == 'censor') _refreshAiCensorCacheState();
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                decoration: BoxDecoration(
                  color: on
                      ? (Cat.studio ? Colors.white : Cat.roseDeep)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  t.$2,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on
                        ? (Cat.studio ? const Color(0xFF090A0F) : Colors.white)
                        : Cat.muted,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    final lockedRow = IgnorePointer(
      ignoring: _singleBusy,
      child: Opacity(
        opacity: _singleBusy ? 0.55 : 1.0,
        child: row,
      ),
    );

    if (Cat.studio) {
      return StudioGlass(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: lockedRow,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Cat.line),
      ),
      child: lockedRow,
    );
  }

  Widget _buildStudioPanel() {
    final content = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _studioPanelChildren(),
      ),
    );
    if (Cat.studio) {
      return StudioGlass(
        radius: 22,
        padding: const EdgeInsets.all(16),
        child: content,
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Cat.line),
      ),
      child: content,
    );
  }

  List<Widget> _studioPanelChildren() {
    switch (_tool) {
      case 'export':
        return [
          _panelTitle('纯净导出 · 六重核弹去数据'),
          Text(
            '白底展平砍 Alpha + 亚像素随机重采样 + 零均值 ±1 微抖动 + 出厂验尸，彻底消除 EXIF 与 NovelAI 隐写。',
            style: TextStyle(fontSize: 12, color: Cat.muted, height: 1.55),
          ),
          const SizedBox(height: 12),
          _switchRow('开启六重核弹级去数据', _expNuclear,
              (v) => setState(() => _expNuclear = v)),
          const SizedBox(height: 10),
          _seg2(
            'Pixiv 推荐 JPG',
            _expFormat == StripFormat.jpg,
            () => setState(() => _expFormat = StripFormat.jpg),
            '纯净 PNG',
            _expFormat == StripFormat.png,
            () => setState(() => _expFormat = StripFormat.png),
          ),
          const SizedBox(height: 10),
          _maxSideChips(_expMaxSide, (v) => setState(() => _expMaxSide = v)),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy ? null : _doExport,
            child: const Text('导出脱敏纯净成品'),
          ),
          if (_expInfo.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_expInfo,
                style: TextStyle(fontSize: 12, color: Cat.success)),
          ],
        ];

      case 'upscale':
        final curSpec = AiUpscaleEngine.specOf(_upModel);
        final curCached = _upCachedMap[curSpec.key] == true;
        final btnTxt = _upEngine == 'nai'
            ? 'NAI 官方云端 $_upScale× 超分（0.25 积分）'
            : (_upEngine == 'fast'
                ? '极速线条重构 $_upScale×'
                : '本地 AI $_upScale× 超分（${curSpec.short} · 免费）');
        return [
          _panelTitle('AI 超分放大（本地免费 / 官方云端）'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _choiceChip('本地 AI（免费）', _upEngine == 'ai',
                  () => _upBusy ? null : setState(() => _upEngine = 'ai')),
              _choiceChip('NAI 官方 · 0.25分', _upEngine == 'nai',
                  () => _upBusy ? null : setState(() => _upEngine = 'nai')),
              _choiceChip('极速锐化', _upEngine == 'fast',
                  () => _upBusy ? null : setState(() => _upEngine = 'fast')),
            ],
          ),
          const SizedBox(height: 10),
          _seg2(
            '2× 超清（推荐）',
            _upScale == 2,
            () => _upBusy ? null : setState(() => _upScale = 2),
            '4× 极致大图',
            _upScale == 4,
            () => _upBusy ? null : setState(() => _upScale = 4),
          ),
          const SizedBox(height: 10),
          if (_upEngine == 'fast') ...[
            _sliderRow('线条锐化强度', '${_upSharp.round()}%', _upSharp, 0, 100,
                (v) => setState(() => _upSharp = v)),
            Text(
              '0 下载、半秒出图，适合已较清晰的作品快速拉大并收紧二次元线稿。',
              style: TextStyle(fontSize: 11.5, color: Cat.muted, height: 1.5),
            ),
          ] else if (_upEngine == 'nai') ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('NovelAI 官方云端超分',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Cat.ink)),
                      const Text('0.25 积分 / 次',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.amberAccent)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '直连 NovelAI 官方 V5 专用超分接口，不吃手机性能、快速出原生级高清大图。白名单免扣，若失败自动全额退还 0.25 积分。',
                    style:
                        TextStyle(fontSize: 11.5, color: Cat.muted, height: 1.5),
                  ),
                ],
              ),
            ),
          ] else ...[
            Text('本地模型档位（按需从高速节点缓存）',
                style: TextStyle(fontSize: 11.5, color: Cat.muted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _choiceChip('极速 2.4MB', _upModel == 'animev3',
                    () => _upBusy ? null : setState(() => _upModel = 'animev3')),
                _choiceChip('高画质 17MB', _upModel == 'anime6b',
                    () => _upBusy ? null : setState(() => _upModel = 'anime6b')),
                _choiceChip('旗舰 68MB', _upModel == 'animesharp',
                    () => _upBusy ? null : setState(() => _upModel = 'animesharp')),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(curSpec.title,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Cat.ink)),
                      ),
                      Text(curCached ? '已缓存' : curSpec.sizeText,
                          style: TextStyle(
                              fontSize: 11,
                              color: curCached
                                  ? Colors.greenAccent.shade200
                                  : Cat.muted)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(curSpec.desc,
                      style: TextStyle(
                          fontSize: 11, color: Cat.muted, height: 1.45)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_upBusy) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: _upPct, minHeight: 6),
            ),
            const SizedBox(height: 6),
            Text(_upStatus, style: TextStyle(fontSize: 11.5, color: Cat.ink)),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => setState(() => _upCancel = true),
              child: const Text('取消超分'),
            ),
          ] else ...[
            FilledButton(
              onPressed: _busy ? null : _doUpscale,
              child: Text(btnTxt),
            ),
            if (_workBytes != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _quickSaveWork,
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(DesktopUtils.isDesktop ? '保存当前成图到本地' : '保存当前成图到相册'),
              ),
            ],
            if (_upStatus.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(_upStatus,
                  style: TextStyle(fontSize: 11.5, color: Cat.muted)),
            ],
          ],
        ];

      case 'tune':
        return [
          _panelTitle('画面调色增强'),
          _sliderRow('曝光亮度', '${_bright.round()}%', _bright, 60, 150,
              (v) => setState(() => _bright = v)),
          _sliderRow('对比度', '${_contrast.round()}%', _contrast, 60, 160,
              (v) => setState(() => _contrast = v)),
          _sliderRow('色彩饱和度', '${_sat.round()}%', _sat, 0, 180,
              (v) => setState(() => _sat = v)),
          _sliderRow('冷暖色调', '${_warm.round()}', _warm, -40, 60,
              (v) => setState(() => _warm = v)),
          _sliderRow('电影感暗角', '${_vignette.round()}%', _vignette, 0, 100,
              (v) => setState(() => _vignette = v)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _doApplyTune,
                  child: const Text('应用到画布'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(76, 50)),
                onPressed: () => setState(() {
                  _bright = 100;
                  _contrast = 100;
                  _sat = 100;
                  _warm = 0;
                  _vignette = 0;
                }),
                child: const Text('归零'),
              ),
            ],
          ),
        ];

      case 'crop':
        return [
          _panelTitle('裁切与旋转翻转'),
          Text('一键居中比例裁切',
              style: TextStyle(fontSize: 12, color: Cat.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _miniAction('1 : 1 头像', () => _doCrop(1, 1)),
              _miniAction('2 : 3 竖图', () => _doCrop(2, 3)),
              _miniAction('3 : 2 横图', () => _doCrop(3, 2)),
              _miniAction('9 : 16 壁纸', () => _doCrop(9, 16)),
              _miniAction('16 : 9 宽屏', () => _doCrop(16, 9)),
              _miniAction('4 : 3 标准', () => _doCrop(4, 3)),
            ],
          ),
          const SizedBox(height: 16),
          Text('旋转与镜像', style: TextStyle(fontSize: 12, color: Cat.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _miniAction('↺ 左旋 90°', () => _doTransform('rotL')),
              _miniAction('↻ 右旋 90°', () => _doTransform('rotR')),
              _miniAction('⇄ 水平镜像', () => _doTransform('flipH')),
              _miniAction('⇅ 上下翻转', () => _doTransform('flipV')),
            ],
          ),
        ];

      case 'censor':
        return [
          _panelTitle('AI 自动 & 手动打码'),
          Text(
            '可先一键 AI 自动识别隐私部位打码，再在左侧画布手动涂抹或拉框微调，随时可撤销。',
            style: TextStyle(fontSize: 12, color: Cat.muted, height: 1.5),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '✨ AI 自动隐私打码（DeepGHS v1.0s）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Cat.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _aiCenCached ? '已缓存' : '42.5MB',
                      style: TextStyle(fontSize: 11, color: Cat.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '专精二次元画风，首次自动从高速节点下载并缓存在本机，后续全程离线原生推理。',
                  style: TextStyle(fontSize: 11, color: Cat.muted, height: 1.45),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _choiceChip('乳头', _aiCenNipple,
                        () => setState(() => _aiCenNipple = !_aiCenNipple)),
                    _choiceChip('女性私处', _aiCenPussy,
                        () => setState(() => _aiCenPussy = !_aiCenPussy)),
                    _choiceChip('男性私处', _aiCenPenis,
                        () => setState(() => _aiCenPenis = !_aiCenPenis)),
                  ],
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('高精度 TTA 镜像复检（防漏检）',
                      style: TextStyle(fontSize: 12)),
                  value: _aiCenTta,
                  onChanged: (v) => setState(() => _aiCenTta = v),
                ),
                _sliderRow(
                  '检测灵敏度（越低越严）',
                  _aiCenConf.toStringAsFixed(2),
                  _aiCenConf * 100,
                  12,
                  65,
                  (v) => setState(() => _aiCenConf = v / 100.0),
                ),
                _sliderRow(
                  '打码外扩边距',
                  '$_aiCenPad%',
                  _aiCenPad.toDouble(),
                  0,
                  45,
                  (v) => setState(() => _aiCenPad = v.round()),
                ),
                if (_aiCenBusy || _aiCenStatus.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: _aiCenBusy ? _aiCenPct : 1.0,
                      minHeight: 5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _aiCenStatus,
                    style: TextStyle(fontSize: 11, color: Cat.muted),
                  ),
                ],
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _singleBusy ? null : _runSingleAiCensor,
                  child: Text(_aiCenBusy ? 'AI 识别打码中…' : '✨ AI 自动识别并打码'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text('打码材质（AI 与手动共用）',
              style: TextStyle(fontSize: 11.5, color: Cat.muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _choiceChip('马赛克', _cenMode == 'mosaic',
                  () => setState(() => _cenMode = 'mosaic')),
              _choiceChip('高斯模糊', _cenMode == 'blur',
                  () => setState(() => _cenMode = 'blur')),
              _choiceChip('纯黑条', _cenMode == 'black',
                  () => setState(() => _cenMode = 'black')),
              _choiceChip('白色圣光', _cenMode == 'light',
                  () => setState(() => _cenMode = 'light')),
            ],
          ),
          const SizedBox(height: 10),
          _seg2(
            '自由涂抹',
            _cenShape == 'brush',
            () => setState(() => _cenShape = 'brush'),
            '矩形拉框',
            _cenShape == 'rect',
            () => setState(() => _cenShape = 'rect'),
          ),
          const SizedBox(height: 10),
          if (_cenShape == 'brush')
            _sliderRow('笔刷粗细', '${_cenBrush.round()}px', _cenBrush, 10, 90,
                (v) => setState(() => _cenBrush = v)),
          if (_cenMode == 'mosaic' || _cenMode == 'blur')
            _sliderRow(_cenMode == 'mosaic' ? '颗粒大小' : '模糊强度', '$_cenGrain',
                _cenGrain.toDouble(), 6, 36, (v) => setState(() => _cenGrain = v.round())),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _singleBusy ? null : _undo,
                  child: const Text('撤销一步'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _singleBusy ? null : _doExport,
                  child: const Text('导出纯净图'),
                ),
              ),
            ],
          ),
        ];

      case 'wm':
        return [
          _panelTitle('专属印水印'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _choiceChip('朱砂方印', _wmCfg.type == 'seal',
                  () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'seal'))),
              _choiceChip('文字署名', _wmCfg.type == 'text',
                  () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'text'))),
              _choiceChip('图片 Logo', _wmCfg.type == 'img',
                  () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'img'))),
            ],
          ),
          const SizedBox(height: 10),
          if (_wmCfg.type == 'img')
            OutlinedButton.icon(
              onPressed: () async {
                final p = await pickImage(context, allowServer: false);
                if (!mounted || p == null) return;
                setState(() => _wmCfg =
                    _wmCfg.copyWith(logoBytes: p.bytes, logoName: p.name));
              },
              icon: const Icon(Icons.upload_rounded, size: 17),
              label: Text(_wmCfg.logoName.isEmpty
                  ? '上传透明 PNG 印章 / Logo'
                  : '已选：${_wmCfg.logoName}'),
            )
          else
            TextField(
              controller: _wmTextCtl,
              decoration: InputDecoration(
                labelText: _wmCfg.type == 'seal' ? '印章文字（建议 2~4 字）' : '水印署名文字',
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: const [
              ('br', '右下角'),
              ('bl', '左下角'),
              ('tr', '右上角'),
              ('tl', '左上角'),
              ('center', '居中'),
              ('tile', '全屏斜向平铺'),
            ]
                .map((e) => _choiceChip(e.$2, _wmCfg.pos == e.$1,
                    () => setState(() => _wmCfg = _wmCfg.copyWith(pos: e.$1))))
                .toList(),
          ),
          const SizedBox(height: 8),
          _sliderRow('大小缩放', '${_wmCfg.size.round()}%', _wmCfg.size, 40, 220,
              (v) => setState(() => _wmCfg = _wmCfg.copyWith(size: v))),
          _sliderRow('透明度', '${_wmCfg.opacity.round()}%', _wmCfg.opacity, 10,
              100, (v) => setState(() => _wmCfg = _wmCfg.copyWith(opacity: v))),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _doCommitWatermark,
            child: const Text('盖章到画布'),
          ),
        ];

      case 'comic':
        return [
          _panelTitle('漫画气泡与嵌字'),
          TextField(
            controller: _comicCtl,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '台词文字'),
          ),
          const SizedBox(height: 10),
          _seg2(
            '白底漫画气泡',
            _comicBubble,
            () => setState(() => _comicBubble = !_comicBubble),
            '竖排文字',
            _comicVert,
            () => setState(() => _comicVert = !_comicVert),
          ),
          _sliderRow('水平位置', '${(_comicX * 100).round()}%', _comicX * 100, 10,
              90, (v) => setState(() => _comicX = v / 100)),
          _sliderRow('垂直位置', '${(_comicY * 100).round()}%', _comicY * 100, 10,
              90, (v) => setState(() => _comicY = v / 100)),
          _sliderRow('字号缩放', '${(_comicScale * 100).round()}%',
              _comicScale * 100, 50, 200, (v) => setState(() => _comicScale = v / 100)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _doCommitComic,
            child: const Text('盖章到画布（可叠加多条）'),
          ),
        ];

      case 'crypto':
        return [
          _panelTitle('混淆与 PNG 隐写伪装'),
          Text('Gilbert2D 像素混淆（与网页版 100% 互通）',
              style: TextStyle(fontSize: 12, color: Cat.muted)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _doGilbert(false),
                  child: const Text('混淆加密'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _doGilbert(true),
                  child: const Text('一键还原'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('PNG 尾部伪装（XMPK，以当前画布为封面）',
              style: TextStyle(fontSize: 12, color: Cat.muted)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final p = await pickImage(context);
              if (!mounted || p == null) return;
              setState(() => _apSecret = p);
            },
            icon: const Icon(Icons.lock_outline_rounded, size: 17),
            label: Text(
                _apSecret == null ? '选择要隐藏的秘密原图' : '已选：${_apSecret!.name}'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : _doDisguiseSave,
            child: const Text('合成并保存伪装 PNG'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy ? null : _doExtractDisguise,
            child: const Text('上传伪装 PNG 立即提取还原'),
          ),
          if (_cryptoInfo.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_cryptoInfo,
                style: TextStyle(fontSize: 12, color: Cat.success)),
          ],
        ];

      case 'meta':
        final prompt = _metaMap['Description'] ??
            _metaMap['Prompt'] ??
            _metaMap['Comment'] ??
            '';
        return [
          _panelTitle('读图探针 · PNG 元数据'),
          if (_workBytes == null)
            Text('打开任意 PNG 原图即可自动解析内部参数。',
                style: TextStyle(fontSize: 12, color: Cat.muted))
          else ...[
            if (prompt.isNotEmpty) ...[
              FilledButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: prompt));
                  _snack('已复制解析出的提示词');
                },
                child: const Text('复制解析出的提示词'),
              ),
              const SizedBox(height: 10),
            ],
            if (_metaMap.isEmpty)
              Text('未检测到明文元数据块（纯净图或 JPG）',
                  style: TextStyle(fontSize: 12, color: Cat.muted))
            else
              ..._metaMap.entries.map((e) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.key,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Cat.muted)),
                        const SizedBox(height: 2),
                        SelectableText(
                          e.value.length > 500
                              ? '${e.value.substring(0, 500)}…'
                              : e.value,
                          style: TextStyle(fontSize: 12, color: Cat.ink),
                        ),
                      ],
                    ),
                  )),
          ],
        ];

      case 'tag':
      default:
        return [
          _panelTitle('离线 Tag 批量翻译'),
          TextField(
            controller: _tagCtl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: '粘贴逗号分隔的英文 Tag，离线秒查中文…',
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _tagBusy ? null : _runTagTranslate,
            child: Text(_tagBusy ? '翻译中…' : '立即离线翻译'),
          ),
          const SizedBox(height: 10),
          ..._tagRows.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(r.tag,
                          style: TextStyle(fontSize: 12, color: Cat.ink)),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      r.cn.isEmpty ? '—' : r.cn,
                      style: TextStyle(fontSize: 12, color: Cat.muted),
                    ),
                  ],
                ),
              )),
        ];
    }
  }

  // ==================== 批量流水线模式布局 ====================
  Widget _buildBatchMode(bool wide) {
    final ctrl = _buildBatchCtrl();
    final queue = _buildBatchQueue(wide);
    if (wide) {
      return Row(
        children: [
          SizedBox(width: 348, child: ctrl),
          const SizedBox(width: 14),
          Expanded(child: queue),
        ],
      );
    }
    return ListView(
      children: [
        ctrl,
        const SizedBox(height: 12),
        queue,
      ],
    );
  }

  Widget _buildBatchCtrl() {
    final doneCnt =
        _batchItems.where((x) => x.status == 'done' && x.outBytes != null).length;
    final errCnt = _batchItems.where((x) => x.status == 'err').length;
    final cenCnt = _batchItems.where((x) => x.censored).length;

    final inner = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _panelTitle('全能批量流水线'),
          Text(
            '单图全部能力均已接入，后台多线程串行处理，支持批量保存或一键打包 ZIP。',
            style: TextStyle(fontSize: 11.5, color: Cat.muted, height: 1.5),
          ),
          const SizedBox(height: 10),

          // ① AI 自动 / 逐张打码
          _batchCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('① AI 自动 / 逐张打码',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Cat.ink)),
                    Text(_bAiCensor ? 'AI自动' : '$cenCnt / ${_batchItems.length}',
                        style: TextStyle(fontSize: 11.5, color: Cat.muted)),
                  ],
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('✨ 启用批量 AI 自动隐私打码',
                      style: TextStyle(fontSize: 12)),
                  subtitle: _bAiCensor
                      ? Text('未手动打码的图片将自动识别并打码，已手动打码的保留手动结果',
                          style: TextStyle(fontSize: 10.5, color: Cat.muted))
                      : null,
                  value: _bAiCensor,
                  onChanged: _batchLocked
                      ? null
                      : (v) => setState(() => _bAiCensor = v),
                ),
                if (_bAiCensor) ...[
                  const SizedBox(height: 4),
                  Text('识别部位（多选）',
                      style: TextStyle(fontSize: 11, color: Cat.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _choiceChip(
                        '乳头',
                        _aiCenNipple,
                        () => _batchLocked
                            ? null
                            : setState(() => _aiCenNipple = !_aiCenNipple),
                      ),
                      _choiceChip(
                        '女性私处',
                        _aiCenPussy,
                        () => _batchLocked
                            ? null
                            : setState(() => _aiCenPussy = !_aiCenPussy),
                      ),
                      _choiceChip(
                        '男性私处',
                        _aiCenPenis,
                        () => _batchLocked
                            ? null
                            : setState(() => _aiCenPenis = !_aiCenPenis),
                      ),
                    ],
                  ),
                  if (!_aiCenNipple && !_aiCenPussy && !_aiCenPenis)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '请至少勾选一个需要打码的部位',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.amberAccent.shade200,
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text('打码材质',
                      style: TextStyle(fontSize: 11, color: Cat.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _choiceChip(
                        '马赛克',
                        _cenMode == 'mosaic',
                        () => _batchLocked
                            ? null
                            : setState(() => _cenMode = 'mosaic'),
                      ),
                      _choiceChip(
                        '高斯模糊',
                        _cenMode == 'blur',
                        () => _batchLocked
                            ? null
                            : setState(() => _cenMode = 'blur'),
                      ),
                      _choiceChip(
                        '纯黑条',
                        _cenMode == 'black',
                        () => _batchLocked
                            ? null
                            : setState(() => _cenMode = 'black'),
                      ),
                      _choiceChip(
                        '白色圣光',
                        _cenMode == 'light',
                        () => _batchLocked
                            ? null
                            : setState(() => _cenMode = 'light'),
                      ),
                    ],
                  ),
                  if (_cenMode == 'mosaic' || _cenMode == 'blur') ...[
                    const SizedBox(height: 6),
                    _sliderRow(
                      _cenMode == 'mosaic' ? '颗粒大小' : '模糊强度',
                      '$_cenGrain',
                      _cenGrain.toDouble(),
                      6,
                      36,
                      (v) => _batchLocked
                          ? null
                          : setState(() => _cenGrain = v.round()),
                    ),
                  ],
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('高精度 TTA 镜像复检（防漏检）',
                        style: TextStyle(fontSize: 12)),
                    value: _aiCenTta,
                    onChanged: _batchLocked
                        ? null
                        : (v) => setState(() => _aiCenTta = v),
                  ),
                  _sliderRow(
                    '检测灵敏度（越低越严）',
                    _aiCenConf.toStringAsFixed(2),
                    _aiCenConf * 100,
                    12,
                    65,
                    (v) => _batchLocked
                        ? null
                        : setState(() => _aiCenConf = v / 100.0),
                  ),
                  _sliderRow(
                    '打码外扩边距',
                    '$_aiCenPad%',
                    _aiCenPad.toDouble(),
                    0,
                    45,
                    (v) => _batchLocked
                        ? null
                        : setState(() => _aiCenPad = v.round()),
                  ),
                ],
                const SizedBox(height: 4),
                OutlinedButton(
                  onPressed: _batchLocked ? null : () => _openBatchCensor(0),
                  child: const Text('进入逐张手动打码 / 微调'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // ②~⑧ 配置区在批量流水线运行/保存期间统一锁定，防止中途修改参数或导出格式
          IgnorePointer(
            ignoring: _batchLocked,
            child: Opacity(
              opacity: _batchLocked ? 0.55 : 1.0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
          // ② 批量超分（本地三档 AI / NAI 官方云端 / 极速锐化）
          _foldCard('upscale', '② 批量 AI / 官方超分',
              _bUp == 'none' ? '关闭' : _bUp.toUpperCase(), [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _choiceChip('不超分', _bUp == 'none',
                    () => setState(() => _bUp = 'none')),
                _choiceChip('极速 2×', _bUp == 'fast2',
                    () => setState(() => _bUp = 'fast2')),
                _choiceChip('极速 4×', _bUp == 'fast4',
                    () => setState(() => _bUp = 'fast4')),
                _choiceChip('AI 极速(V3) 2×', _bUp == 'ai2',
                    () => setState(() => _bUp = 'ai2')),
                _choiceChip('AI 极速(V3) 4×', _bUp == 'ai4',
                    () => setState(() => _bUp = 'ai4')),
                _choiceChip('AI 高画质(6B) 2×', _bUp == 'ai6b2',
                    () => setState(() => _bUp = 'ai6b2')),
                _choiceChip('AI 高画质(6B) 4×', _bUp == 'ai6b4',
                    () => setState(() => _bUp = 'ai6b4')),
                _choiceChip('AI 旗舰(Sharp) 2×', _bUp == 'aisharp2',
                    () => setState(() => _bUp = 'aisharp2')),
                _choiceChip('AI 旗舰(Sharp) 4×', _bUp == 'aisharp4',
                    () => setState(() => _bUp = 'aisharp4')),
                _choiceChip('NAI 官方 2× (0.25分)', _bUp == 'nai2',
                    () => setState(() => _bUp = 'nai2')),
                _choiceChip('NAI 官方 4× (0.25分)', _bUp == 'nai4',
                    () => setState(() => _bUp = 'nai4')),
              ],
            ),
            const SizedBox(height: 6),
            Text('本地 AI 三档免费离线运行；NAI 官方云端按张扣 0.25 积分（白名单免扣、失败退还）。',
                style: TextStyle(fontSize: 10.5, color: Cat.muted)),
          ]),
          const SizedBox(height: 8),

          // ③ 批量调色
          _foldCard('tune', '③ 批量调色增强', _bTuneOn ? '已开启' : '关闭', [
            _switchRow('启用统一调色', _bTuneOn, (v) => setState(() => _bTuneOn = v)),
            if (_bTuneOn) ...[
              _sliderRow('亮度', '${_bBright.round()}%', _bBright, 60, 150, (v) => setState(() => _bBright = v)),
              _sliderRow('对比度', '${_bContrast.round()}%', _bContrast, 60, 160, (v) => setState(() => _bContrast = v)),
              _sliderRow('饱和度', '${_bSat.round()}%', _bSat, 0, 180, (v) => setState(() => _bSat = v)),
              _sliderRow('冷暖', '${_bWarm.round()}', _bWarm, -40, 60, (v) => setState(() => _bWarm = v)),
              _sliderRow('暗角', '${_bVig.round()}%', _bVig, 0, 100, (v) => setState(() => _bVig = v)),
            ],
          ]),
          const SizedBox(height: 8),

          // ④ 批量裁切翻转
          _foldCard('crop', '④ 批量裁切与翻转',
              (_bCrop != 'none' || _bTrans != 'none') ? '已配置' : '关闭', [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: ['none', '1:1', '2:3', '3:2', '9:16', '16:9']
                  .map((r) => _choiceChip(r == 'none' ? '不裁切' : r, _bCrop == r,
                      () => setState(() => _bCrop = r)))
                  .toList(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: const [
                ('none', '不旋转'),
                ('rotL', '左旋90°'),
                ('rotR', '右旋90°'),
                ('flipH', '镜像'),
              ]
                  .map((e) => _choiceChip(e.$2, _bTrans == e.$1,
                      () => setState(() => _bTrans = e.$1)))
                  .toList(),
            ),
          ]),
          const SizedBox(height: 8),

          // ⑤ 批量印水印
          _foldCard('wm', '⑤ 批量印水印', _bWmOn ? '已开启' : '关闭', [
            _switchRow('整批统一盖水印', _bWmOn, (v) => setState(() => _bWmOn = v)),
            if (_bWmOn) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _choiceChip('朱砂方印', _wmCfg.type == 'seal', () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'seal'))),
                  _choiceChip('文字署名', _wmCfg.type == 'text', () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'text'))),
                  _choiceChip('图片Logo', _wmCfg.type == 'img', () => setState(() => _wmCfg = _wmCfg.copyWith(type: 'img'))),
                ],
              ),
              const SizedBox(height: 6),
              if (_wmCfg.type == 'img')
                OutlinedButton(
                  onPressed: () async {
                    final p = await pickImage(context, allowServer: false);
                    if (!mounted || p == null) return;
                    setState(() => _wmCfg = _wmCfg.copyWith(logoBytes: p.bytes, logoName: p.name));
                  },
                  child: Text(_wmCfg.logoName.isEmpty ? '选择 Logo 图片' : _wmCfg.logoName),
                )
              else
                TextField(
                  controller: _wmTextCtl,
                  decoration: const InputDecoration(labelText: '水印文字'),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: const [
                  ('br', '右下'),
                  ('bl', '左下'),
                  ('tr', '右上'),
                  ('tl', '左上'),
                  ('center', '居中'),
                  ('tile', '全屏平铺'),
                ]
                    .map((e) => _choiceChip(e.$2, _wmCfg.pos == e.$1,
                        () => setState(() => _wmCfg = _wmCfg.copyWith(pos: e.$1))))
                    .toList(),
              ),
              const SizedBox(height: 4),
              _sliderRow('大小缩放', '${_wmCfg.size.round()}%', _wmCfg.size, 40, 220,
                  (v) => setState(() => _wmCfg = _wmCfg.copyWith(size: v))),
              _sliderRow('透明度', '${_wmCfg.opacity.round()}%', _wmCfg.opacity, 10,
                  100, (v) => setState(() => _wmCfg = _wmCfg.copyWith(opacity: v))),
            ],
          ]),
          const SizedBox(height: 8),

          // ⑥ 批量漫画嵌字
          _foldCard('comic', '⑥ 批量漫画嵌字', _bComicOn ? '已开启' : '关闭', [
            _switchRow('整批印上台词', _bComicOn, (v) => setState(() => _bComicOn = v)),
            if (_bComicOn) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _bComicCtl,
                decoration: const InputDecoration(labelText: '统一台词内容'),
              ),
            ],
          ]),
          const SizedBox(height: 8),

          // ⑦ 批量混淆与伪装
          _foldCard('crypto', '⑦ 批量混淆与伪装', _bExtra == 'none' ? '关闭' : _bExtra, [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: const [
                ('none', '无'),
                ('enc', 'Gilbert加密'),
                ('dec', 'Gilbert还原'),
                ('disguise', 'PNG伪装'),
                ('extract', '伪装提取'),
              ]
                  .map((e) => _choiceChip(e.$2, _bExtra == e.$1,
                      () => setState(() => _bExtra = e.$1)))
                  .toList(),
            ),
            if (_bExtra == 'disguise') ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final p = await pickImage(context);
                  if (!mounted || p == null) return;
                  setState(() => _bCover = p);
                },
                child: Text(_bCover == null ? '选择统一封面图' : '封面：${_bCover!.name}'),
              ),
            ],
          ]),
          const SizedBox(height: 8),

          // ⑧ 导出格式与脱敏
          _foldCard('basic', '⑧ 导出格式与脱敏',
              _bFmt == StripFormat.jpg ? 'JPG' : 'PNG', [
            _switchRow('六重核弹级去数据', _bNuclear, (v) => setState(() => _bNuclear = v)),
            const SizedBox(height: 6),
            _seg2(
              'Pixiv JPG',
              _bFmt == StripFormat.jpg,
              () => setState(() => _bFmt = StripFormat.jpg),
              '纯净 PNG',
              _bFmt == StripFormat.png,
              () => setState(() => _bFmt = StripFormat.png),
            ),
            const SizedBox(height: 6),
            _maxSideChips(_bMaxSide, (v) => setState(() => _bMaxSide = v)),
            const SizedBox(height: 6),
            _seg2(
              '随机脱敏名',
              _bNaming == 'rand',
              () => setState(() => _bNaming = 'rand'),
              '日期序号名',
              _bNaming == 'date',
              () => setState(() => _bNaming = 'date'),
            ),
          ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          if (_batchHint.isNotEmpty) ...[
            Text(_batchHint, style: TextStyle(fontSize: 11.5, color: Cat.muted)),
            const SizedBox(height: 6),
          ],
          FilledButton(
            onPressed: _batchLocked ? null : _runBatchPipeline,
            child: Text(_batchRunning
                ? '流水线处理中…'
                : (_batchSaving
                    ? '保存 / 导出中…'
                    : '开始批量处理（${_batchItems.length} 张）')),
          ),
          if (errCnt > 0) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 42),
                foregroundColor: Cat.danger,
                side: BorderSide(color: Cat.danger.withValues(alpha: 0.55)),
              ),
              onPressed: _batchLocked ? null : _retryFailedBatchItems,
              icon: const Icon(Icons.replay_rounded, size: 17),
              label: Text('重试失败项 ($errCnt)'),
            ),
          ],
          if (doneCnt > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _batchLocked ? null : _batchSaveAllToGallery,
                    child: Text(_batchSaving ? '保存中…' : '全部保存($doneCnt)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: (_batchLocked || _singleBusy)
                        ? null
                        : _batchExportZip,
                    child: const Text('导出 ZIP'),
                  ),
                ),
              ],
            ),
          ],
          if (_batchItems.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: _batchLocked ? null : _batchExportPromptsTxt,
                    child: const Text('导出提示词 TXT'),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _batchLocked
                        ? null
                        : () => setState(() {
                              _batchItems.clear();
                              _batchDone = 0;
                              _batchHint = '';
                            }),
                    child: Text('清空队列', style: TextStyle(color: Cat.danger)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    if (Cat.studio) {
      return StudioGlass(radius: 22, padding: const EdgeInsets.all(14), child: inner);
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Cat.line),
      ),
      child: inner,
    );
  }

  Widget _buildBatchQueue(bool wide) {
    final doneCnt =
        _batchItems.where((x) => x.status == 'done' && x.outBytes != null).length;
    final prog = _batchItems.isEmpty ? 0.0 : (_batchDone / _batchItems.length);

    final grid = _batchItems.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(200, 52),
                ),
                onPressed: _batchLocked ? null : _batchAddMulti,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('点击批量添加多张图片'),
              ),
            ),
          )
        : GridView.builder(
            shrinkWrap: !wide,
            physics: wide
                ? null
                : const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 170,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.78,
            ),
            itemCount: _batchItems.length,
            itemBuilder: (_, idx) {
              final it = _batchItems[idx];
              final hasOut = it.outBytes != null;
              return GestureDetector(
                onTap: (hasOut && !_batchLocked)
                    ? () => _showBatchCompareDialog(idx)
                    : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: Cat.blushSoft.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: it.status == 'err'
                          ? Cat.danger.withValues(alpha: 0.65)
                          : Cat.line,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              hasOut ? it.outBytes! : it.activeBytes,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            ),
                            Positioned(
                              top: 6,
                              left: 6,
                              child: GestureDetector(
                                onTap: _batchLocked
                                    ? null
                                    : () => _openBatchCensor(idx),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: it.censored
                                        ? const Color(0xCC065F46)
                                        : const Color(0xC2090A0F),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.28)),
                                  ),
                                  child: Text(
                                    it.censored ? '已打码' : '打码',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: GestureDetector(
                                onTap: _batchLocked
                                    ? null
                                    : () => setState(() {
                                          _batchItems.removeAt(idx);
                                          _batchDone = _batchItems
                                              .where((e) =>
                                                  e.status == 'done' ||
                                                  e.status == 'err')
                                              .length;
                                        }),
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: const BoxDecoration(
                                    color: Color(0xC2090A0F),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: const Icon(Icons.close,
                                      size: 13, color: Colors.white),
                                ),
                              ),
                            ),
                            if (hasOut)
                              Positioned(
                                bottom: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xC2090A0F),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.22),
                                    ),
                                  ),
                                  child: const Text(
                                    '点击对比',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              it.outName.isNotEmpty ? it.outName : it.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: Cat.ink),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              it.status == 'done' && it.outBytes != null
                                  ? '${_fmtSize(it.origBytes.length)} → ${_fmtSize(it.outBytes!.length)}'
                                  : (it.status == 'run'
                                      ? '处理中…'
                                      : (it.status == 'err'
                                          ? '处理失败'
                                          : '等待处理')),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: it.status == 'done'
                                    ? Cat.success
                                    : (it.status == 'err'
                                        ? Cat.danger
                                        : Cat.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );

    final inner = Column(
      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('待处理队列（${_batchItems.length} 张）',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Cat.ink)),
            Text('已完成 $doneCnt / ${_batchItems.length}',
                style: TextStyle(fontSize: 12, color: Cat.muted)),
          ],
        ),
        if (_batchItems.isNotEmpty) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: prog,
              minHeight: 5,
              backgroundColor: Cat.line,
              color: Cat.studio ? Colors.white : Cat.roseDeep,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (wide) Expanded(child: grid) else grid,
      ],
    );

    if (Cat.studio) {
      return StudioGlass(radius: 22, padding: const EdgeInsets.all(14), child: inner);
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Cat.line),
      ),
      child: inner,
    );
  }

  // ==================== 通用小组件 ====================
  Widget _panelTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(t,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700, color: Cat.ink)),
      );

  Widget _hudPill(String text) => _hudPillWidget(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontWeight: FontWeight.w600),
          ),
        ),
      );

  Widget _hudPillWidget(Widget child) => Container(
        decoration: BoxDecoration(
          color: const Color(0xCC11141E),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: child,
      );

  Widget _hudBtn(String label, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: on ? const Color(0xFF090A0F) : Colors.white,
            ),
          ),
        ),
      );

  Widget _switchRow(String title, bool value, ValueChanged<bool> onChanged) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Cat.blushSoft.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Cat.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(title,
                  style: TextStyle(fontSize: 12.5, color: Cat.ink)),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      );

  Widget _seg2(String a, bool onA, VoidCallback tapA, String b, bool onB,
          VoidCallback tapB) =>
      Row(
        children: [
          Expanded(child: _choiceChip(a, onA, tapA, center: true)),
          const SizedBox(width: 8),
          Expanded(child: _choiceChip(b, onB, tapB, center: true)),
        ],
      );

  Widget _choiceChip(String label, bool on, VoidCallback onTap,
          {bool center = false}) =>
      GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          alignment: center ? Alignment.center : null,
          decoration: BoxDecoration(
            color: on
                ? (Cat.studio ? Colors.white : Cat.roseDeep)
                : Cat.blushSoft.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: on ? Colors.transparent : Cat.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on
                  ? (Cat.studio ? const Color(0xFF090A0F) : Colors.white)
                  : Cat.ink,
            ),
          ),
        ),
      );

  Widget _miniAction(String label, VoidCallback onTap) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: _busy ? null : onTap,
        child: Text(label, style: const TextStyle(fontSize: 12)),
      );

  Widget _sliderRow(String title, String valText, double val, double min,
          double max, ValueChanged<double> onChanged) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: TextStyle(fontSize: 12, color: Cat.muted)),
              Text(valText,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Cat.ink)),
            ],
          ),
          Slider(value: val.clamp(min, max), min: min, max: max, onChanged: onChanged),
        ],
      );

  Widget _maxSideChips(int cur, ValueChanged<int> onPick) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: const [
          (0, '原尺寸'),
          (2048, '2048px'),
          (1600, '1600px'),
          (1280, '1280px'),
        ]
            .map((e) => _choiceChip(e.$2, cur == e.$1, () => onPick(e.$1)))
            .toList(),
      );

  Widget _batchCard({required Widget child}) => Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: Cat.blushSoft.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Cat.line),
        ),
        child: child,
      );

  Widget _foldCard(
      String key, String title, String badge, List<Widget> children) {
    final open = _batchOpen == key;
    return _batchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => setState(() => _batchOpen = open ? '' : key),
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Cat.ink)),
                ),
                Text('$badge ${open ? "▾" : "▸"}',
                    style: TextStyle(fontSize: 11.5, color: Cat.muted)),
              ],
            ),
          ),
          if (open) ...[
            const SizedBox(height: 10),
            ...children,
          ],
        ],
      ),
    );
  }
}

class _EagerPanGestureRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _StudioCensorOverlay extends CustomPainter {
  final String shape;
  final List<Offset> pts;
  final double brushRatio;
  final double zoom;
  final Offset? hoverRel;

  _StudioCensorOverlay(
    this.shape,
    this.pts, {
    required this.brushRatio,
    this.zoom = 1.0,
    this.hoverRel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final minSide = math.min(size.width, size.height);
    final brushRad = math.max(4.0, brushRatio * minSide);
    final z = zoom.clamp(1.0, 8.0);

    if (pts.isNotEmpty) {
      if (shape == 'rect' && pts.length >= 2) {
        final r = Rect.fromPoints(
          Offset(pts.first.dx * size.width, pts.first.dy * size.height),
          Offset(pts.last.dx * size.width, pts.last.dy * size.height),
        );
        canvas.drawRect(r, Paint()..color = Colors.white.withValues(alpha: 0.22));
        canvas.drawRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 / z
            ..color = Colors.white,
        );
      } else {
        final p = Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = brushRad * 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        if (pts.length == 1) {
          canvas.drawCircle(
            Offset(pts.first.dx * size.width, pts.first.dy * size.height),
            brushRad,
            Paint()..color = Colors.white.withValues(alpha: 0.45),
          );
        } else {
          final path = Path()
            ..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
          for (int i = 1; i < pts.length; i++) {
            path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
          }
          canvas.drawPath(path, p);
        }
      }
    }

    if (hoverRel != null && shape == 'brush') {
      final center = Offset(
        hoverRel!.dx * size.width,
        hoverRel!.dy * size.height,
      );
      canvas.drawCircle(
        center,
        brushRad,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 / z
          ..color = Colors.black.withValues(alpha: 0.55),
      );
      canvas.drawCircle(
        center,
        brushRad,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 / z
          ..color = Colors.white.withValues(alpha: 0.95),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StudioCensorOverlay old) =>
      old.pts != pts ||
      old.shape != shape ||
      old.brushRatio != brushRatio ||
      old.zoom != zoom ||
      old.hoverRel != hoverRel;
}
