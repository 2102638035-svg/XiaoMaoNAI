import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../local_gallery_io.dart';
import '../nai_client.dart';
import '../own_gen.dart';
import '../pick_image.dart';
import '../png_meta.dart';
import '../save.dart';
import '../store.dart';
import '../studio_lab_engine.dart';
import '../studio_ui.dart';
import '../tagdict.dart';
import '../theme.dart';
import '../utils/nuclear_strip.dart';
import '../utils/prompt_tools.dart';
import '../widgets/before_after_slider.dart';
import '../widgets/char_position_grid.dart';
import '../widgets/nai_quota_banner.dart';
import '../widgets/prompt_chip_editor.dart';
import '../widgets/spotlight_tour.dart';
import 'mask_editor_page.dart';
import 'toolbox_page.dart';

class _RefItem {
  final Uint8List bytes;
  final String dataUri;
  String mode = 'character&style';
  double strength = 0.6;
  double fidelity = 1.0;

  _RefItem({
    required this.bytes,
    required this.dataUri,
  });
}

class _CharItem {
  String prompt = '';
  String uc = '';
  double x = 0.5;
  double y = 0.5;
  bool autoPos = true;
  final TextEditingController promptCtl = TextEditingController();
  final TextEditingController ucCtl = TextEditingController();

  void dispose() {
    promptCtl.dispose();
    ucCtl.dispose();
  }
}

/// 原生 Krea 光学毛玻璃创作台（PC 三区沉浸式 / 手机端键盘友好顺滑流式布局）
/// 完整继承原版 GenPage 全部功能与优化，并与经典版通过 Store 互通草稿和参数
class StudioGenPage extends StatefulWidget {
  const StudioGenPage({super.key});

  @override
  State<StudioGenPage> createState() => _StudioGenPageState();
}

class _StudioGenPageState extends State<StudioGenPage> {
  String _sideTab = 'params'; // 'params' | 'ref' | 'style'
  final _promptCtl = TextEditingController();
  final _negCtl = TextEditingController();
  final _seedCtl = TextEditingController();
  final _styleSearchCtl = TextEditingController();

  // 正负面提示词与手机画布自由调节高度（与 Store 持久化互通）
  int _promptLines = 4;
  int _negLines = 2;
  bool _showNeg = true;
  double _canvasHeight = 0.0; // 0 表示按屏幕比例自动（56% 屏高）
  bool _draggingCanvas = false;

  // 参数（与 Store 持久化双向互通）
  List<String> _models = ['nai-diffusion-5-full', 'nai-diffusion-4-5-full'];
  List<String> _samplers = ['k_euler_ancestral', 'k_euler', 'k_dpmpp_2m'];
  List<String> _noises = ['karras', 'native', 'exponential', 'polyexponential'];
  List<Map<String, dynamic>> _styles = [];
  List<Map<String, dynamic>> _userPresets = [];

  String _model = 'nai-diffusion-5-full';
  int _width = 832;
  int _height = 1216;
  int _steps = 28;
  int _maxSteps = 40;
  bool _isV5Model(String m) {
    final lo = m.toLowerCase();
    return lo.startsWith('nai-diffusion-5') || lo.contains('diffusion-5');
  }
  double _scale = 6.0;
  double _cfg = 0.0;
  String _sampler = 'k_euler_ancestral';
  String _noise = 'karras';
  String _preset = '';
  String _presetMode = 'prepend';
  int _userPreset = 0;
  String _wm = 'br';
  String _wmStyle = 'seal';
  bool _wmKeepMeta = false;
  bool _stream = false;

  // 站内公告
  String _annId = '';
  String _annText = '';
  bool _annShow = false;

  // 参考图 / 图生图 / 蒙版 / 多角色
  final List<_RefItem> _refs = [];
  Uint8List? _initImgBytes;
  Uint8List? _maskBytes;
  List<MaskStroke> _maskStrokes = [];
  bool _maskInv = false;
  double _i2iStrength = 0.70;
  double _i2iNoise = 0.0;
  bool _i2iAddOrig = true;
  final List<_CharItem> _chars = [];

  // 画布状态
  Uint8List? _heroBytes;
  bool _generating = false;
  String _statusText = '';
  Timer? _pollTimer;

  // v3.0.0：芯片模式 / 胶片条 / 对比上一张 / 连抽队列 / 桌面拖图
  bool _chipMode = false;
  bool _negChipMode = false;
  String _lastSyntaxWarnKey = '';

  // 交互式聚光灯新手引导绑定锚点
  final _tourCanvasKey = GlobalKey();
  final _tourPromptBoxKey = GlobalKey();
  final _tourChipBtnKey = GlobalKey();
  final _tourCleanBtnKey = GlobalKey();
  final _tourNegBoxKey = GlobalKey();
  final _tourParamsBarKey = GlobalKey();
  final _tourToolboxChipKey = GlobalKey();
  final _tourBatchKey = GlobalKey();
  final _tourGenBtnKey = GlobalKey();
  final List<Uint8List> _sessionStrip = [];
  int _stripIndex = 0;
  bool _comparePrev = false;
  int _batchCount = 1; // 1 / 2 / 4
  int _batchTotal = 1;
  int _batchDone = 0;
  int _batchRemaining = 0;
  bool _batchCancelled = false;
  int _genEpoch = 0;
  Uint8List? _heroBeforeStream;
  String _lastPicksHint = '';
  bool _dropHover = false;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  int get _prevStripIndex {
    if (_sessionStrip.length < 2) return 0;
    return (_stripIndex + 1 < _sessionStrip.length)
        ? _stripIndex + 1
        : _stripIndex - 1;
  }

  // 离线标签即时补全（正面 & 负面双支持，中文 1 字 / 英文 2 字即触发）
  Timer? _sugTimer;
  List<Map<String, dynamic>> _tagSugs = [];
  bool _sugForNeg = false;
  String _sugToken = '';
  final _promptFocus = FocusNode();
  final _negFocus = FocusNode();

  static const _ratios = <(String, int, int, double, double)>[
    ('2:3 竖图', 832, 1216, 14, 20),
    ('3:2 横图', 1216, 832, 20, 14),
    ('1:1 方图', 1024, 1024, 16, 16),
    ('9:16 长竖', 768, 1344, 12, 21),
    ('16:9 宽屏', 1344, 768, 21, 12),
    ('轻竖图', 512, 768, 13, 19),
  ];

  static const _wmPositions = <(String, String)>[
    ('br', '水印：右下'),
    ('bl', '水印：左下'),
    ('tr', '水印：右上'),
    ('tl', '水印：左上'),
    ('tc', '水印：中上'),
    ('bc', '水印：中下'),
    ('ml', '水印：左中'),
    ('mr', '水印：右中'),
    ('no', '关闭自带水印'),
  ];

  @override
  void initState() {
    super.initState();
    _restoreStore();
    _loadOptions();
    _loadAnnouncement();

    pendingPrompt.addListener(_onPendingPrompt);
    pendingPreset.addListener(_onPendingPreset);
    pendingParams.addListener(_onPendingParams);
    appendToPrompt.addListener(_onAppendPrompt);
    appendToNegative.addListener(_onAppendNegative);
    pendingInitImage.addListener(_onPendingInitImage);
    userPresetRev.addListener(_loadUserPresets);
    ownApiMode.addListener(_onOwnApiModeChanged);
    showSnippetsNotifier.value = Store.showPromptSnippets;
    showSnippetsNotifier.addListener(_onShowSnippetsChanged);
    replayTourRev.addListener(_onReplayTour);

    // 首次登录进入主界面时自动触发一次且仅这一次新手引导
    if (!Store.tourSeen) {
      Store.setTourSeen(true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 650), () {
          if (mounted && shellTab.value == 0) {
            _startInteractiveTour();
          }
        });
      });
    }
  }

  void _onReplayTour() {
    if (!mounted) return;
    _startInteractiveTour();
  }

  void _onShowSnippetsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onOwnApiModeChanged() {
    if (!mounted) return;
    if ((ownApiMode.value || Store.guestMode) && _batchCount > 1) {
      setState(() => _batchCount = 1);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _genEpoch++;
    _pollTimer?.cancel();
    _sugTimer?.cancel();
    pendingPrompt.removeListener(_onPendingPrompt);
    pendingPreset.removeListener(_onPendingPreset);
    pendingParams.removeListener(_onPendingParams);
    appendToPrompt.removeListener(_onAppendPrompt);
    appendToNegative.removeListener(_onAppendNegative);
    pendingInitImage.removeListener(_onPendingInitImage);
    userPresetRev.removeListener(_loadUserPresets);
    ownApiMode.removeListener(_onOwnApiModeChanged);
    showSnippetsNotifier.removeListener(_onShowSnippetsChanged);
    replayTourRev.removeListener(_onReplayTour);
    for (final c in _chars) {
      c.dispose();
    }
    _promptCtl.dispose();
    _negCtl.dispose();
    _seedCtl.dispose();
    _promptFocus.dispose();
    _negFocus.dispose();
    _styleSearchCtl.dispose();
    super.dispose();
  }

  void _restoreStore() {
    _width = Store.width;
    _height = Store.height;
    _steps = Store.steps;
    _scale = Store.scale;
    _sampler = Store.sampler;
    _noise = Store.noise;
    _wm = Store.wmPos == 'off' ? 'no' : Store.wmPos;
    _wmStyle = const ['seal', 'text', 'none', 'mine'].contains(Store.wmStyle)
        ? Store.wmStyle
        : 'seal';
    _preset = Store.preset;
    _presetMode = Store.presetMode;
    _userPreset = Store.userPresetId;
    _stream = Store.useStream;
    _promptLines = Store.promptLines.clamp(2, 12);
    _negLines = Store.negLines.clamp(1, 10);
    _canvasHeight = Store.canvasHeight;
    _promptCtl.text = Store.prompt;
    _negCtl.text = Store.negative;
    if (Store.model.isNotEmpty) _model = Store.model;
  }

  void _saveDraft() {
    Store.setPrompt(_promptCtl.text);
    Store.setNegative(_negCtl.text);
  }

  Future<void> _loadAnnouncement() async {}

  Future<void> _loadOptions() async {
    if (mounted) {
      setState(() {
        _models = List<String>.from(NaiClient.models);
        if (!_models.contains(_model)) _model = _models.first;
        _samplers = List<String>.from(NaiClient.samplers);
        if (!_samplers.contains(_sampler)) _sampler = _samplers.first;
        _noises = List<String>.from(NaiClient.noiseSchedulers);
        if (!_noises.contains(_noise)) _noise = _noises.first;
        _maxSteps = 50;
        _styles = const [];
      });
    }
    await _loadUserPresets();
  }

  Future<void> _loadUserPresets() async {
    if (!mounted) return;
    setState(() {
      _userPresets = Store.localPresets;
    });
  }

  // ---- 总线联动（与图库 / 历史 / 组合库无缝互通） ----
  void _onPendingPrompt() {
    final v = pendingPrompt.value;
    if (v.isEmpty || !mounted) return;
    _promptCtl.text = v;
    _saveDraft();
    pendingPrompt.value = '';
    setState(() {
      _lastSyntaxWarnKey = PromptTools.validateSyntax(v).join('|');
    });
    shellTab.value = 0;
  }

  void _onPendingPreset() {
    final v = pendingPreset.value;
    if (v.isEmpty || !mounted) return;
    setState(() => _preset = v);
    Store.setPreset(v);
    pendingPreset.value = '';
    shellTab.value = 0;
  }

  void _onPendingParams() {
    final p = pendingParams.value;
    if (p.isEmpty || !mounted) return;
    setState(() {
      if (p['prompt'] != null) _promptCtl.text = p['prompt'].toString();
      if (p['negative'] != null) _negCtl.text = p['negative'].toString();
      if (p['width'] is num && p['height'] is num) {
        _width = (p['width'] as num).toInt();
        _height = (p['height'] as num).toInt();
      } else if (p['size'] != null) {
        final parts = p['size'].toString().toLowerCase().split('x');
        if (parts.length == 2) {
          final pw = int.tryParse(parts[0].trim());
          final ph = int.tryParse(parts[1].trim());
          if (pw != null && ph != null && pw >= 64 && ph >= 64) {
            _width = pw;
            _height = ph;
          }
        }
      }
      if (p['steps'] is num) {
        _steps = (p['steps'] as num).toInt().clamp(10, _maxSteps);
      }
      if (p['scale'] is num) {
        _scale = (p['scale'] as num).toDouble().clamp(1.0, 12.0);
      }
      if (p['cfg'] is num) {
        _cfg = (p['cfg'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (p['seed'] != null) _seedCtl.text = p['seed'].toString();
      if (p['sampler'] != null && _samplers.contains(p['sampler'].toString())) {
        _sampler = p['sampler'].toString();
      }
      if (p['noise_schedule'] != null &&
          _noises.contains(p['noise_schedule'].toString())) {
        _noise = p['noise_schedule'].toString();
      }
      if (p['model'] != null && _models.contains(p['model'].toString())) {
        _model = p['model'].toString();
      }
      if (p['preset'] is String) _preset = p['preset'].toString();
    });
    _saveDraft();
    Store.setSize(_width, _height);
    Store.setSteps(_steps);
    Store.setScale(_scale);
    Store.setSampler(_sampler);
    Store.setNoise(_noise);
    Store.setModel(_model);
    Store.setPreset(_preset);
    pendingParams.value = const {};
    shellTab.value = 0;
  }

  void _onAppendPrompt() {
    final v = appendToPrompt.value.trim();
    if (v.isEmpty || !mounted) return;
    final cur = _promptCtl.text.trim();
    _promptCtl.text = cur.isEmpty
        ? v
        : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $v';
    _saveDraft();
    appendToPrompt.value = '';
    setState(() {});
    shellTab.value = 0;
  }

  void _onAppendNegative() {
    final v = appendToNegative.value.trim();
    if (v.isEmpty || !mounted) return;
    final cur = _negCtl.text.trim();
    _negCtl.text = cur.isEmpty
        ? v
        : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $v';
    _saveDraft();
    appendToNegative.value = '';
    setState(() => _showNeg = true);
    shellTab.value = 0;
  }

  void _onPendingInitImage() {
    final b = pendingInitImage.value;
    if (b == null || !mounted) return;
    setState(() {
      _initImgBytes = b;
      _maskBytes = null;
      _maskStrokes = [];
      _sideTab = 'ref';
    });
    pendingInitImage.value = null;
    shellTab.value = 0;
    _snack('已载入图生图底图');
  }

  // ---- 离线标签补全（正面 & 负面双支持） ----
  void _onTextInput(bool isNegative) {
    _saveDraft();
    if (!isNegative) {
      final wk = PromptTools.validateSyntax(_promptCtl.text).join('|');
      if (wk != _lastSyntaxWarnKey) {
        _lastSyntaxWarnKey = wk;
        setState(() {});
      }
    }
    _sugTimer?.cancel();
    final ctl = isNegative ? _negCtl : _promptCtl;
    final text = ctl.text;
    final sel = ctl.selection.baseOffset;
    if (sel <= 0 || sel > text.length) {
      if (_tagSugs.isNotEmpty) setState(() => _tagSugs = []);
      return;
    }
    final before = text.substring(0, sel);
    final m = RegExp(r'[^,，\n]+$').firstMatch(before);
    final token = (m?.group(0) ?? '').trim();
    final hasCjk = RegExp(r'[\u4e00-\u9fff]').hasMatch(token);
    if (token.isEmpty || (!hasCjk && token.length < 2)) {
      if (_tagSugs.isNotEmpty || _sugToken.isNotEmpty) {
        setState(() {
          _tagSugs = [];
          _sugToken = '';
        });
      }
      return;
    }
    _sugForNeg = isNegative;
    _sugToken = token;
    _sugTimer = Timer(const Duration(milliseconds: 100), () async {
      try {
        final list = await TagDictService.suggest(token, limit: 15);
        if (!mounted) return;
        setState(() => _tagSugs = list);
      } catch (_) {}
    });
  }

  void _applyTagSug(String tag) {
    final ctl = _sugForNeg ? _negCtl : _promptCtl;
    final focus = _sugForNeg ? _negFocus : _promptFocus;
    final text = ctl.text;
    final sel = ctl.selection.baseOffset.clamp(0, text.length);
    final before = text.substring(0, sel);
    final m = RegExp(r'[^,，\n]+$').firstMatch(before);
    final raw = m?.group(0) ?? '';
    final leadingSpaces = raw.length - raw.trimLeft().length;
    final start = sel - raw.length + leadingSpaces;
    final insert = '$tag, ';
    final next = text.substring(0, start) + insert + text.substring(sel);
    ctl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _saveDraft();
    setState(() {
      _tagSugs = [];
      _sugToken = '';
    });
    if (!focus.hasFocus) {
      focus.requestFocus();
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _startInteractiveTour() async {
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    const demoPrompt =
        'masterpiece, 1girl, solo, silver hair, heterochromia, cinematic lighting';
    const starterPrompt =
        'masterpiece, best quality, 1girl, solo, silver hair, blue eyes, starry night sky, glowing lantern, delicate lighting, detailed background';
    const starterNeg =
        'lowres, bad anatomy, bad hands, missing fingers, extra digits, blurry, worst quality, low quality, watermark, signature';

    await SpotlightTour.run(
      context,
      steps: <TourStep>[
        const TourStep(
          title: '欢迎使用 XiaoMaoNAI',
          body: '30 秒手把手带你走一遍核心操作，每步都会高亮真实按钮，学会就能直接出图！',
          icon: Icons.auto_awesome_rounded,
        ),
        TourStep(
          targetKey: _tourPromptBoxKey,
          title: '第一步：写下你想画的画面',
          body: '这里输入正面提示词（支持中英文）。不懂英文也没关系，下一步教你用双语芯片！',
          icon: Icons.edit_note_rounded,
          actionLabel: '填入演示词条',
          onAction: () {
            if (!mounted) return;
            setState(() {
              _promptCtl.text = demoPrompt;
              _lastSyntaxWarnKey =
                  PromptTools.validateSyntax(demoPrompt).join('|');
            });
            _saveDraft();
          },
        ),
        TourStep(
          targetKey: _tourChipBtnKey,
          holeRadius: 99,
          title: '第二步：开启双语芯片模式',
          body:
              '点这里把英文词变成带中文翻译的彩色胶囊！点任意胶囊能用加减框调权重、移到最前/最后、或临时停用；底部输入框打中文就能自动搜英文词添加。',
          icon: Icons.sell_outlined,
          actionLabel: '帮我切到芯片模式看看',
          onAction: () {
            if (!mounted) return;
            setState(() {
              if (!_chipMode && _promptCtl.text.trim().isEmpty) {
                _promptCtl.text = demoPrompt;
                _lastSyntaxWarnKey =
                    PromptTools.validateSyntax(demoPrompt).join('|');
                _saveDraft();
              }
              _chipMode = true;
            });
          },
        ),
        TourStep(
          targetKey: _tourCleanBtnKey,
          holeRadius: 99,
          title: '第三步：一键整理去重',
          body: '词条写乱、有重复或多余逗号时，点这里自动整理得干干净净。',
          icon: Icons.cleaning_services_outlined,
        ),
        TourStep(
          targetKey: _tourNegBoxKey,
          title: '第四步：负面提示词防画崩',
          body: '这里写「不想出现在画面里的东西」（如崩手、低画质、水印），同样支持点「芯片」看每个负面词的中文意思。',
          icon: Icons.block_outlined,
          onEnter: () {
            if (mounted && !_showNeg) {
              setState(() => _showNeg = true);
            }
          },
        ),
        TourStep(
          targetKey: _tourParamsBarKey,
          title: '第五步：挑选画风、尺寸与多角色站位',
          body:
              '在这里选 29 套画风预设、切换竖/横/方尺寸、上传精准参考图或图生图，还能在多角色面板用 5×5 棋盘安排双人站位和 source#/target# 互动！',
          icon: Icons.tune_rounded,
        ),
        TourStep(
          targetKey: _tourBatchKey,
          holeRadius: 99,
          title: '第六步：一键连抽队列',
          body: '想一次多抽几张挑最好的？选 ×2 或 ×4 连续自动出图，中途随时可以点红色按钮停止。',
          icon: Icons.burst_mode_outlined,
        ),
        TourStep(
          targetKey: _tourToolboxChipKey,
          holeRadius: 99,
          title: '第七步：后期图片工具箱',
          body:
              '出完图想 4× 高清超分并拉杆对比细节、AI 自动打码、缩放平移手动涂抹打码、六重核弹去隐私防发群炸图，或者批量流水线一键处理，都在这里！',
          icon: Icons.auto_fix_high_outlined,
        ),
        TourStep(
          targetKey: _tourCanvasKey,
          holeRadius: 22,
          title: '第八步：胶片条对比与拖图复刻',
          body:
              '出图后画布下方会出现本轮胶片条随时切换回看，右上角可「拉杆对比上一张」；电脑端把 PNG 原图直接拖进画布还能一键复刻全套参数！另外底栏/侧栏的「图库」支持搜词标星，「法典」可直接搜词条追加到正/负面词。',
          icon: Icons.photo_library_outlined,
        ),
        TourStep(
          targetKey: _tourGenBtnKey,
          holeRadius: 99,
          title: '最后一步：点这里开始生成！',
          body: '全部核心功能你已经摸透了！现在可以点下方按钮填一套精选入门配方直接试画，或点「完成引导」自由创作。',
          icon: Icons.play_arrow_rounded,
          actionLabel: '填入精选入门配方',
          onAction: () {
            if (!mounted) return;
            setState(() {
              _promptCtl.text = starterPrompt;
              _negCtl.text = starterNeg;
              _width = 832;
              _height = 1216;
              _lastSyntaxWarnKey =
                  PromptTools.validateSyntax(starterPrompt).join('|');
            });
            _saveDraft();
            Store.setSize(_width, _height);
            _snack('已填入入门配方，点开始生成即可出图！');
          },
        ),
      ],
      onFinish: () {
        Store.setTourSeen(true);
      },
    );
  }

  // ---- 出图与轮询（支持通配符自动展开与连抽队列） ----
  void _restoreHeroIfNeeded() {
    if (_sessionStrip.isNotEmpty) {
      final safeIdx = _stripIndex.clamp(0, _sessionStrip.length - 1);
      _heroBytes = _sessionStrip[safeIdx];
    } else {
      _heroBytes = _heroBeforeStream;
    }
    _heroBeforeStream = null;
  }

  void _stopBatch() {
    _genEpoch++;
    _pollTimer?.cancel();
    _pollTimer = null;
    setState(() {
      _batchCancelled = true;
      _batchRemaining = 0;
      _generating = false;
      _statusText = '';
      _restoreHeroIfNeeded();
    });
    _snack('已停止连抽队列');
  }

  Future<void> _doGenerate() async {
    if (_generating) return;
    FocusScope.of(context).unfocus();
    final rawPrompt = _promptCtl.text.trim();
    if (rawPrompt.isEmpty) {
      _snack('请先输入正面提示词');
      return;
    }

    _genEpoch++;
    final epoch = _genEpoch;
    _pollTimer?.cancel();
    _pollTimer = null;

    if (ownApiMode.value || Store.guestMode) {
      if (_batchCount > 1) {
        setState(() => _batchCount = 1);
        _snack('自带接口模式仅支持单张出图');
      }
      _batchTotal = 1;
      _batchDone = 0;
      _batchRemaining = 1;
      _batchCancelled = false;
      final expanded =
          PromptTools.expandWildcards(rawPrompt, Store.customWildcards);
      final effectivePrompt = expanded.text.trim();
      final picksHint = expanded.picks.isNotEmpty
          ? ' · 抽中 ${expanded.picks.take(3).join(" / ")}'
          : '';
      setState(() {
        _generating = true;
        _tagSugs = [];
        _statusText = '提交绘制任务$picksHint';
      });
      await ownApiGenerate(
        context: context,
        prompt: effectivePrompt.isEmpty ? rawPrompt : effectivePrompt,
        negative: PromptTools.stripMuted(_negCtl.text.trim()),
        width: _width,
        height: _height,
        steps: _steps,
        scale: _scale,
        sampler: _sampler,
        seed: _seedCtl.text.trim(),
      );
      if (!mounted || epoch != _genEpoch) return;
      _batchDone = 1;
      _batchRemaining = 0;
      setState(() {
        _generating = false;
        _statusText = '';
      });
      return;
    }

    _batchTotal = _batchCount;
    _batchDone = 0;
    _batchRemaining = _batchCount;
    _batchCancelled = false;
    _heroBeforeStream = _heroBytes;

    await _runBatchItem(epoch);
  }

  String _batchPrefix(String base) {
    final prefix = _batchTotal > 1 ? '[${_batchDone + 1}/$_batchTotal] ' : '';
    final suffix = _lastPicksHint.isNotEmpty ? ' · $_lastPicksHint' : '';
    return '$prefix$base$suffix';
  }

  Future<void> _onBatchStepFinished(bool ok, int epoch,
      {String? errMsg}) async {
    if (!mounted || _batchCancelled || epoch != _genEpoch) return;
    if (!ok) {
      setState(() {
        _generating = false;
        _statusText = '';
        _batchRemaining = 0;
        _restoreHeroIfNeeded();
      });
      if (errMsg != null && errMsg.isNotEmpty) _snack(errMsg);
      return;
    }

    _batchDone++;
    _batchRemaining--;
    if (!_batchCancelled && _batchRemaining > 0) {
      setState(() {
        _statusText = '准备连抽第 ${_batchDone + 1}/$_batchTotal 张…';
      });
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted || _batchCancelled || epoch != _genEpoch) return;
      await _runBatchItem(epoch);
      return;
    }

    final doneCount = _batchDone;
    final picks = _lastPicksHint;
    _heroBeforeStream = null;
    setState(() {
      _generating = false;
      _statusText = '';
    });
    if (_batchTotal > 1) {
      _snack('连抽完成（共 $doneCount 张）${picks.isNotEmpty ? " · $picks" : ""}');
    } else {
      _snack('出图完成${picks.isNotEmpty ? " · $picks" : ""}');
    }
  }

  Future<void> _runBatchItem(int epoch) async {
    if (!mounted || _batchCancelled || epoch != _genEpoch) return;
    final rawPrompt = _promptCtl.text.trim();
    if (rawPrompt.isEmpty) {
      await _onBatchStepFinished(false, epoch, errMsg: '请先输入正面提示词');
      return;
    }

    final expanded =
        PromptTools.expandWildcards(rawPrompt, Store.customWildcards);
    final effectivePrompt =
        expanded.text.trim().isEmpty ? rawPrompt : expanded.text.trim();
    _lastPicksHint = expanded.picks.isNotEmpty
        ? '抽中 ${expanded.picks.take(3).join(" / ")}'
        : '';

    final stepIdx = _batchDone;
    final rawSeed = _seedCtl.text.trim();
    String effectiveSeed = rawSeed;
    if (_batchTotal > 1 && stepIdx > 0 && rawSeed.isNotEmpty) {
      final baseSeed = int.tryParse(rawSeed);
      if (baseSeed != null) {
        effectiveSeed = (baseSeed + stepIdx).toString();
      }
    }

    setState(() {
      _generating = true;
      _statusText = _batchPrefix('提交绘制任务…');
      _tagSugs = [];
    });

    try {
      // 合并选中的本地预设（前置或后置）
      var finalPrompt = effectivePrompt;
      var finalNegative = PromptTools.stripMuted(_negCtl.text.trim());
      if (_userPreset > 0) {
        final matched = _userPresets.where(
            (e) => (e['id'] as num?)?.toInt() == _userPreset);
        if (matched.isNotEmpty) {
          final p = matched.first;
          final pPos = (p['content'] ?? '').toString().trim();
          final pNeg = (p['negative'] ?? '').toString().trim();
          if (pPos.isNotEmpty) {
            finalPrompt = _presetMode == 'append'
                ? '$finalPrompt, $pPos'
                : '$pPos, $finalPrompt';
          }
          if (pNeg.isNotEmpty) {
            finalNegative = finalNegative.isEmpty
                ? pNeg
                : (_presetMode == 'append'
                    ? '$finalNegative, $pNeg'
                    : '$pNeg, $finalNegative');
          }
        }
      }

      final charList = _chars
          .where((c) => c.prompt.trim().isNotEmpty)
          .map((c) => <String, dynamic>{
                'char_caption': c.prompt.trim(),
                'negative': c.uc.trim(),
                if (!c.autoPos)
                  'centers': [
                    {'x': c.x, 'y': c.y}
                  ],
              })
          .toList();

      final refList = _refs.map((r) {
        final uri = r.dataUri;
        final b64 = uri.contains(',') ? uri.substring(uri.indexOf(',') + 1) : uri;
        return <String, dynamic>{
          'b64': b64,
          'type': (!_isV5Model(_model) && r.mode == 'costume')
              ? 'character&style'
              : r.mode,
          'strength': r.strength,
          'fidelity': r.fidelity,
        };
      }).toList();

      setState(() => _statusText = _batchPrefix('正在直连 NovelAI 绘制…'));

      final res = await NaiClient.generate(
        token: Store.naiToken,
        prompt: finalPrompt,
        negative: finalNegative,
        model: _model,
        width: _width,
        height: _height,
        steps: _steps,
        scale: _scale,
        seed: effectiveSeed.isEmpty ? null : int.tryParse(effectiveSeed),
        sampler: _sampler,
        noise: _noise,
        cfgRescale: _cfg,
        imageBase: Store.naiImageBase,
        charCaptions: charList.isEmpty ? null : charList,
        directorRefs: refList.isEmpty ? null : refList,
        initImageBytes: _initImgBytes,
        maskImageBytes: _maskBytes,
        strength: _i2iStrength,
        imgNoise: _i2iNoise,
        addOriginalImage: _i2iAddOrig,
      );

      if (!mounted || _batchCancelled || epoch != _genEpoch) return;

      await LocalGalleryIO.saveGenerated(
        bytes: res.bytes,
        prompt: finalPrompt,
        negative: finalNegative,
        model: res.model,
        width: _width,
        height: _height,
        steps: _steps,
        scale: _scale,
        seed: res.seed,
        sampler: _sampler,
        noise: _noise,
      );

      if (!mounted || _batchCancelled || epoch != _genEpoch) return;
      NaiQuotaStore.refresh(force: true);
      setState(() {
        _pushSessionImage(res.bytes);
        _heroBeforeStream = null;
      });
      await _onBatchStepFinished(true, epoch);
    } catch (e) {
      if (!mounted || _batchCancelled || epoch != _genEpoch) return;
      await _onBatchStepFinished(false, epoch,
          errMsg: e.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _pushSessionImage(Uint8List b) {
    _sessionStrip.insert(0, b);
    if (_sessionStrip.length > 20) {
      _sessionStrip.removeLast();
    }
    _stripIndex = 0;
    _heroBytes = b;
    _comparePrev = false;
  }


  static bool _isValidImageMagic(Uint8List b) {
    if (b.length < 12) return false;
    // PNG
    if (b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47 &&
        b[4] == 0x0D &&
        b[5] == 0x0A &&
        b[6] == 0x1A &&
        b[7] == 0x0A) {
      return true;
    }
    // JPEG
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return true;
    }
    // WebP (RIFF....WEBP)
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return true;
    }
    // GIF (GIF87a / GIF89a)
    if (b[0] == 0x47 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x38 &&
        (b[4] == 0x37 || b[4] == 0x39) &&
        b[5] == 0x61) {
      return true;
    }
    // BMP
    if (b[0] == 0x42 && b[1] == 0x4D) {
      return true;
    }
    return false;
  }

  // ---- 桌面端拖图进画布：自动解析 PNG 元数据复刻或载入为底图 ----
  Future<void> _onCanvasDrop(DropDoneDetails detail) async {
    if (detail.files.isEmpty) return;
    try {
      final file = detail.files.first;
      final fileName = file.name.isNotEmpty ? file.name : file.path;
      final dotIdx = fileName.lastIndexOf('.');
      final ext = dotIdx >= 0 ? fileName.substring(dotIdx).toLowerCase() : '';
      const allowedExts = {'.png', '.jpg', '.jpeg', '.webp', '.bmp', '.gif'};
      if (!allowedExts.contains(ext)) {
        _snack('仅支持拖入图片文件（PNG / JPG / WebP / BMP / GIF）');
        return;
      }

      const maxBytes = 25 * 1024 * 1024;
      final len = await file.length();
      if (!mounted) return;
      if (len <= 0) {
        _snack('拖入的图片文件为空');
        return;
      }
      if (len > maxBytes) {
        _snack('图片体积超过 25MB，已拒绝读取以防内存溢出');
        return;
      }

      final bytes = await file.readAsBytes();
      if (!mounted || bytes.isEmpty) return;
      if (!_isValidImageMagic(bytes)) {
        _snack('文件不是有效的图片格式（魔数头校验失败）');
        return;
      }
      final rawMeta = readImageText(bytes);
      final meta = buildMetaView(rawMeta);

      if (meta.prompt.isNotEmpty) {
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              '发现图片元数据${meta.source.isNotEmpty ? "（${meta.source}）" : ""}',
              style: const TextStyle(fontSize: 15.5),
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('正面提示词',
                        style: TextStyle(
                            fontSize: 11.5,
                            color: Cat.muted,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        meta.prompt,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (meta.negative.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('负面提示词',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: Cat.muted,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          meta.negative,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                    if (meta.basics.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: meta.basics.entries
                            .take(8)
                            .map((e) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text('${e.key}: ${e.value}',
                                      style: const TextStyle(fontSize: 11)),
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: const Text('取消'),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () => Navigator.pop(ctx, 'i2i'),
                child: const Text('作为图生图底图'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () => Navigator.pop(ctx, 'apply'),
                child: const Text('一键复刻参数'),
              ),
            ],
          ),
        );
        if (!mounted || action == null || action == 'cancel') return;
        if (action == 'i2i') {
          setState(() {
            _initImgBytes = bytes;
            _maskBytes = null;
            _maskStrokes = [];
            _sideTab = 'ref';
          });
          _snack('已载入为图生图底图');
        } else if (action == 'apply') {
          _applyParsedMeta(meta);
        }
      } else {
        final loadI2i = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('未检测到出图元数据', style: TextStyle(fontSize: 15.5)),
            content: const Text('该图片不包含可复刻的提示词元数据，是否将其载入为「图生图」底图？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('载入为底图'),
              ),
            ],
          ),
        );
        if (!mounted || loadI2i != true) return;
        setState(() {
          _initImgBytes = bytes;
          _maskBytes = null;
          _maskStrokes = [];
          _sideTab = 'ref';
        });
        _snack('已载入为图生图底图');
      }
    } catch (e) {
      if (mounted) _snack('读取拖入图片失败：$e');
    }
  }

  void _applyParsedMeta(MetaView meta) {
    final b = meta.basics;
    setState(() {
      if (meta.prompt.isNotEmpty) _promptCtl.text = meta.prompt;
      if (meta.negative.isNotEmpty) {
        _negCtl.text = meta.negative;
        _showNeg = true;
      }
      final sizeStr = b['尺寸'] ?? b['Size'] ?? '';
      if (sizeStr.isNotEmpty) {
        final parts = sizeStr.toLowerCase().replaceAll('×', 'x').split('x');
        if (parts.length == 2) {
          final pw = int.tryParse(parts[0].trim());
          final ph = int.tryParse(parts[1].trim());
          if (pw != null && ph != null && pw >= 64 && ph >= 64) {
            _width = ((pw.clamp(64, 1920) / 64).round() * 64).clamp(64, 1920);
            _height = ((ph.clamp(64, 1920) / 64).round() * 64).clamp(64, 1920);
          }
        }
      }
      final stepsStr = b['步数'] ?? b['Steps'] ?? '';
      final st = int.tryParse(stepsStr);
      if (st != null) _steps = st.clamp(10, _maxSteps);

      final cfgStr = b['CFG'] ?? b['CFG scale'] ?? '';
      final sc = double.tryParse(cfgStr);
      if (sc != null) _scale = sc.clamp(1.0, 12.0);

      final seedStr = b['种子'] ?? b['Seed'] ?? '';
      if (seedStr.isNotEmpty) _seedCtl.text = seedStr;

      final smp = b['采样器'] ?? b['Sampler'] ?? '';
      if (smp.isNotEmpty && _samplers.contains(smp)) _sampler = smp;

      final ns = b['噪声'] ?? '';
      if (ns.isNotEmpty && _noises.contains(ns)) _noise = ns;

      final md = b['模型'] ?? '';
      if (md.isNotEmpty && _models.contains(md)) _model = md;
    });
    _saveDraft();
    Store.setSize(_width, _height);
    Store.setSteps(_steps);
    Store.setScale(_scale);
    Store.setSampler(_sampler);
    Store.setNoise(_noise);
    Store.setModel(_model);
    _snack('已从图片元数据复刻参数');
  }

  Future<void> _saveHero() async {
    final b = _heroBytes;
    if (b == null) return;
    final r = await saveBytesToGallery(
      b,
      prefix: 'xiaomao',
      format: StripFormat.jpg,
      nuclearClean: true,
      category: SaveCategory.gen,
    );
    _snack(r.message);
  }

  void _openFullscreenHero() {
    final b = _heroBytes;
    if (b == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              minScale: 0.6,
              maxScale: 5.0,
              child: Center(child: Image.memory(b, fit: BoxFit.contain)),
            ),
            Positioned(
              top: MediaQuery.paddingOf(ctx).top + 10,
              right: 12,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xAA141722),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openMaskEditor() async {
    final src = _initImgBytes;
    if (src == null) return;
    final res = await Navigator.of(context).push<MaskEditResult>(
      MaterialPageRoute(
        builder: (_) => MaskEditorPage(
          imageBytes: src,
          initialStrokes: _maskStrokes,
          initialInverted: _maskInv,
        ),
      ),
    );
    if (res != null && mounted) {
      setState(() {
        _maskBytes = res.maskBytes;
        _maskStrokes = res.strokes;
        _maskInv = res.inverted;
      });
    }
  }

  Future<void> _matchI2iSize() async {
    final src = _initImgBytes;
    if (src == null) return;
    final sz = await StudioLabEngine.probeSize(src);
    if (sz == null || !mounted) return;
    final s = (sz.width > 1344 || sz.height > 1344)
        ? 1344 / (sz.width > sz.height ? sz.width : sz.height)
        : 1.0;
    final nw = ((sz.width * s / 64).round() * 64).clamp(64, 1920);
    final nh = ((sz.height * s / 64).round() * 64).clamp(64, 1920);
    setState(() {
      _width = nw;
      _height = nh;
    });
    Store.setSize(nw, nh);
    _snack('已匹配底图尺寸：$nw×$nh');
  }

  // ==================== 主界面构建（PC 沉浸三区 / 手机顺滑防挤压流式） ====================
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 960;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!_generating) _doGenerate();
        },
      },
      child: Focus(
        autofocus: false,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // 外层 ShellPage 的 Scaffold 已处理软键盘避让，内层必须关闭，否则会重复扣双倍键盘高度出现大片黑边！
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 动态画作环境光层
              if (_heroBytes != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 0.42,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 72, sigmaY: 72),
                        child: Image.memory(
                          _heroBytes!,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ),
                ),

              // PC 宽屏：左侧常驻毛玻璃工作台 + 右侧大画布 + 底部创作坞
              if (wide)
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        SizedBox(width: 344, child: _buildSidebar(false)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            children: [
                              const NaiQuotaBanner(studio: true),
                              const SizedBox(height: 10),
                              if (_annShow) ...[
                                _buildAnnouncementBanner(),
                                const SizedBox(height: 10),
                              ],
                              Expanded(child: _buildCanvasBox(true)),
                              if (_sessionStrip.length >= 2) ...[
                                const SizedBox(height: 8),
                                _buildFilmstrip(),
                              ],
                              const SizedBox(height: 10),
                              if (_tagSugs.isNotEmpty) _buildSugBar(),
                              _buildPromptDock(true),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                // 手机竖屏：顺滑可滚动工作流，键盘弹出零黑边零挤压，滑动自动收键盘
                SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    10,
                    6,
                    10,
                    (_tagSugs.isNotEmpty ? 96 : 20) +
                        MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const NaiQuotaBanner(studio: true),
                      const SizedBox(height: 8),
                      if (_annShow) ...[
                        _buildAnnouncementBanner(),
                        const SizedBox(height: 8),
                      ],
                      // 手机端自由调节高度画布（无图精巧不占半屏，出图默认 56% 屏高且支持拖拽/点按自由调节）
                      Builder(builder: (ctx) {
                        final screenH = MediaQuery.sizeOf(ctx).height;
                        final maxCanvasH = (screenH * 0.85).clamp(480.0, 960.0);
                        final defaultH = (screenH * 0.56).clamp(340.0, 560.0);
                        final activeH = _canvasHeight > 0
                            ? _canvasHeight.clamp(220.0, maxCanvasH)
                            : defaultH;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: _heroBytes != null ? activeH : 160,
                              child: _buildCanvasBox(false),
                            ),
                            if (_heroBytes != null)
                              _buildCanvasResizeHandle(
                                  activeH, defaultH, maxCanvasH),
                          ],
                        );
                      }),
                      if (_sessionStrip.length >= 2) ...[
                        const SizedBox(height: 8),
                        _buildFilmstrip(),
                      ],
                      const SizedBox(height: 8),
                      _buildPromptDock(false),
                    ],
                  ),
                ),

              // 手机端专属：紧贴软键盘正上方的悬浮毛玻璃 Tag 推荐栏（随时可见、点选不掉键盘）
              if (!wide && _tagSugs.isNotEmpty)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 6 + MediaQuery.paddingOf(context).bottom,
                  child: _buildMobileFloatingSugBar(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnnouncementBanner() {
    return StudioGlass(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          const Icon(Icons.campaign_outlined, size: 16, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _annText,
              style: TextStyle(fontSize: 12, color: Cat.ink, height: 1.45),
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() => _annShow = false);
              if (_annId.isNotEmpty) Store.setAnnDismissedId(_annId);
            },
            iconSize: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(Icons.close_rounded, color: Cat.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildFilmstrip() {
    return StudioGlass(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: SizedBox(
        height: 50,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('本轮胶片',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  Text('${_sessionStrip.length} 张',
                      style: TextStyle(fontSize: 10, color: Cat.muted)),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _sessionStrip.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final active = i == _stripIndex && _heroBytes != null;
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _stripIndex = i;
                        _heroBytes = _sessionStrip[i];
                      });
                    },
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: active
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.18),
                          width: active ? 2 : 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(
                            _sessionStrip[i],
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '#${_sessionStrip.length - i}',
                                style: const TextStyle(
                                    fontSize: 9,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasBox(bool wide) {
    final mShort =
        _model.replaceFirst('nai-diffusion-', 'V').replaceFirst('-full', '');
    final infoTag =
        '$mShort · $_width×$_height · $_steps步${_preset.isNotEmpty ? " · $_preset" : ""}';
    final canCompare = _sessionStrip.length >= 2 && _heroBytes != null;

    Widget box = Container(
      key: _tourCanvasKey,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0x580C0E14),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _dropHover
              ? const Color(0xFF34D399)
              : (_generating
                  ? Colors.white.withValues(alpha: 0.38)
                  : Colors.white.withValues(alpha: 0.11)),
          width: _dropHover ? 2 : 1,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Padding(
              padding: EdgeInsets.all(wide ? 16 : (_heroBytes != null ? 6 : 10)),
              child: _heroBytes == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16)),
                          ),
                          alignment: Alignment.center,
                          child: const Text('猫',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '准备开始创作',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          wide
                              ? '在下方输入画面描述，按 Ctrl + Enter 立即生成${_isDesktop ? " · 支持拖入原图复刻参数" : ""}'
                              : '在下方输入正负面提示词，点「开始生成」出图',
                          style: TextStyle(fontSize: 11.5, color: Cat.muted),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : (_comparePrev && canCompare)
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: BeforeAfterSlider(
                            beforeBytes: _sessionStrip[_prevStripIndex],
                            afterBytes: _heroBytes!,
                            beforeLabel: _stripIndex == _sessionStrip.length - 1
                                ? '下一张'
                                : '上一张',
                            afterLabel: '当前',
                            enableZoom: wide,
                          ),
                        )
                      : GestureDetector(
                          onTap: _openFullscreenHero,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(
                              _heroBytes!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
            ),
          ),

          // 桌面端拖拽悬停提示层
          if (_dropHover)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xBB0B1218),
                    borderRadius: BorderRadius.circular(21),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.file_download_outlined,
                          size: 36, color: Color(0xFF34D399)),
                      const SizedBox(height: 8),
                      const Text(
                        '松开以解析图片元数据复刻 / 载入底图',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 左上角：生成进度胶囊
          if (_generating)
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Align(
                alignment: Alignment.topLeft,
                child: StudioGlass(
                  radius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _statusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 右上角：画作工具条（生成中自动隐藏防手机撞车，窄屏支持横向滚动防溢出）
          if (_heroBytes != null && !_generating)
            Positioned(
              top: 10,
              right: 10,
              left: 10,
              child: Align(
                alignment: Alignment.topRight,
                child: StudioGlass(
                  radius: 999,
                  padding: const EdgeInsets.all(3),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (canCompare)
                          _stageAction(
                            _comparePrev ? '退出对比' : '对比',
                            () => setState(() => _comparePrev = !_comparePrev),
                            active: _comparePrev,
                          ),
                        _stageAction('保存', _saveHero),
                        _stageAction('图生图', () {
                          setState(() {
                            _initImgBytes = _heroBytes;
                            _maskBytes = null;
                            _maskStrokes = [];
                            _sideTab = 'ref';
                          });
                          _snack('已设为图生图底图');
                        }),
                        _stageAction('全屏', _openFullscreenHero),
                        _stageAction(
                            '清空',
                            () => setState(() {
                                  _heroBytes = null;
                                  _comparePrev = false;
                                })),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 左下角：当前参数胶囊
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: StudioGlass(
                radius: 999,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text(
                  infoTag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (_isDesktop) {
      box = DropTarget(
        onDragEntered: (_) {
          if (mounted) setState(() => _dropHover = true);
        },
        onDragExited: (_) {
          if (mounted) setState(() => _dropHover = false);
        },
        onDragDone: (detail) {
          if (mounted) setState(() => _dropHover = false);
          _onCanvasDrop(detail);
        },
        child: box,
      );
    }
    return box;
  }

  /// 手机端画布底部自由调节高度把手（支持直接上下拖动、双击切换大/标准、左右 -/+ 微调）
  Widget _buildCanvasResizeHandle(
      double currentH, double defaultH, double maxH) {
    void applyH(double next, {bool save = true}) {
      final v = next.clamp(220.0, maxH);
      setState(() => _canvasHeight = v);
      if (save) Store.setCanvasHeight(v);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          _canvasStepBtn(Icons.remove_rounded, '缩小画布', () {
            applyH(currentH - 64);
          }),
          const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) {
                setState(() => _draggingCanvas = true);
              },
              onVerticalDragUpdate: (d) {
                final base = _canvasHeight > 0 ? _canvasHeight : currentH;
                applyH(base + d.delta.dy, save: false);
              },
              onVerticalDragEnd: (_) {
                setState(() => _draggingCanvas = false);
                Store.setCanvasHeight(_canvasHeight);
              },
              onVerticalDragCancel: () {
                setState(() => _draggingCanvas = false);
                if (_canvasHeight > 0) Store.setCanvasHeight(_canvasHeight);
              },
              onDoubleTap: () {
                final bigH = (maxH * 0.86).clamp(480.0, maxH);
                final isNearBig = (currentH - bigH).abs() < 40;
                applyH(isNearBig ? defaultH : bigH);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: 30,
                decoration: BoxDecoration(
                  color: _draggingCanvas
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _draggingCanvas
                        ? Colors.white.withValues(alpha: 0.36)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.drag_handle_rounded,
                      size: 16,
                      color: _draggingCanvas
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.62),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _draggingCanvas
                          ? '${currentH.round()} px'
                          : '上下拖动调节画布高度 · 双击放大',
                      style: TextStyle(
                        fontSize: 11,
                        color: _draggingCanvas
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.56),
                        fontWeight:
                            _draggingCanvas ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _canvasStepBtn(Icons.add_rounded, '放大画布', () {
            applyH(currentH + 64);
          }),
        ],
      ),
    );
  }

  Widget _canvasStepBtn(IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.82)),
        ),
      ),
    );
  }

  /// 手机端悬浮在软键盘正上方的双行大胶囊 Tag 推荐条
  Widget _buildMobileFloatingSugBar() {
    final accent =
        _sugForNeg ? const Color(0xFFFB7185) : const Color(0xFF34D399);
    return StudioGlass(
      radius: 16,
      blur: 28,
      color: const Color(0xEE10131D),
      border: Border.all(color: accent.withValues(alpha: 0.42)),
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_sugForNeg ? "负面" : "正面"}联想 · "$_sugToken"（${_tagSugs.length}）',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {
                  FocusScope.of(context).unfocus();
                  setState(() {
                    _tagSugs = [];
                    _sugToken = '';
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '收起键盘',
                    style: TextStyle(fontSize: 10.5, color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => setState(() {
                  _tagSugs = [];
                  _sugToken = '';
                }),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close_rounded, size: 15, color: Cat.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tagSugs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 7),
              itemBuilder: (_, idx) {
                final it = _tagSugs[idx];
                final t = (it['tag'] ?? '').toString();
                final cn = (it['cn'] ?? '').toString();
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _applyTagSug(t),
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.15,
                            ),
                          ),
                          if (cn.isNotEmpty)
                            Text(
                              cn,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Cat.muted,
                                height: 1.15,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSugBar() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: StudioGlass(
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _tagSugs.map((it) {
              final t = (it['tag'] ?? '').toString();
              final cn = (it['cn'] ?? '').toString();
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  onTap: () => _applyTagSug(t),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(t,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white)),
                        if (cn.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Text(cn,
                              style: TextStyle(fontSize: 11, color: Cat.muted)),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  /// 行数自由调节小控件（完整搬回原版 gen_page.dart 的自由调节大小功能！）
  Widget _lineSizeCtl(bool isNeg) {
    final cur = isNeg ? _negLines : _promptLines;
    void change(int delta) {
      final nxt = (cur + delta).clamp(isNeg ? 1 : 2, isNeg ? 10 : 12);
      setState(() {
        if (isNeg) {
          _negLines = nxt;
        } else {
          _promptLines = nxt;
        }
      });
      if (isNeg) {
        Store.setNegLines(nxt);
      } else {
        Store.setPromptLines(nxt);
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _tinyBtn('−', () => change(-1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Text('$cur行',
              style: TextStyle(fontSize: 10.5, color: Cat.muted)),
        ),
        _tinyBtn('+', () => change(1)),
      ],
    );
  }

  Widget _tinyBtn(String txt, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 22,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Text(txt,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.0)),
        ),
      );

  void _smartCleanPrompt() {
    final before = _promptCtl.text;
    final cleaned = PromptTools.smartClean(before);
    if (cleaned == before.trim()) {
      _snack('提示词已经很整洁了');
      return;
    }
    setState(() {
      _promptCtl.text = cleaned;
      _lastSyntaxWarnKey = PromptTools.validateSyntax(cleaned).join('|');
    });
    _saveDraft();
    _snack('已智能整理并去重正面提示词');
  }

  void _insertIntoPrompt(String snippet, {bool asAppend = false}) {
    final s = snippet.trim();
    if (s.isEmpty) return;
    if (_chipMode || asAppend || !_promptCtl.selection.isValid) {
      final cur = _promptCtl.text.trim();
      _promptCtl.text = cur.isEmpty
          ? s
          : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $s';
    } else {
      final text = _promptCtl.text;
      final sel = _promptCtl.selection;
      final start = sel.start.clamp(0, text.length);
      final end = sel.end.clamp(0, text.length);
      final before = text.substring(0, start);
      final after = text.substring(end);
      final needLeadingComma = before.trim().isNotEmpty &&
          !before.trimRight().endsWith(',') &&
          !before.trimRight().endsWith('，');
      final ins = needLeadingComma ? ', $s' : s;
      final next = '$before$ins$after';
      _promptCtl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + ins.length),
      );
    }
    _saveDraft();
    setState(() {
      _lastSyntaxWarnKey =
          PromptTools.validateSyntax(_promptCtl.text).join('|');
    });
  }

  void _appendNegativeDirect(String snippet) {
    final s = snippet.trim();
    if (s.isEmpty) return;
    final cur = _negCtl.text.trim();
    _negCtl.text = cur.isEmpty
        ? s
        : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $s';
    _saveDraft();
    setState(() => _showNeg = true);
  }

  Future<void> _openPromptToolsSheet() async {
    final snippets = Store.promptSnippets;
    final wildcards = Store.customWildcards;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: DraggableScrollableSheet(
          initialChildSize: 0.68,
          minChildSize: 0.42,
          maxChildSize: 0.9,
          builder: (_, scrollCtl) => Padding(
            padding: const EdgeInsets.all(10),
            child: StudioGlass(
              radius: 20,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
                    child: Row(
                      children: [
                        const Icon(Icons.bookmarks_outlined,
                            size: 16, color: Colors.white),
                        const SizedBox(width: 6),
                        const Text(
                          '词包与随机通配符',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          iconSize: 18,
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.close_rounded, color: Cat.muted),
                        ),
                      ],
                    ),
                  ),
                  TabBar(
                    labelColor: Colors.white,
                    unselectedLabelColor: Cat.muted,
                    indicatorColor: Colors.white,
                    tabs: [
                      Tab(text: '常用词包 (${snippets.length})'),
                      Tab(text: '随机通配符 (${wildcards.length})'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        // Tab 1：常用词包
                        snippets.isEmpty
                            ? Center(
                                child: Text('暂无词包',
                                    style: TextStyle(color: Cat.muted)))
                            : ListView.separated(
                                controller: scrollCtl,
                                padding: const EdgeInsets.all(12),
                                itemCount: snippets.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, i) {
                                  final item = snippets[i];
                                  final name = item['name'] ?? '未命名词包';
                                  final pos = (item['prompt'] ?? '').trim();
                                  final neg = (item['negative'] ?? '').trim();
                                  return Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.10),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                name,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                            if (pos.isNotEmpty)
                                              OutlinedButton(
                                                style: OutlinedButton.styleFrom(
                                                  minimumSize:
                                                      const Size(0, 28),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10),
                                                ),
                                                onPressed: () {
                                                  _insertIntoPrompt(pos,
                                                      asAppend: true);
                                                  Navigator.pop(ctx);
                                                  _snack('已追加正面词包：$name');
                                                },
                                                child: const Text('+ 正面',
                                                    style: TextStyle(
                                                        fontSize: 11)),
                                              ),
                                            if (neg.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              OutlinedButton(
                                                style: OutlinedButton.styleFrom(
                                                  minimumSize:
                                                      const Size(0, 28),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10),
                                                ),
                                                onPressed: () {
                                                  _appendNegativeDirect(neg);
                                                  Navigator.pop(ctx);
                                                  _snack('已追加负面词包：$name');
                                                },
                                                child: const Text('+ 负面',
                                                    style: TextStyle(
                                                        fontSize: 11)),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (pos.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            pos,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color: Cat.muted),
                                          ),
                                        ],
                                        if (neg.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            '负面：$neg',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: const Color(0xFFFB7185)
                                                  .withValues(alpha: 0.85),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                        // Tab 2：随机通配符
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF5E99)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFF5E99)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: const Text(
                                '语法提示：支持 {选项A|选项B|选项C} 内联随机分支，也支持下方 __通配符__ 抽卡。每次生图自动展开，不改写原模板。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white,
                                  height: 1.45,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (wildcards.isEmpty)
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text('暂无通配符',
                                      style: TextStyle(color: Cat.muted)),
                                ),
                              )
                            else
                              for (final entry in wildcards.entries) ...[
                                InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    _insertIntoPrompt('__${entry.key}__');
                                    Navigator.pop(ctx);
                                    _snack('已插入通配符 __${entry.key}__');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.10),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFF5E99)
                                                    .withValues(alpha: 0.2),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                '__${entry.key}__',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFFFF8CB8),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '${entry.value.length} 个候选',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Cat.muted),
                                            ),
                                            const Spacer(),
                                            const Text(
                                              '点击插入',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.white70,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          entry.value.join(' | '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 11.5, color: Cat.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _promptToolBtn(String label, VoidCallback onTap,
      {bool active = false, IconData? icon, Key? key}) {
    final fg = active ? const Color(0xFF6EE7B7) : Colors.white.withValues(alpha: 0.9);
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF34D399).withValues(alpha: 0.20)
              : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? const Color(0xFF34D399).withValues(alpha: 0.60)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPromptDock(bool wide) {
    final syntaxWarns = PromptTools.validateSyntax(_promptCtl.text);
    return StudioGlass(
      radius: 20,
      blur: 28,
      color: const Color(0xCC0F1119),
      padding: const EdgeInsets.all(11),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 正面提示词区（绿点 + 芯片/文本切换 + 整理 + 词包 + 行数 + 清空）
          Container(
            key: _tourPromptBoxKey,
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.045),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: const Color(0xFF34D399).withValues(alpha: 0.36)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFF34D399),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          '正面提示词',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _promptToolBtn(
                          _chipMode ? '文本' : '芯片',
                          () => setState(() => _chipMode = !_chipMode),
                          key: _tourChipBtnKey,
                          active: _chipMode,
                          icon: _chipMode
                              ? Icons.notes_rounded
                              : Icons.sell_outlined,
                        ),
                        _promptToolBtn(
                          '整理',
                          _smartCleanPrompt,
                          key: _tourCleanBtnKey,
                          icon: Icons.cleaning_services_outlined,
                        ),
                        if (Store.showPromptSnippets)
                          _promptToolBtn(
                            '词包',
                            _openPromptToolsSheet,
                            icon: Icons.bookmarks_outlined,
                          ),
                        if (!_chipMode) _lineSizeCtl(false),
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _promptCtl.clear();
                              _lastSyntaxWarnKey = '';
                            });
                            _saveDraft();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text('清空',
                                style:
                                    TextStyle(fontSize: 11, color: Cat.muted)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_chipMode)
                  PromptChipEditor(
                    text: _promptCtl.text,
                    showWildcardHint: Store.showPromptSnippets,
                    onChanged: (v) {
                      _promptCtl.text = v;
                      _saveDraft();
                      setState(() {
                        _lastSyntaxWarnKey =
                            PromptTools.validateSyntax(v).join('|');
                      });
                    },
                  )
                else
                  TextField(
                    controller: _promptCtl,
                    focusNode: _promptFocus,
                    onChanged: (_) => _onTextInput(false),
                    minLines: _promptLines,
                    maxLines: _promptLines,
                    style: const TextStyle(
                        fontSize: 14, color: Colors.white, height: 1.5),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: '输入想画的画面描述，支持中英文离线词库实时联想…',
                      hintStyle: TextStyle(color: Cat.muted, fontSize: 13),
                    ),
                  ),
                if (syntaxWarns.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(Icons.warning_amber_rounded,
                              size: 14, color: Color(0xFFFBBF24)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            syntaxWarns.join('；'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFFFDE68A),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 8),

          // 负面提示词区（红点 + 自由调行数大小 + 一键展开收起 + 离线联想）
          Container(
            key: _tourNegBoxKey,
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            decoration: BoxDecoration(
              color: const Color(0xFFF43F5E).withValues(alpha: 0.065),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: const Color(0xFFFB7185).withValues(alpha: 0.36)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _showNeg = !_showNeg),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFB7185),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            '负面提示词',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_showNeg) ...[
                          _promptToolBtn(
                            _negChipMode ? '文本' : '芯片',
                            () => setState(() => _negChipMode = !_negChipMode),
                            active: _negChipMode,
                            icon: _negChipMode
                                ? Icons.notes_rounded
                                : Icons.sell_outlined,
                          ),
                          _promptToolBtn(
                            '整理',
                            () {
                              final cleaned =
                                  PromptTools.smartClean(_negCtl.text);
                              if (cleaned == _negCtl.text) {
                                _snack('负面提示词已很整洁，无需清理');
                                return;
                              }
                              setState(() => _negCtl.text = cleaned);
                              _saveDraft();
                              _snack('已自动去重并整理负面提示词');
                            },
                            icon: Icons.cleaning_services_outlined,
                          ),
                          if (!_negChipMode) _lineSizeCtl(true),
                        ],
                        GestureDetector(
                          onTap: () => setState(() => _showNeg = !_showNeg),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(
                              _showNeg ? '收起 ▴' : '展开 ▾',
                              style: TextStyle(fontSize: 11, color: Cat.muted),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (_showNeg) ...[
                  const SizedBox(height: 6),
                  if (_negChipMode)
                    PromptChipEditor(
                      text: _negCtl.text,
                      maxHeight: 155,
                      showWildcardHint: false,
                      onChanged: (v) {
                        _negCtl.text = v;
                        _saveDraft();
                        setState(() {});
                      },
                    )
                  else
                    TextField(
                      controller: _negCtl,
                      focusNode: _negFocus,
                      onChanged: (_) => _onTextInput(true),
                      minLines: _negLines,
                      maxLines: _negLines,
                      style: const TextStyle(
                          fontSize: 13.5, color: Colors.white, height: 1.45),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: '输入不想出现在画面里的元素（同样支持标签联想）…',
                        hintStyle: TextStyle(color: Cat.muted, fontSize: 12.5),
                      ),
                    ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 9),

          // 快捷参数胶囊条
          SingleChildScrollView(
            key: _tourParamsBarKey,
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (!wide)
                  _dockChip(
                    '参数与画风',
                    true,
                    () => _openSideTab(false, _sideTab),
                    icon: Icons.tune_rounded,
                  ),
                _dockChip(
                  '$_width×$_height',
                  false,
                  () => _openSideTab(wide, 'params'),
                  icon: Icons.aspect_ratio_rounded,
                ),
                _dockChip(
                  _preset.isEmpty ? '画风：无' : '画风：$_preset',
                  _preset.isNotEmpty,
                  () => _openSideTab(wide, 'style'),
                  icon: Icons.palette_outlined,
                ),
                _dockChip(
                  '参考 ${_refs.length}${_initImgBytes != null ? " · 图生图" : ""}',
                  _refs.isNotEmpty || _initImgBytes != null,
                  () => _openSideTab(wide, 'ref'),
                  icon: Icons.collections_outlined,
                ),
                _dockChip(
                  '后期工具箱',
                  false,
                  () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const ToolboxPage(),
                    ));
                  },
                  key: _tourToolboxChipKey,
                  icon: Icons.auto_fix_high_outlined,
                ),
              ],
            ),
          ),

          const SizedBox(height: 9),

          // 连抽倍数（×1 / ×2 / ×4）+ 醒目通栏生成主按钮
          Builder(builder: (_) {
            final ownOrGuest = ownApiMode.value || Store.guestMode;
            final effectiveBatch = ownOrGuest ? 1 : _batchCount;
            return Row(
              children: [
                Container(
                  key: _tourBatchKey,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [1, 2, 4].map((n) {
                      final disabled = ownOrGuest && n > 1;
                      final on = effectiveBatch == n;
                      return GestureDetector(
                        onTap: _generating
                            ? null
                            : () {
                                if (disabled) {
                                  _snack('自带接口模式仅支持单张出图');
                                  return;
                                }
                                setState(() => _batchCount = n);
                              },
                        child: Opacity(
                          opacity: disabled ? 0.35 : 1.0,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 8),
                            decoration: BoxDecoration(
                              color: on ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '×$n',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color:
                                    on ? const Color(0xFF090A0F) : Cat.muted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: KeyedSubtree(
                    key: _tourGenBtnKey,
                    child: (_generating && _batchTotal > 1)
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: const StadiumBorder(),
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _stopBatch,
                            icon: const Icon(Icons.stop_rounded, size: 18),
                            label: Text(
                              '停止连抽 (${_batchDone + 1}/$_batchTotal)',
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w800),
                            ),
                          )
                        : FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: const StadiumBorder(),
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF090A0F),
                            ),
                            onPressed: _generating ? null : _doGenerate,
                            child: Text(
                              _generating
                                  ? '正在绘制中…'
                                  : (effectiveBatch > 1
                                      ? '开始连抽 ×$effectiveBatch'
                                      : '开始生成'),
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w800),
                            ),
                          ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  // ---- 左侧常驻毛玻璃工作台 / 手机端上滑毛玻璃抽屉 ----
  Widget _buildSidebar(bool inSheet, {ScrollController? scrollController}) {
    return StatefulBuilder(
      builder: (ctx, setSideState) {
        void upd(VoidCallback fn) {
          if (!mounted) return;
          setState(fn);
          if (inSheet && ctx.mounted) setSideState(() {});
        }

        return StudioGlass(
          radius: 22,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom:
                        BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                ),
                child: Row(
                  children: [
                    _sideTabBtn(
                        '参数画幅', 'params', () => upd(() => _sideTab = 'params')),
                    _sideTabBtn(
                        '参考·图生图', 'ref', () => upd(() => _sideTab = 'ref')),
                    _sideTabBtn(
                        '画风墙', 'style', () => upd(() => _sideTab = 'style')),
                    if (inSheet)
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        iconSize: 18,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.close_rounded, color: Cat.muted),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _sideTab == 'params'
                        ? _buildParamsTab(upd)
                        : (_sideTab == 'ref'
                            ? _buildRefTab(upd)
                            : _buildStyleTab(upd)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildParamsTab(void Function(VoidCallback) upd) {
    return [
      _secTitle('绘图模型'),
      _glassDrop<String>(
        value: _models.contains(_model)
            ? _model
            : (_models.isNotEmpty ? _models.first : ''),
        items: _models
            .map((m) => DropdownMenuItem(
                  value: m,
                  child: Text(m
                      .replaceFirst('nai-diffusion-', 'NAI V')
                      .replaceFirst('-full', '')),
                ))
            .toList(),
        onChanged: (v) {
          if (v == null) return;
          upd(() => _model = v);
          Store.setModel(v);
        },
      ),
      const SizedBox(height: 14),

      _secTitle('画幅比例', trailing: '$_width×$_height'),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1.15,
        children: _ratios.map((r) {
          final on = _width == r.$2 && _height == r.$3;
          return GestureDetector(
            onTap: () {
              upd(() {
                _width = r.$2;
                _height = r.$3;
              });
              Store.setSize(r.$2, r.$3);
            },
            child: Container(
              decoration: BoxDecoration(
                color: on
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: on
                      ? Colors.white.withValues(alpha: 0.55)
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: r.$4,
                    height: r.$5,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: on ? Colors.white : Cat.muted,
                        width: 1.4,
                      ),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(r.$1,
                      style: TextStyle(
                          fontSize: 10.5,
                          color: on ? Colors.white : Cat.muted)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
              onPressed: () {
                upd(() {
                  final t = _width;
                  _width = _height;
                  _height = t;
                });
                Store.setSize(_width, _height);
              },
              child: const Text('⇄ 宽高互换', style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
              onPressed: () => _showCustomSizeDialog(upd),
              child: const Text('自定义宽高', style: TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),

      _subCard([
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('当前画风', style: TextStyle(fontSize: 12, color: Cat.muted)),
            GestureDetector(
              onTap: () => upd(() => _sideTab = 'style'),
              child: const Text('逛画风墙 →',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white,
                      decoration: TextDecoration.underline)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _glassDrop<String>(
          value: _styles.any((e) => e['name'] == _preset) ? _preset : '',
          items: [
            const DropdownMenuItem(value: '', child: Text('不使用画风预设')),
            ..._styles.map((s) {
              final n = (s['name'] ?? '').toString();
              return DropdownMenuItem(value: n, child: Text(n));
            }),
          ],
          onChanged: (v) {
            upd(() => _preset = v ?? '');
            Store.setPreset(_preset);
          },
        ),
        if (_preset.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _miniSeg('画风前置', _presetMode == 'prepend', () {
                  upd(() => _presetMode = 'prepend');
                  Store.setPresetMode('prepend');
                }),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _miniSeg('画风后置', _presetMode == 'append', () {
                  upd(() => _presetMode = 'append');
                  Store.setPresetMode('append');
                }),
              ),
            ],
          ),
        ],
        if (_userPresets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('个人私有预设', style: TextStyle(fontSize: 12, color: Cat.muted)),
          const SizedBox(height: 6),
          _glassDrop<int>(
            value: _userPresets.any((u) => u['id'] == _userPreset)
                ? _userPreset
                : 0,
            items: [
              const DropdownMenuItem(value: 0, child: Text('不使用个人预设')),
              ..._userPresets.map((u) => DropdownMenuItem(
                    value: (u['id'] as num).toInt(),
                    child: Text((u['name'] ?? '').toString()),
                  )),
            ],
            onChanged: (v) {
              upd(() => _userPreset = v ?? 0);
              Store.setUserPresetId(_userPreset);
            },
          ),
        ],
      ]),
      const SizedBox(height: 12),

      _slider(
        _maxSteps < 40 ? '采样步数（上限 $_maxSteps）' : '采样步数',
        '${_steps.clamp(10, _maxSteps)} 步',
        _steps.clamp(10, _maxSteps).toDouble(),
        10,
        _maxSteps.toDouble(),
        (v) {
          upd(() => _steps = v.round().clamp(10, _maxSteps));
          Store.setSteps(_steps);
        },
      ),
      _slider('提示词相关性', _scale.toStringAsFixed(1), _scale, 1, 12, (v) {
        final nv = (v * 2).round() / 2.0;
        upd(() => _scale = nv);
        Store.setScale(nv);
      }),
      _slider('重缩放强度', _cfg.toStringAsFixed(2), _cfg, 0, 1,
          (v) => upd(() => _cfg = (v * 20).round() / 20.0)),

      _secTitle('采样器 / 噪声调度'),
      Row(
        children: [
          Expanded(
            child: _glassDrop<String>(
              value: _samplers.contains(_sampler) ? _sampler : _samplers.first,
              items: _samplers
                  .map((s) => DropdownMenuItem(
                      value: s,
                      child: Text(s, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                upd(() => _sampler = v);
                Store.setSampler(v);
              },
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _glassDrop<String>(
              value: _noises.contains(_noise) ? _noise : _noises.first,
              items: _noises
                  .map((n) => DropdownMenuItem(
                      value: n,
                      child: Text(n, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                upd(() => _noise = v);
                Store.setNoise(v);
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _seedCtl,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: 13, color: Colors.white),
        decoration: const InputDecoration(
          isDense: true,
          labelText: '随机种子',
          hintText: '留空自动随机',
        ),
      ),
      const SizedBox(height: 12),

      _subCard([
        Text('水印、元数据与流式预览', style: TextStyle(fontSize: 12, color: Cat.muted)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _glassDrop<String>(
                value: _wmPositions.any((e) => e.$1 == _wm) ? _wm : 'br',
                items: _wmPositions
                    .map((e) => DropdownMenuItem(value: e.$1, child: Text(e.$2)))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  upd(() => _wm = v);
                  Store.setWmPos(v);
                },
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _glassDrop<String>(
                value: const ['seal', 'text', 'none', 'mine'].contains(_wmStyle)
                    ? _wmStyle
                    : 'seal',
                items: const [
                  DropdownMenuItem(value: 'seal', child: Text('朱砂方印')),
                  DropdownMenuItem(value: 'text', child: Text('简约文字')),
                  DropdownMenuItem(value: 'none', child: Text('不打水印')),
                  DropdownMenuItem(value: 'mine', child: Text('我的水印')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  upd(() => _wmStyle = v);
                  Store.setWmStyle(v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _glassToggle('实时流式预览', _stream, (v) {
          upd(() => _stream = v);
          Store.setUseStream(v);
        }),
        const SizedBox(height: 6),
        Opacity(
          opacity: _preset.isNotEmpty ? 0.45 : 1,
          child: _glassToggle(
            _preset.isNotEmpty ? '保留元数据（画风强制剥离）' : '保留图片出图元数据',
            _preset.isEmpty && _wmKeepMeta,
            (v) {
              if (_preset.isEmpty) upd(() => _wmKeepMeta = v);
            },
          ),
        ),
      ]),
    ];
  }

  List<Widget> _buildRefTab(void Function(VoidCallback) upd) {
    final isV5 = _isV5Model(_model);
    return [
      _subCard([
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('精确参考图（最多 3 张）',
                style: TextStyle(fontSize: 12, color: Cat.muted)),
            Text('${_refs.length} / 3',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ],
        ),
        const SizedBox(height: 8),
        if (_refs.length < 3)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () async {
              final p = await pickImage(context);
              if (!mounted || p == null) return;
              upd(() {
                _refs.add(_RefItem(
                  bytes: p.bytes,
                  dataUri: 'data:image/png;base64,${base64Encode(p.bytes)}',
                ));
              });
            },
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
            label: const Text('添加参考图', style: TextStyle(fontSize: 12.5)),
          ),
        for (int i = 0; i < _refs.length; i++) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(_refs[i].bytes,
                          width: 48, height: 60, fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          _miniSeg('仅角色', _refs[i].mode == 'character',
                              () => upd(() => _refs[i].mode = 'character')),
                          _miniSeg(
                              '角色+画风',
                              _refs[i].mode == 'character&style',
                              () =>
                                  upd(() => _refs[i].mode = 'character&style')),
                          _miniSeg('仅画风', _refs[i].mode == 'style',
                              () => upd(() => _refs[i].mode = 'style')),
                          if (isV5)
                            _miniSeg('服装(V5)', _refs[i].mode == 'costume',
                                () => upd(() => _refs[i].mode = 'costume')),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => upd(() => _refs.removeAt(i)),
                      icon: Icon(Icons.delete_outline,
                          size: 18, color: Cat.danger),
                    ),
                  ],
                ),
                _slider('参考强度', _refs[i].strength.toStringAsFixed(2),
                    _refs[i].strength, 0.1, 1.0,
                    (v) => upd(() => _refs[i].strength = v)),
                _slider('保真度', _refs[i].fidelity.toStringAsFixed(2),
                    _refs[i].fidelity, 0.0, 1.0,
                    (v) => upd(() => _refs[i].fidelity = v)),
              ],
            ),
          ),
        ],
      ]),
      const SizedBox(height: 12),

      // 图生图与蒙版重绘
      _subCard([
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('图生图 / 蒙版重绘',
                style: TextStyle(fontSize: 12, color: Cat.muted)),
            Text(_initImgBytes != null ? '已载入' : '未启用',
                style: const TextStyle(fontSize: 11.5, color: Colors.white)),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () async {
            final p = await pickImage(context);
            if (!mounted || p == null) return;
            upd(() {
              _initImgBytes = p.bytes;
              _maskBytes = null;
              _maskStrokes = [];
            });
          },
          icon: const Icon(Icons.image_outlined, size: 17),
          label: Text(_initImgBytes == null ? '选择底图' : '更换底图',
              style: const TextStyle(fontSize: 12.5)),
        ),
        if (_initImgBytes != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(
              _initImgBytes!,
              height: 130,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Container(
                height: 130,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '底图解码失败，请更换图片',
                  style: TextStyle(fontSize: 12, color: Cat.danger),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                  onPressed: () async {
                    await _openMaskEditor();
                    upd(() {});
                  },
                  child: Text(_maskBytes != null ? '编辑蒙版(已涂)' : '涂抹蒙版',
                      style: const TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  style:
                      OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                  onPressed: () async {
                    await _matchI2iSize();
                    upd(() {});
                  },
                  child: const Text('匹配尺寸', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          if (_maskBytes != null) ...[
            const SizedBox(height: 6),
            _glassToggle('蒙版外保留原图像素', _i2iAddOrig,
                (v) => upd(() => _i2iAddOrig = v)),
          ],
          _slider('重绘强度', _i2iStrength.toStringAsFixed(2), _i2iStrength, 0.05,
              0.99, (v) => upd(() => _i2iStrength = v)),
          _slider('额外噪声', _i2iNoise.toStringAsFixed(2), _i2iNoise, 0.0, 0.99,
              (v) => upd(() => _i2iNoise = v)),
          TextButton(
            onPressed: () => upd(() {
              _initImgBytes = null;
              _maskBytes = null;
              _maskStrokes = [];
            }),
            child: Text('清除底图', style: TextStyle(color: Cat.danger)),
          ),
        ],
      ]),
      const SizedBox(height: 12),

      // 多角色独立控制
      _subCard([
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('多角色独立控制', style: TextStyle(fontSize: 12, color: Cat.muted)),
            TextButton(
              onPressed: () => upd(() => _chars.add(_CharItem())),
              child: const Text('＋ 添加角色', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        for (int i = 0; i < _chars.length; i++)
          KeyedSubtree(
            key: ObjectKey(_chars[i]),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(color: Colors.white.withValues(alpha: 0.1)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '角色 #${i + 1}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        final removed = _chars[i];
                        upd(() => _chars.removeAt(i));
                        WidgetsBinding.instance
                            .addPostFrameCallback((_) => removed.dispose());
                      },
                      child: Text('移除',
                          style: TextStyle(fontSize: 11.5, color: Cat.danger)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                CharPositionGrid(
                  x: _chars[i].x,
                  y: _chars[i].y,
                  autoPos: _chars[i].autoPos,
                  onChanged: (nx, ny, na) => upd(() {
                    _chars[i].x = nx;
                    _chars[i].y = ny;
                    _chars[i].autoPos = na;
                  }),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    _charInteractChip('+ 主动 source#', () {
                      _appendCharPrefix(_chars[i], 'source#', upd);
                    }),
                    _charInteractChip('+ 被动 target#', () {
                      _appendCharPrefix(_chars[i], 'target#', upd);
                    }),
                    _charInteractChip('+ 互相 mutual#', () {
                      _appendCharPrefix(_chars[i], 'mutual#', upd);
                    }),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _chars[i].promptCtl,
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                  decoration: const InputDecoration(
                      isDense: true, hintText: '输入该角色正面特征词'),
                  onChanged: (v) => _chars[i].prompt = v,
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _chars[i].ucCtl,
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                  decoration: const InputDecoration(
                      isDense: true, hintText: '输入该角色负面词（可选）'),
                  onChanged: (v) => _chars[i].uc = v,
                ),
              ],
            ),
          ),
      ]),
    ];
  }

  List<Widget> _buildStyleTab(void Function(VoidCallback) upd) {
    final kw = _styleSearchCtl.text.trim().toLowerCase();
    final filtered = _styles
        .where((s) =>
            kw.isEmpty ||
            (s['name'] ?? '').toString().toLowerCase().contains(kw))
        .toList();
    return [
      TextField(
        controller: _styleSearchCtl,
        style: const TextStyle(fontSize: 13, color: Colors.white),
        decoration: const InputDecoration(
          isDense: true,
          hintText: '搜索画风编号或名称…',
          prefixIcon: Icon(Icons.search_rounded, size: 18),
        ),
        onChanged: (_) => upd(() {}),
      ),
      const SizedBox(height: 10),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.25,
        ),
        itemCount: filtered.length + 1,
        itemBuilder: (_, idx) {
          if (idx == 0) {
            final on = _preset.isEmpty;
            return GestureDetector(
              onTap: () {
                upd(() => _preset = '');
                Store.setPreset('');
              },
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: on ? 0.16 : 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        on ? Colors.white : Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Text('不使用画风',
                    style: TextStyle(
                        fontSize: 12,
                        color: on ? Colors.white : Cat.muted,
                        fontWeight: FontWeight.w600)),
              ),
            );
          }
          final it = filtered[idx - 1];
          final name = (it['name'] ?? '').toString();
          final on = _preset == name;
          return GestureDetector(
            onTap: () {
              upd(() => _preset = name);
              Store.setPreset(name);
              _snack('已选画风：$name');
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color:
                      on ? Colors.white : Colors.white.withValues(alpha: 0.12),
                  width: on ? 1.8 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 14, 8, 5),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xDE06080E)],
                        ),
                      ),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ];
  }

  void _openSideTab(bool wide, String tab) {
    setState(() => _sideTab = tab);
    if (!wide) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: DraggableScrollableSheet(
            initialChildSize: 0.86,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            builder: (_, sc) => Padding(
              padding: const EdgeInsets.all(10),
              child: _buildSidebar(true, scrollController: sc),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showCustomSizeDialog(void Function(VoidCallback) upd) async {
    final wCtl = TextEditingController(text: '$_width');
    final hCtl = TextEditingController(text: '$_height');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义画布尺寸', style: TextStyle(fontSize: 15.5)),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                controller: wCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '宽（64倍数）'),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('×'),
            ),
            Expanded(
              child: TextField(
                controller: hCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '高（64倍数）'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(76, 38)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      final nw = (((int.tryParse(wCtl.text.trim()) ?? _width) / 64).round() * 64)
          .clamp(64, 1920);
      final nh =
          (((int.tryParse(hCtl.text.trim()) ?? _height) / 64).round() * 64)
              .clamp(64, 1920);
      upd(() {
        _width = nw;
        _height = nh;
      });
      Store.setSize(nw, nh);
    }
    wCtl.dispose();
    hCtl.dispose();
  }

  // ---- 小组件 ----
  Widget _sideTabBtn(String label, String key, VoidCallback onTap) {
    final on = _sideTab == key;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color:
                on ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? Colors.white : Cat.muted,
            ),
          ),
        ),
      ),
    );
  }

  void _appendCharPrefix(
    _CharItem item,
    String prefix,
    void Function(VoidCallback) upd,
  ) {
    final cur = item.promptCtl.text.trim();
    final next = cur.isEmpty
        ? prefix
        : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $prefix';
    upd(() {
      item.prompt = next;
      item.promptCtl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  Widget _charInteractChip(String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFFF5A623).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: const Color(0xFFF5A623).withValues(alpha: 0.42),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFFCD34D),
            ),
          ),
        ),
      );

  Widget _stageAction(String label, VoidCallback onTap,
          {bool active = false}) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: active
              ? BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                )
              : null,
          child: Text(label,
              style: const TextStyle(
                  fontSize: 11.5,
                  color: Colors.white,
                  fontWeight: FontWeight.w600)),
        ),
      );

  Widget _dockChip(String label, bool on, VoidCallback onTap,
      {IconData? icon, Key? key}) =>
      Padding(
        padding: const EdgeInsets.only(right: 6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            key: key,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: on
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: on
                    ? Colors.white.withValues(alpha: 0.38)
                    : Colors.white.withValues(alpha: 0.10),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 13.5,
                    color: on ? Colors.white : Cat.muted,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: on ? Colors.white : Cat.muted,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _secTitle(String t, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(t, style: TextStyle(fontSize: 11.5, color: Cat.muted)),
            if (trailing != null)
              Text(trailing,
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
          ],
        ),
      );

  Widget _subCard(List<Widget> children) => Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _miniSeg(String label, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
                color: on
                    ? Colors.transparent
                    : Colors.white.withValues(alpha: 0.1)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? const Color(0xFF090A0F) : Cat.muted,
            ),
          ),
        ),
      );

  Widget _slider(String label, String valText, double val, double min,
          double max, ValueChanged<double> onChanged) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(fontSize: 11.5, color: Cat.muted)),
              Text(valText,
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ],
          ),
          Slider(
            value: val.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ],
      );

  Widget _glassDrop<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final safeValue = items.any((it) => it.value == value)
        ? value
        : (items.isNotEmpty ? items.first.value : null);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: safeValue,
          isExpanded: true,
          dropdownColor: const Color(0xF0141722),
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          icon: Icon(Icons.keyboard_arrow_down_rounded,
              size: 18, color: Cat.muted),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _glassToggle(
          String label, bool value, ValueChanged<bool> onChanged) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.white)),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      );
}
