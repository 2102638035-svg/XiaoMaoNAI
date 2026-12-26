import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../local_gallery_io.dart';
import '../nai_client.dart';
import '../store.dart';
import '../own_gen.dart';
import '../pick_image.dart';
import '../theme.dart';
import '../bus.dart';
import '../desktop_utils.dart';
import '../save.dart';
import '../tagdict.dart';
import '../tagdict_ui.dart';
import '../utils/prompt_tools.dart';
import '../widgets/nai_quota_banner.dart';
import 'mask_editor_page.dart';
import 'toolbox_page.dart';

class GenPage extends StatefulWidget {
  const GenPage({super.key});

  @override
  State<GenPage> createState() => _GenPageState();
}

class _GenPageState extends State<GenPage> with WidgetsBindingObserver {
  final _promptCtl = TextEditingController();
  final _negCtl = TextEditingController();

  int _w = 832;
  int _h = 1216;
  int _steps = 28;
  double _scale = 6;
  String _sampler = 'k_euler';
  String _model = '';

  List<String> _models = [];
  List<String> _samplers = [];
  List<String> _noises = [];
  List<String> _sitePresets = [];
  List<Map<String, dynamic>> _userPresets = [];
  String _preset = '';
  int _userPresetId = 0;
  String _presetMode = 'prepend';

  final _seedCtl = TextEditingController();
  String _noise = 'native';
  String _wmPos = 'br';
  String _wmStyle = 'seal';

  /// 角色位置控制（NovelAI v4/v5 的 char_captions）
  final List<_CharSlot> _chars = <_CharSlot>[];

  /// 精确参考图（NovelAI V5 / V4.5 Precise Reference，最多 3 张）
  final List<_RefSlot> _refs = <_RefSlot>[];

  // ---- 标签即时补全 ----
  final List<_TagSug> _sug = <_TagSug>[];
  Timer? _sugTimer;
  int _sugSeq = 0;
  bool _sugForNegative = false;
  bool _sugBusy = false;

  // ---- 界面偏好 ----
  int _promptLines = 4;
  int _negLines = 2;
  bool _secParams = false;

  static const _wmPositions = <List<String>>[
    ['tl', '左上'],
    ['tc', '中上'],
    ['tr', '右上'],
    ['ml', '左中'],
    ['mr', '右中'],
    ['bl', '左下'],
    ['bc', '中下'],
    ['br', '右下'],
  ];

  bool _busy = false;
  String _status = '';
  String? _previewUrl;
  Uint8List? _previewBytes;
  String? _resultUrl;
  String? _error;

  // 图生图 / 蒙版局部重绘状态（2026-12-09）
  Uint8List? _initBytes;
  int _initW = 0;
  int _initH = 0;
  Uint8List? _maskBytes;
  List<MaskStroke> _maskStrokes = const [];
  bool _maskInverted = false;
  double _i2iStrength = 0.70;
  double _i2iNoise = 0.00;
  bool _i2iAddOrig = true;
  bool _secI2i = false;

  String _annText = '';
  bool _annShow = false;

  Timer? _timer;

  static const _sizes = <List<int>>[
    [832, 1216],
    [1216, 832],
    [1024, 1024],
    [768, 1024],
    [512, 768],
  ];

  @override
  void initState() {
    super.initState();
    _w = Store.width;
    _h = Store.height;
    _steps = Store.steps;
    _sampler = Store.sampler;
    _model = Store.model;
    _noise = Store.noise;
    _wmPos = Store.wmPos;
    _wmStyle = Store.wmStyle;
    _preset = Store.preset;
    _userPresetId = Store.userPresetId;
    _presetMode = Store.presetMode;
    _promptCtl.text = Store.prompt;
    _negCtl.text = Store.negative;
    _scale = Store.scale;
    WidgetsBinding.instance.addObserver(this);
    _promptLines = Store.promptLines;
    _negLines = Store.negLines;
    _secParams = DesktopUtils.isDesktop ? true : Store.paramsOpen;
    _loadOptions();
    pendingPrompt.addListener(_applyPending);
    pendingPreset.addListener(_applyPendingPreset);
    pendingParams.addListener(_applyPendingParams);
    appendToPrompt.addListener(_applyCombo);
    appendToNegative.addListener(_applyNegativeCombo);
    pendingInitImage.addListener(_applyPendingInitImage);
    userPresetRev.addListener(_loadUserPresets);
    ownApiMode.addListener(_onOwnApiChanged);
    _loadAnnouncement();
  }

  Future<void> _applyPendingInitImage() async {
    final b = pendingInitImage.value;
    if (b == null || b.isEmpty) return;
    pendingInitImage.value = null;
    await _setInitImageBytes(b, toast: '已载入为图生图底图，可直接开画或涂抹蒙版');
  }

  Future<void> _setInitImageBytes(Uint8List bytes, {String? toast}) async {
    int iw = 0;
    int ih = 0;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      iw = frame.image.width;
      ih = frame.image.height;
      frame.image.dispose();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _initBytes = bytes;
      _initW = iw;
      _initH = ih;
      _maskBytes = null;
      _maskStrokes = const [];
      _maskInverted = false;
      _secI2i = true;
    });
    if (toast != null) _snack(toast);
  }

  Future<void> _pickInitImage() async {
    final picked = await pickImage(context, allowServer: !ownApiMode.value);
    if (picked == null || !mounted) return;
    await _setInitImageBytes(picked.bytes, toast: '已载入底图：${picked.name}');
  }

  void _matchInitImageSize() {
    if (_initW <= 0 || _initH <= 0) return;
    // 等比缩放到总像素不超过 1024*1024 左右，且宽高对齐到 64 倍数
    var w = _initW.toDouble();
    var h = _initH.toDouble();
    final maxSide = w > h ? w : h;
    if (maxSide > 1216) {
      final scale = 1216.0 / maxSide;
      w *= scale;
      h *= scale;
    }
    int align64(double v) => ((v / 64).round() * 64).clamp(512, 1216);
    setState(() {
      _w = align64(w);
      _h = align64(h);
    });
    _persistPrefs();
    _snack('已按底图比例设为 $_w×$_h');
  }

  Future<void> _openMaskEditor() async {
    final b = _initBytes;
    if (b == null) return;
    final res = await Navigator.of(context).push<MaskEditResult>(
      MaterialPageRoute<MaskEditResult>(
        builder: (_) => MaskEditorPage(
          imageBytes: b,
          initialStrokes: _maskStrokes,
          initialInverted: _maskInverted,
        ),
      ),
    );
    if (res == null || !mounted) return;
    setState(() {
      _maskBytes = res.maskBytes;
      _maskStrokes = res.strokes;
      _maskInverted = res.inverted;
    });
    _snack(res.hasMask ? '已应用局部重绘蒙版' : '已清除蒙版（切回整图图生图）');
  }

  void _clearInitImage() {
    setState(() {
      _initBytes = null;
      _initW = 0;
      _initH = 0;
      _maskBytes = null;
      _maskStrokes = const [];
      _maskInverted = false;
    });
  }

  Future<void> _saveCurrentResult() async {
    final u = _resultUrl;
    if (u == null || u.isEmpty) return;
    final r = await saveToGallery(u, preset: _preset, category: SaveCategory.gen);
    if (!mounted) return;
    if (r.ok && DesktopUtils.isDesktop && r.savedPath != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(r.message),
          action: SnackBarAction(
            label: '打开位置',
            onPressed: () => DesktopUtils.revealFile(r.savedPath!),
          ),
        ));
    } else {
      _snack(r.message);
    }
  }

  Future<void> _pickDesktopSaveDir() async {
    final cur = await currentDesktopSavePath();
    final chosen = await DesktopUtils.pickFolder(initialDir: cur);
    if (chosen == null || chosen.isEmpty) return;
    await Store.setSaveDir(chosen);
    if (mounted) {
      setState(() {});
      _snack('图片保存目录已改为：$chosen');
    }
  }

  Future<void> _sendResultToImg2Img() async {
    final u = _resultUrl;
    if (u == null || u.isEmpty) return;
    try {
      final bytes = await File(u).readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      await _setInitImageBytes(bytes, toast: '已将当前成图载入为图生图底图');
    } catch (_) {
      _snack('图片读取失败');
    }
  }

  void _onOwnApiChanged() {
    if (!mounted) return;
    if (ownApiMode.value) {
      _sugTimer?.cancel();
      _sug.clear();
      _sugBusy = false;
    }
    setState(() {});
  }

  /// 从「组合库」把一段词追加到提示词后面
  void _applyCombo() {
    final s = appendToPrompt.value;
    if (s.isEmpty) return;
    appendToPrompt.value = '';
    if (!mounted) return;
    final cur = _promptCtl.text.trimRight();
    final tail = cur.isEmpty ? '' : (cur.endsWith(',') ? ' ' : ', ');
    _promptCtl.text = cur + tail + s.trim();
    _promptCtl.selection =
        TextSelection.collapsed(offset: _promptCtl.text.length);
    _onPromptInput(false);
    _snack('已填入组合词');
  }

  /// 从「词典/词包」把一段词追加到负面提示词后面
  void _applyNegativeCombo() {
    final s = appendToNegative.value.trim();
    if (s.isEmpty) return;
    appendToNegative.value = '';
    if (!mounted) return;
    final cur = _negCtl.text.trim();
    _negCtl.text = cur.isEmpty
        ? s
        : '${cur.replaceAll(RegExp(r'[,，\s]+$'), '')}, $s';
    _negCtl.selection =
        TextSelection.collapsed(offset: _negCtl.text.length);
    _saveText();
    setState(() {});
    _snack('已追加到负面提示词');
  }

  /// 从「解析元数据 / 图库 / 历史」套用参数
  void _applyPendingParams() {
    final m = pendingParams.value;
    if (m.isEmpty) return;
    pendingParams.value = const <String, dynamic>{};
    if (!mounted) return;
    setState(() {
      if (m['prompt'] != null) {
        final p = m['prompt'].toString();
        _promptCtl.text = p;
        _promptCtl.selection = TextSelection.collapsed(offset: p.length);
      }
      if (m['negative'] != null) _negCtl.text = m['negative'].toString();
      if (m['steps'] is num) _steps = (m['steps'] as num).toInt().clamp(1, 28);
      if (m['scale'] is num) {
        _scale = (m['scale'] as num).toDouble().clamp(1.0, 10.0);
      }
      if (m['seed'] != null) _seedCtl.text = m['seed'].toString();
      if (m['width'] is num) _w = (m['width'] as num).toInt();
      if (m['height'] is num) _h = (m['height'] as num).toInt();
      if ((m['width'] == null || m['height'] == null) && m['size'] != null) {
        final sp = m['size'].toString().toLowerCase().split('x');
        if (sp.length == 2) {
          final pw = int.tryParse(sp[0].trim());
          final ph = int.tryParse(sp[1].trim());
          if (pw != null && ph != null && pw > 0 && ph > 0) {
            _w = pw;
            _h = ph;
          }
        }
      }
      if (m['sampler'] != null && m['sampler'].toString().isNotEmpty) {
        _sampler = m['sampler'].toString();
      }
      if (m['model'] != null && m['model'].toString().isNotEmpty) {
        _model = m['model'].toString();
      }
      if (m['noise_schedule'] != null &&
          m['noise_schedule'].toString().isNotEmpty) {
        _noise = m['noise_schedule'].toString();
      }
      if (m['preset'] != null) {
        _preset = m['preset'].toString();
      }
      if (m['user_preset'] is num) {
        _userPresetId = (m['user_preset'] as num).toInt();
      }
      final pm = (m['preset_mode'] ?? m['user_preset_mode'] ?? '').toString();
      if (pm == 'append' || pm == 'prepend') {
        _presetMode = pm;
      }
      _error = null;
    });
    _persistPrefs();
    _saveText();
    _snack((m['_toast'] ?? '已导入提示词与生图参数').toString());
  }

  void _applyPendingPreset() {
    final v = pendingPreset.value;
    if (v.isEmpty) return;
    _preset = v;
    Store.setPreset(v);
    pendingPreset.value = '';
    if (mounted) {
      setState(() {});
      _snack('已选画风：$v');
    }
  }

  Future<void> _loadAnnouncement() async {}

  Future<void> _dismissAnnouncement() async {
    setState(() => _annShow = false);
  }

  void _applyPending() {
    final v = pendingPrompt.value;
    if (v.isEmpty) return;
    _promptCtl.text = v;
    _promptCtl.selection = TextSelection.collapsed(offset: v.length);
    pendingPrompt.value = '';
    if (mounted) {
      setState(() {
        _error = null;
      });
      _snack('已从历史填好，直接开画吧');
    }
  }

  @override
  void dispose() {
    pendingPrompt.removeListener(_applyPending);
    pendingPreset.removeListener(_applyPendingPreset);
    pendingParams.removeListener(_applyPendingParams);
    appendToPrompt.removeListener(_applyCombo);
    appendToNegative.removeListener(_applyNegativeCombo);
    pendingInitImage.removeListener(_applyPendingInitImage);
    WidgetsBinding.instance.removeObserver(this);
    _persistPrefs();
    _saveText();
    _sugTimer?.cancel();
    _textTimer?.cancel();
    _timer?.cancel();
    _seedCtl.dispose();
    for (final c in _chars) {
      c.dispose();
    }
    _promptCtl.dispose();
    _negCtl.dispose();
    userPresetRev.removeListener(_loadUserPresets);
    ownApiMode.removeListener(_onOwnApiChanged);
    super.dispose();
  }

  Future<void> _loadOptions() async {
    if (mounted) {
      setState(() {
        _models = List<String>.from(NaiClient.models);
        _samplers = List<String>.from(NaiClient.samplers);
        _sitePresets = const [];
        _noises = List<String>.from(NaiClient.noiseSchedulers);
        if (_model.isEmpty || !_models.contains(_model)) _model = _models.first;
        if (!_samplers.contains(_sampler)) _sampler = _samplers.first;
        if (!_noises.contains(_noise)) _noise = _noises.first;
      });
    }
    await _loadUserPresets();
  }

  Future<void> _loadUserPresets() async {
    final list = Store.localPresets;
    if (!mounted) return;
    final validIds = list
        .map((e) => (e['id'] as num?)?.toInt() ?? 0)
        .where((id) => id > 0)
        .toSet();
    setState(() {
      _userPresets = list;
      if (_userPresetId > 0 && !validIds.contains(_userPresetId)) {
        _userPresetId = 0;
        Store.setUserPresetId(0);
      }
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切后台 / 关闭时把当前设置落盘，避免"每次打开都要重设"
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _persistPrefs();
      _saveText();
    }
  }

  void _persistPrefs() {
    Store.setSize(_w, _h);
    Store.setSteps(_steps);
    Store.setSampler(_sampler);
    Store.setModel(_model);
    Store.setNoise(_noise);
    Store.setWmPos(_wmPos);
    Store.setWmStyle(_wmStyle);
    Store.setPreset(_preset);
    Store.setUserPresetId(_userPresetId);
    Store.setPresetMode(_presetMode);
    Store.setScale(_scale);
  }

  void _saveText() {
    Store.setPrompt(_promptCtl.text);
    Store.setNegative(_negCtl.text);
  }

  Timer? _textTimer;

  // ================= 标签即时补全 =================

  /// 取光标所在的「逗号片段」
  _TokenSpan? _tokenAt(TextEditingController c) {
    final v = c.text;
    if (v.isEmpty) return null;
    final sel = c.selection;
    final caret = (sel.isValid && sel.start >= 0 && sel.start <= v.length)
        ? sel.start
        : v.length;
    var start = caret == 0 ? -1 : v.lastIndexOf(',', caret - 1);
    start = start < 0 ? 0 : start + 1;
    var end = v.indexOf(',', caret);
    end = end < 0 ? v.length : end;
    if (end <= start) return null;
    final raw = v.substring(start, end);
    final text = raw.trim();
    if (text.isEmpty) return null;
    final lead = raw.indexOf(text);
    final off = lead < 0 ? 0 : lead;
    return _TokenSpan(start + off, start + off + text.length, text);
  }

  void _onPromptInput(bool negative) {
    _sugTimer?.cancel();
    _textTimer?.cancel();
    _sugForNegative = negative;
    _textTimer = Timer(const Duration(milliseconds: 500), _saveText);
    if (Store.ownApiOn && !TagDictService.isLocalReady) {
      if (_sug.isNotEmpty || _sugBusy) {
        setState(() {
          _sug.clear();
          _sugBusy = false;
        });
      }
      return;
    }
    _sugTimer = Timer(const Duration(milliseconds: 150), () {
      _querySuggest(negative);
    });
  }

  Future<void> _querySuggest(bool negative) async {
    if (Store.ownApiOn && !TagDictService.isLocalReady) {
      if (mounted && (_sug.isNotEmpty || _sugBusy)) {
        setState(() {
          _sug.clear();
          _sugBusy = false;
        });
      }
      return;
    }
    final c = negative ? _negCtl : _promptCtl;
    final t = _tokenAt(c);
    if (t == null) {
      if (mounted) {
        setState(() {
          _sug.clear();
          _sugBusy = false;
        });
      }
      return;
    }
    final seq = ++_sugSeq;
    setState(() => _sugBusy = true);
    try {
      final raw = await TagDictService.suggest(
        t.text,
        limit: 12,
        allowRemoteFallback: !Store.ownApiOn,
      );
      if (!mounted || seq != _sugSeq) return;
      final out = <_TagSug>[];
      for (final it in raw) {
        final tag = (it['tag'] ?? '').toString().trim();
        if (tag.isEmpty) continue;
        if (tag.toLowerCase() == t.text.toLowerCase()) continue;
        out.add(_TagSug(tag, (it['cn'] ?? '').toString()));
      }
      setState(() {
        _sug
          ..clear()
          ..addAll(out);
        _sugBusy = false;
      });
    } catch (_) {
      if (mounted) setState(() => _sugBusy = false);
    }
  }

  void _applySug(_TagSug s) {
    final c = _sugForNegative ? _negCtl : _promptCtl;
    final t = _tokenAt(c);
    if (t == null) return;
    final v = c.text;
    final ins = '${s.tag}, ';
    final nv = v.substring(0, t.start) + ins + v.substring(t.end);
    c.value = TextEditingValue(
      text: nv,
      selection: TextSelection.collapsed(offset: t.start + ins.length),
    );
    _sugSeq++;
    setState(() => _sug.clear());
  }

  Widget _sugBar() {
    if (Store.ownApiOn && !TagDictService.isLocalReady) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<TagDictState>(
      valueListenable: TagDictService.state,
      builder: (_, td, _) {
        final showDlBar = !td.hasLocalDb &&
            !td.silentUpdate &&
            (td.phase == TagDictPhase.downloading ||
                td.phase == TagDictPhase.verifying ||
                td.phase == TagDictPhase.waitingWifi ||
                td.phase == TagDictPhase.paused);
        if (_sugBusy && _sug.isEmpty && !showDlBar) {
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('查词库…',
                style: TextStyle(fontSize: 11, color: Cat.muted)),
          );
        }
        if (_sug.isEmpty && !showDlBar) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_sug.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _sug.map((s) {
                    return GestureDetector(
                      onTap: () => _applySug(s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: Cat.blushSoft,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(s.tag,
                                style: TextStyle(
                                    fontSize: 11.5, color: Cat.roseDeep)),
                            if (s.cn.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              Text(s.cn,
                                  style: TextStyle(
                                      fontSize: 10.5, color: Cat.muted)),
                            ],
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            if (showDlBar)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Cat.creamDeep,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              td.phase == TagDictPhase.verifying
                                  ? '正在校验离线词库…（期间自动使用在线联想）'
                                  : td.phase == TagDictPhase.waitingWifi
                                      ? '离线词库等待 WiFi 自动下载（当前为移动网络，期间在线联想）'
                                      : td.phase == TagDictPhase.paused
                                          ? '离线词库已暂停 ${(td.progress * 100).toStringAsFixed(0)}%（支持断点续传）'
                                          : '下载离线词库 ${(td.progress * 100).toStringAsFixed(0)}% · '
                                              '${TagDictService.formatBytes(td.downloadedBytes)}/${TagDictService.formatBytes(td.totalBytes)}'
                                              '${td.speedBytesPerSec > 0 ? ' · ${TagDictService.formatBytes(td.speedBytesPerSec.round())}/s' : ''}',
                              style: TextStyle(
                                  fontSize: 10.5, color: Cat.muted),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (td.phase == TagDictPhase.downloading)
                            GestureDetector(
                              onTap: TagDictService.pause,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Text('暂停',
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        color: Cat.roseDeep,
                                        fontWeight: FontWeight.w600)),
                              ),
                            )
                          else if (td.phase == TagDictPhase.waitingWifi ||
                              td.phase == TagDictPhase.paused)
                            GestureDetector(
                              onTap: () {
                                confirmAndDownloadTagDict(
                                  context,
                                  isResume: td.downloadedBytes > 0,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Text(
                                    td.phase == TagDictPhase.waitingWifi
                                        ? '用流量下'
                                        : '继续',
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        color: Cat.roseDeep,
                                        fontWeight: FontWeight.w600)),
                              ),
                            ),
                        ],
                      ),
                      if (td.phase == TagDictPhase.downloading ||
                          td.phase == TagDictPhase.verifying ||
                          (td.phase == TagDictPhase.paused &&
                              td.totalBytes > 0)) ...[
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: td.phase == TagDictPhase.verifying
                                ? null
                                : td.progress,
                            minHeight: 3,
                            backgroundColor: Cat.line,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Cat.rose),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 输入框高度调节（− 行数 +）
  Widget _lineCtl(bool negative) {
    final cur = negative ? _negLines : _promptLines;
    final lo = negative ? 1 : 2;
    final hi = negative ? 8 : 14;
    void set(int v) {
      setState(() {
        if (negative) {
          _negLines = v;
          Store.setNegLines(v);
        } else {
          _promptLines = v;
          Store.setPromptLines(v);
        }
      });
    }

    Widget btn(IconData icon, VoidCallback? onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(icon,
                size: 17, color: onTap == null ? Cat.line : Cat.muted),
          ),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(Icons.remove_circle_outline_rounded,
            cur <= lo ? null : () => set(cur - 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child:
              Text('$cur', style: TextStyle(fontSize: 11.5, color: Cat.muted)),
        ),
        btn(Icons.add_circle_outline_rounded,
            cur >= hi ? null : () => set(cur + 1)),
      ],
    );
  }

  /// 参数区折叠头（除了提示词之外的设置都收在这里）
  Widget _sectionHeader() {
    final parts = <String>[
      '$_w×$_h',
      '$_steps 步',
      'CFG ${_scale.toStringAsFixed(1)}',
    ];
    if (!ownApiMode.value) {
      if (_preset.isNotEmpty) parts.add('画风:$_preset');
      if (_userPresetId > 0) {
        final hit = _userPresets.cast<Map<String, dynamic>?>().firstWhere(
              (p) => (p?['id'] as num?)?.toInt() == _userPresetId,
              orElse: () => null,
            );
        if (hit != null) {
          parts.add('预设:${(hit['name'] ?? '').toString()}');
        }
      }
      if ((_preset.isNotEmpty || _userPresetId > 0) &&
          _presetMode == 'append') {
        parts.add('预设后置');
      }
      if (_refs.isNotEmpty && _supportsPreciseRef) {
        parts.add('参考×${_refs.length}');
      }
    }
    final summary = parts.join(' · ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() => _secParams = !_secParams);
          Store.setParamsOpen(_secParams);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Cat.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Cat.line),
          ),
          child: Row(
            children: [
              Icon(
                _secParams
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_right_rounded,
                size: 20,
                color: Cat.roseDeep,
              ),
              const SizedBox(width: 6),
              Text('出图参数',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Cat.ink)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _secParams ? '' : summary,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: Cat.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isV5Model {
    final m = _model.trim().toLowerCase();
    return m.contains('diffusion-5') || m.startsWith('v5');
  }

  bool get _supportsPreciseRef {
    final m = _model.trim().toLowerCase();
    if (m.isEmpty) return true;
    return _isV5Model || m.contains('4-5') || m.contains('4.5');
  }

  List<Map<String, dynamic>> get _filledRefs {
    if (!_supportsPreciseRef || _refs.isEmpty) return const [];
    final maxS = _isV5Model ? 5.0 : 1.0;
    return _refs.take(3).map((r) {
      var mode = r.mode;
      if (!_isV5Model && mode == 'costume') {
        mode = 'character&style';
      }
      return <String, dynamic>{
        'image': base64Encode(r.bytes),
        'mode': mode,
        'prefer_same_outfit': r.preferSameOutfit,
        'strength':
            double.parse(r.strength.clamp(0.0, maxS).toStringAsFixed(2)),
      };
    }).toList();
  }

  Future<void> _addRefSlot() async {
    if (_refs.length >= 3) return;
    final picked = await pickImage(context, allowServer: !ownApiMode.value);
    if (picked == null || !mounted) return;
    setState(() {
      _refs.add(_RefSlot(
        name: picked.name,
        bytes: picked.bytes,
        strength: _isV5Model ? 1.0 : 0.6,
      ));
    });
  }

  List<Widget> _buildRefSection() {
    if (!_supportsPreciseRef) {
      return [
        const SizedBox(height: 14),
        _ownApiDisabledBox('精确参考', '当前模型不支持精确参考，请切换至 V5 或 V4.5'),
      ];
    }
    final n = _refs.length;
    final addNorm = (0.25 * n).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
    final addWl = (0.15 * n).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
    return [
      const SizedBox(height: 10),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey<String>('ref_tile_${n > 0}'),
          initiallyExpanded: n > 0,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Row(
            children: [
              Text(
                '精确参考',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Cat.blushSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _isV5Model ? 'V5 角色/服装/画风' : 'V4.5 角色/画风',
                  style: TextStyle(
                      fontSize: 10.5,
                      color: Cat.roseDeep,
                      fontWeight: FontWeight.w600),
                ),
              ),
              if (n > 0) ...[
                const Spacer(),
                Text(
                  '$n/3 张 (+$addNorm / 特惠+$addWl)',
                  style: TextStyle(
                      fontSize: 11,
                      color: Cat.roseDeep,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
          iconColor: Cat.roseDeep,
          collapsedIconColor: Cat.muted,
          children: [
            Text(
              _isV5Model
                  ? '可上传角色、服装或画风参考图自由组合（最多 3 张）。每加 1 张普通 +0.25 点 / 月卡特惠 +0.15 点。画风不够明显可把强度拉到 1.0 以上（最高 5.0）。'
                  : '上传参考图引导角色或画风（最多 3 张；服装参考需切换至 V5 模型）。每加 1 张普通 +0.25 点 / 月卡特惠 +0.15 点。',
              style: TextStyle(fontSize: 11.5, color: Cat.muted, height: 1.55),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < _refs.length; i++) _buildRefCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _refs.length >= 3 ? null : _addRefSlot,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(
                  _refs.length >= 3
                      ? '最多同时挂 3 张参考图'
                      : '添加参考图（相册 / 本地图库）',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _buildRefCard(int i) {
    final r = _refs[i];
    final maxS = _isV5Model ? 5.0 : 1.0;
    final curS = r.strength.clamp(0.0, maxS);
    final effMode = (!_isV5Model && r.mode == 'costume')
        ? 'character&style'
        : r.mode;
    final showOutfitToggle = _isV5Model &&
        (effMode == 'character' || effMode == 'character&style');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: Cat.creamDeep,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Cat.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.memory(
                  r.bytes,
                  width: 58,
                  height: 76,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 58,
                    height: 76,
                    color: Cat.card,
                    child: Icon(Icons.broken_image_outlined,
                        size: 20, color: Cat.muted),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '参考图 ${i + 1}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final opt in <(String, String)>[
                          ('character&style', '角色 + 画风'),
                          ('character', '仅角色'),
                          ('style', '仅画风'),
                          if (_isV5Model) ('costume', '服装参考'),
                        ])
                          GestureDetector(
                            onTap: () => setState(() => r.mode = opt.$1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: effMode == opt.$1
                                    ? Cat.roseDeep
                                    : Cat.card,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: effMode == opt.$1
                                      ? Cat.roseDeep
                                      : Cat.line,
                                ),
                              ),
                              child: Text(
                                opt.$2,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: effMode == opt.$1
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: effMode == opt.$1
                                      ? Colors.white
                                      : Cat.ink,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _refs.removeAt(i)),
                icon: Icon(Icons.close_rounded, size: 18, color: Cat.muted),
                tooltip: '移除',
              ),
            ],
          ),
          if (showOutfitToggle) ...[
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () =>
                  setState(() => r.preferSameOutfit = !r.preferSameOutfit),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Checkbox(
                        value: r.preferSameOutfit,
                        activeColor: Cat.rose,
                        onChanged: (v) => setState(
                            () => r.preferSameOutfit = v ?? true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '同时参考原图服装（关掉可自由给角色换装）',
                        style: TextStyle(fontSize: 12, color: Cat.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              Text('参考强度',
                  style: TextStyle(fontSize: 12, color: Cat.muted)),
              const Spacer(),
              Text(
                curS.toStringAsFixed(2),
                style: TextStyle(
                    fontSize: 12.5,
                    color: Cat.roseDeep,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Slider(
            value: curS,
            min: 0,
            max: maxS,
            divisions: _isV5Model ? 100 : 20,
            activeColor: Cat.rose,
            label: curS.toStringAsFixed(2),
            onChanged: (v) => setState(() => r.strength = v),
          ),
        ],
      ),
    );
  }

  /// 组装 char_captions（只发写了描述的角色）
  List<Map<String, dynamic>> get _filledChars {
    final out = <Map<String, dynamic>>[];
    for (final c in _chars) {
      final t = c.ctl.text.trim();
      if (t.isEmpty) continue;
      out.add({
        'char_caption': t,
        'centers': [
          {'x': c.x, 'y': c.y}
        ],
      });
    }
    return out;
  }

  List<Widget> _buildCharSection() {
    return [
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Row(
            children: [
              Text(
                '角色位置',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink),
              ),
              if (_chars.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text('${_chars.length}',
                    style: TextStyle(fontSize: 12, color: Cat.roseDeep)),
              ],
            ],
          ),
          iconColor: Cat.roseDeep,
          collapsedIconColor: Cat.muted,
          children: [
            Text(
              '多人图时给每个角色单独写描述，点九宫格决定她站在哪。只有一个角色时模型会自己排位。',
              style: TextStyle(fontSize: 11.5, color: Cat.muted, height: 1.6),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _chars.length; i++) _buildCharCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _chars.length >= 6
                    ? null
                    : () => setState(() => _chars.add(_CharSlot())),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(_chars.length >= 6 ? '最多 6 个' : '加一个角色',
                    style: const TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _buildCharCard(int i) {
    final c = _chars[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
      decoration: BoxDecoration(
        color: Cat.creamDeep,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Cat.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: c.ctl,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: '角色 ${i + 1} 的描述，例：girl, red hair',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  setState(() {
                    _chars.removeAt(i);
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
                },
                icon: Icon(Icons.close_rounded, size: 18, color: Cat.muted),
                tooltip: '移除',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('站位', style: TextStyle(fontSize: 12, color: Cat.muted)),
              const SizedBox(width: 12),
              _posGrid(i),
            ],
          ),
        ],
      ),
    );
  }

  Widget _posGrid(int i) {
    final c = _chars[i];
    const edge = 0.25;
    double val(bool center, bool first) =>
        center ? 0.5 : (first ? edge : 1 - edge);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < 3; r++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var col = 0; col < 3; col++)
                Builder(builder: (_) {
                  final px = val(col == 1, col == 0);
                  final py = val(r == 1, r == 0);
                  final on = (c.x - px).abs() < 0.001 &&
                      (c.y - py).abs() < 0.001;
                  return GestureDetector(
                    onTap: () => setState(() {
                      c.x = px;
                      c.y = py;
                    }),
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: on ? Cat.roseDeep : Cat.card,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Cat.line),
                      ),
                    ),
                  );
                }),
            ],
          ),
      ],
    );
  }

  Future<void> _generate() async {
    if (_busy) return;
    final rawPrompt = _promptCtl.text.trim();
    if (rawPrompt.isEmpty) {
      _snack('提示词还没写喵～');
      return;
    }

    final expanded =
        PromptTools.expandWildcards(rawPrompt, Store.customWildcards);
    final prompt =
        expanded.text.trim().isEmpty ? rawPrompt : expanded.text.trim();

    // 自带接口模式：完全不经过服务器
    if (Store.ownApiOn) {
      await ownApiGenerate(
        context: context,
        prompt: prompt,
        negative: _negCtl.text.trim(),
        width: _w,
        height: _h,
        steps: _steps,
        scale: _scale,
        sampler: _sampler,
        seed: _seedCtl.text.trim(),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _resultUrl = null;
      _previewUrl = null;
      _previewBytes = null;
      _status = '正在提交…';
    });

    await Store.setSize(_w, _h);
    await Store.setSteps(_steps);
    await Store.setSampler(_sampler);
    await Store.setModel(_model);
    await Store.setNoise(_noise);
    await Store.setWmPos(_wmPos);
    await Store.setWmStyle(_wmStyle);
    await Store.setPreset(_preset);
    await Store.setUserPresetId(_userPresetId);
    await Store.setPresetMode(_presetMode);
    if (!mounted) return;

    try {
      var finalPrompt = prompt;
      var finalNeg = _negCtl.text.trim();
      if (_userPresetId > 0) {
        final matched = _userPresets
            .where((e) => (e['id'] as num?)?.toInt() == _userPresetId);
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
            finalNeg = finalNeg.isEmpty
                ? pNeg
                : (_presetMode == 'append'
                    ? '$finalNeg, $pNeg'
                    : '$pNeg, $finalNeg');
          }
        }
      }

      setState(() => _status = '正在直连 NovelAI 绘制…');

      final refList = _filledRefs.map((r) {
        final rawImg = (r['image'] ?? '').toString();
        final b64 =
            rawImg.contains(',') ? rawImg.substring(rawImg.indexOf(',') + 1) : rawImg;
        return <String, dynamic>{
          'b64': b64,
          'type': (r['mode'] ?? r['type'] ?? 'character&style').toString(),
          'strength': r['strength'] ?? 1.0,
          'fidelity': r['fidelity'] ?? 1.0,
        };
      }).toList();

      final res = await NaiClient.generate(
        token: Store.naiToken,
        prompt: finalPrompt,
        negative: finalNeg,
        model: _model,
        width: _w,
        height: _h,
        steps: _steps,
        scale: _scale,
        seed: _seedCtl.text.trim().isEmpty
            ? null
            : int.tryParse(_seedCtl.text.trim()),
        sampler: _sampler,
        noise: _noise,
        imageBase: Store.naiImageBase,
        charCaptions: _filledChars.isEmpty ? null : _filledChars,
        directorRefs: refList.isEmpty ? null : refList,
        initImageBytes: _initBytes,
        maskImageBytes: _maskBytes,
        strength: _i2iStrength,
        imgNoise: _i2iNoise,
        addOriginalImage: _i2iAddOrig,
      );
      if (!mounted) return;

      final saved = await LocalGalleryIO.saveGenerated(
        bytes: res.bytes,
        prompt: finalPrompt,
        negative: finalNeg,
        model: res.model,
        width: _w,
        height: _h,
        steps: _steps,
        scale: _scale,
        seed: res.seed,
        sampler: _sampler,
        noise: _noise,
      );
      if (!mounted) return;
      NaiQuotaStore.refresh(force: true);
      _onGenDone(saved.path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString().replaceFirst('Exception: ', '');
        _status = '';
      });
    }
  }

  void _onGenDone(String resUrl) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = '';
      _resultUrl = resUrl;
      _previewUrl = null;
      _previewBytes = null;
    });
    if (DesktopUtils.isDesktop && Store.autoSaveDesktop) {
      saveToGallery(resUrl, preset: _preset, category: SaveCategory.gen)
          .then((r) {
        if (!mounted || !r.ok) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('已自动保存：${r.savedPath ?? ''}'),
            action: r.savedPath != null
                ? SnackBarAction(
                    label: '打开位置',
                    onPressed: () => DesktopUtils.revealFile(r.savedPath!),
                  )
                : null,
          ));
      });
    }
  }

  Widget _ownApiBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Cat.blushSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Cat.blush),
      ),
      child: Text(
        '当前使用 OpenAI 兼容接口备用模式（可在「我的 → OpenAI 兼容接口」切回 NovelAI 原生）',
        style: TextStyle(
          fontSize: 12.5,
          color: Cat.roseDeep,
          fontWeight: FontWeight.w600,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _ownApiDisabledBox(String title, String desc) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Cat.creamDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Cat.line),
      ),
      child: Row(
        children: [
          Icon(Icons.block_rounded, size: 15, color: Cat.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$title · 已停用（$desc）',
              style: TextStyle(fontSize: 12, color: Cat.muted, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ownOn = ownApiMode.value;
    final safePreset = _sitePresets.contains(_preset) ? _preset : '';
    final safeUserPresetId = _userPresets
            .any((p) => (p['id'] as num?)?.toInt() == _userPresetId)
        ? _userPresetId
        : 0;
    final safeModel = _models.contains(_model)
        ? _model
        : (_models.isNotEmpty ? _models.first : '');
    final safeSampler = _samplers.contains(_sampler)
        ? _sampler
        : (_samplers.isNotEmpty ? _samplers.first : '');
    final safeNoise = _noises.contains(_noise)
        ? _noise
        : (_noises.isNotEmpty ? _noises.first : '');
    final safeWmPos =
        _wmPositions.any((p) => p[0] == _wmPos) ? _wmPos : 'br';
    final safeWmStyle =
        const ['seal', 'text', 'none', 'mine'].contains(_wmStyle)
            ? _wmStyle
            : 'seal';

    final isWide = MediaQuery.sizeOf(context).width >= 960;

    final formChildren = <Widget>[
      if (ownOn) ...[
        _ownApiBanner(),
        const SizedBox(height: 12),
      ] else ...[
        const NaiQuotaBanner(studio: false),
        const SizedBox(height: 10),
      ],
      if (!ownOn && _annShow && _annText.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            color: Cat.blushSoft.withValues(alpha: .7),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: Cat.blush.withValues(alpha: .5)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.campaign_outlined,
                    size: 17, color: Cat.roseDeep),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  _annText,
                  style: TextStyle(
                      fontSize: 12.5, color: Cat.ink, height: 1.6),
                ),
              ),
              IconButton(
                onPressed: _dismissAnnouncement,
                iconSize: 16,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: Icon(Icons.close_rounded, color: Cat.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            CatLabel('提示词', trailing: _lineCtl(false)),
            TextField(
              controller: _promptCtl,
              maxLines: _promptLines,
              minLines: _promptLines,
              onChanged: (_) => _onPromptInput(false),
              style: const TextStyle(fontSize: 14.5, height: 1.55),
              decoration: const InputDecoration(
                hintText: '1girl, cat ears, soft light, ...',
              ),
            ),
            if (!_sugForNegative) _sugBar(),
            const SizedBox(height: 14),
            CatLabel('负面提示词', trailing: _lineCtl(true)),
            TextField(
              controller: _negCtl,
              maxLines: _negLines,
              minLines: _negLines,
              onChanged: (_) => _onPromptInput(true),
              style: const TextStyle(fontSize: 14, height: 1.5),
              decoration: const InputDecoration(
                hintText: 'lowres, bad anatomy, ...',
              ),
            ),
            if (_sugForNegative) _sugBar(),
            const SizedBox(height: 18),
            _sectionHeader(),
            if (_secParams) ...[
            CatLabel('尺寸'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _sizes.map((s) {
                final on = _w == s[0] && _h == s[1];
                return ChoiceChip(
                  label: Text('${s[0]}×${s[1]}'),
                  selected: on,
                  onSelected: (_) {
                    setState(() {
                      _w = s[0];
                      _h = s[1];
                    });
                    _persistPrefs();
                  },
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    color: on ? Cat.roseDeep : Cat.muted,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                  selectedColor: Cat.blushSoft,
                  backgroundColor: Cat.card,
                  side: BorderSide(color: on ? Cat.blush : Cat.line),
                  showCheckmark: false,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const CatLabel('步数'),
                const Spacer(),
                Text('$_steps',
                    style: TextStyle(
                        fontSize: 13,
                        color: Cat.roseDeep,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            Slider(
              value: _steps.clamp(1, 28).toDouble(),
              min: 1,
              max: 28,
              divisions: 27,
              activeColor: Cat.rose,
              label: '$_steps',
              onChanged: (v) { setState(() => _steps = v.round()); _persistPrefs(); },
            ),
            Row(
              children: [
                const CatLabel('CFG'),
                const Spacer(),
                Text(_scale.toStringAsFixed(1),
                    style: TextStyle(
                        fontSize: 13,
                        color: Cat.roseDeep,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            Slider(
              value: _scale.clamp(1.0, 10.0),
              min: 1,
              max: 10,
              divisions: 18,
              activeColor: Cat.rose,
              label: _scale.toStringAsFixed(1),
              onChanged: (v) { setState(() => _scale = v); _persistPrefs(); },
            ),
            if (ownOn) ...[
              const SizedBox(height: 6),
              const CatLabel('预设'),
              _ownApiDisabledBox('站点预设 / 我的预设', 'OpenAI 兼容接口模式下不使用本地预设拼接'),
            ] else if (_sitePresets.isNotEmpty || _userPresets.isNotEmpty) ...[
              const SizedBox(height: 6),
              const CatLabel('预设'),
              if (_sitePresets.isNotEmpty)
                DropdownButtonFormField<String>(
                  key: ValueKey<String>(
                      'site_preset_${safePreset}_${_sitePresets.length}'),
                  initialValue: safePreset,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text('站点预设 · 不使用',
                          style: TextStyle(fontSize: 13.5, color: Cat.muted)),
                    ),
                    ..._sitePresets.map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(p,
                            style: const TextStyle(fontSize: 13.5),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _preset = v ?? '');
                    _persistPrefs();
                  },
                ),
              if (_userPresets.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  key: ValueKey<String>(
                      'user_preset_${safeUserPresetId}_${_userPresets.length}'),
                  initialValue: safeUserPresetId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 0,
                      child: Text('我的预设 · 不使用',
                          style: TextStyle(fontSize: 13.5, color: Cat.muted)),
                    ),
                    ..._userPresets.map((p) {
                      final id = (p['id'] as num?)?.toInt() ?? 0;
                      final name = (p['name'] ?? '未命名').toString();
                      return DropdownMenuItem(
                        value: id,
                        child: Text(name,
                            style: const TextStyle(fontSize: 13.5),
                            overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (v) {
                    setState(() => _userPresetId = v ?? 0);
                    _persistPrefs();
                  },
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('拼接位置',
                      style: TextStyle(fontSize: 12.5, color: Cat.muted)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in const [
                          ['prepend', '前置 · 拼在最前'],
                          ['append', '后置 · 拼在最后'],
                        ])
                          Builder(builder: (_) {
                            final on = _presetMode == opt[0];
                            return ChoiceChip(
                              label: Text(opt[1]),
                              selected: on,
                              onSelected: (_) {
                                setState(() => _presetMode = opt[0]);
                                _persistPrefs();
                              },
                              labelStyle: TextStyle(
                                fontSize: 12,
                                color: on ? Cat.roseDeep : Cat.muted,
                                fontWeight:
                                    on ? FontWeight.w600 : FontWeight.w400,
                              ),
                              selectedColor: Cat.blushSoft,
                              backgroundColor: Cat.card,
                              side: BorderSide(
                                  color: on ? Cat.blush : Cat.line),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            if (_models.isNotEmpty) ...[
              const SizedBox(height: 6),
              const CatLabel('模型'),
              DropdownButtonFormField<String>(
                key: ValueKey<String>('model_${safeModel}_${_models.length}'),
                initialValue: safeModel,
                isExpanded: true,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                items: _models
                    .map((m) => DropdownMenuItem(
                          value: m,
                          child: Text(m,
                              style: const TextStyle(fontSize: 13.5),
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  setState(() => _model = v ?? _model);
                  _persistPrefs();
                },
              ),
            ],
            if (_samplers.isNotEmpty) ...[
              const SizedBox(height: 14),
              const CatLabel('采样器'),
              DropdownButtonFormField<String>(
                key: ValueKey<String>(
                    'sampler_${safeSampler}_${_samplers.length}'),
                initialValue: safeSampler,
                isExpanded: true,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                items: _samplers
                    .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(s,
                              style: const TextStyle(fontSize: 13.5),
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  setState(() => _sampler = v ?? _sampler);
                  _persistPrefs();
                },
              ),
            ],
            if (ownOn) ...[
              const SizedBox(height: 14),
              _ownApiDisabledBox('精确参考（角色 / 服装 / 画风）', 'OpenAI 兼容接口模式不支持 NovelAI 精确参考'),
            ] else
              ..._buildRefSection(),
            const SizedBox(height: 14),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(
                  '更多参数',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Cat.ink),
                ),
                iconColor: Cat.roseDeep,
                collapsedIconColor: Cat.muted,
                children: [
                  if (_noises.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>(
                          'noise_${safeNoise}_${_noises.length}'),
                      initialValue: safeNoise,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '噪声调度',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      ),
                      items: _noises
                          .map((n) => DropdownMenuItem(
                                value: n,
                                child: Text(n,
                                    style: const TextStyle(fontSize: 13.5)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        setState(() => _noise = v ?? _noise);
                        _persistPrefs();
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _seedCtl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 13.5),
                          decoration: const InputDecoration(
                            labelText: '种子',
                            hintText: '留空 = 随机',
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          onPressed: () => setState(() {
                            _seedCtl.text =
                                (DateTime.now().microsecondsSinceEpoch % 4294967295)
                                    .toString();
                          }),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 50),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('随机',
                              style: TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (ownOn)
                    _ownApiDisabledBox('水印位置 / 水印样式', 'OpenAI 兼容接口模式不附加水印')
                  else
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey<String>('wmpos_$safeWmPos'),
                            initialValue: safeWmPos,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '水印位置',
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                            ),
                            items: _wmPositions
                                .map((p) => DropdownMenuItem(
                                      value: p[0],
                                      child: Text(p[1],
                                          style:
                                              const TextStyle(fontSize: 13.5)),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              setState(() => _wmPos = v ?? _wmPos);
                              _persistPrefs();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey<String>('wmstyle_$safeWmStyle'),
                            initialValue: safeWmStyle,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '水印样式',
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'seal',
                                  child: Text('印章',
                                      style: TextStyle(fontSize: 13.5))),
                              DropdownMenuItem(
                                  value: 'text',
                                  child: Text('文字',
                                      style: TextStyle(fontSize: 13.5))),
                              DropdownMenuItem(
                                  value: 'none',
                                  child: Text('不打水印',
                                      style: TextStyle(fontSize: 13.5))),
                              DropdownMenuItem(
                                  value: 'mine',
                                  child: Text('我的水印',
                                      style: TextStyle(fontSize: 13.5))),
                            ],
                            onChanged: (v) {
                              setState(() => _wmStyle = v ?? _wmStyle);
                              _persistPrefs();
                            },
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (ownOn) ...[
              _ownApiDisabledBox('角色位置', 'OpenAI 兼容接口模式不支持 NovelAI 多角色站位'),
              const SizedBox(height: 10),
            ] else
              ..._buildCharSection(),
            ],
            if (!ownOn) ...[
              const SizedBox(height: 10),
              _buildImg2ImgSection(),
            ],
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _busy ? null : _generate,
              icon: Icon(_busy ? Icons.hourglass_top_rounded : Icons.pets),
              label: Text(
                _busy
                    ? '画着呢…'
                    : (_initBytes != null
                        ? (_maskBytes != null ? '开始局部重绘' : '开始图生图')
                        : (isWide ? '开 画（Ctrl+Enter）' : '开 画')),
              ),
            ),
            if (!isWide) ...[
              if (_busy || _status.isNotEmpty || _error != null)
                const SizedBox(height: 18),
              if (_busy || _status.isNotEmpty) _buildStatus(),
              if (_error != null) _buildError(),
              if (_resultUrl != null) _buildResult(),
            ],
          ];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!_busy) _generate();
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (_resultUrl != null) _saveCurrentResult();
        },
      },
      child: Focus(
        autofocus: false,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('XiaoMaoNAI'),
            actions: [
              IconButton(
                tooltip: '后期工作台',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ToolboxPage()),
                ),
                icon: const Icon(Icons.tune_rounded, size: 21),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Center(
                  child: Text(
                    '$_w×$_h',
                    style: TextStyle(fontSize: 12.5, color: Cat.muted),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 490,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                          children: formChildren,
                        ),
                      ),
                      VerticalDivider(width: 1, color: Cat.line),
                      Expanded(
                        child: _buildWideCanvasPane(),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: formChildren,
                  ),
          ),
        ),
      ),
    );
  }

  /// PC 宽屏右侧常驻画布预览区
  Widget _buildWideCanvasPane() {
    return Container(
      color: Cat.cream,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (DesktopUtils.isDesktop)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Cat.line),
              ),
              child: Row(
                children: [
                  Icon(Icons.folder_outlined, size: 16, color: Cat.roseDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      Store.saveDir.isEmpty
                          ? '保存目录：图片\\XiaoMaoNAI（默认）'
                          : '保存目录：${Store.saveDir}',
                      style: TextStyle(fontSize: 12, color: Cat.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: _pickDesktopSaveDir,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                    child: const Text('更改目录', style: TextStyle(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () async {
                      final p = await currentDesktopSavePath();
                      await DesktopUtils.openFolder(p);
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                    child: const Text('打开目录', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (_busy || _status.isNotEmpty) ...[
            _buildStatus(),
            const SizedBox(height: 14),
          ],
          if (_error != null) ...[
            _buildError(),
            const SizedBox(height: 14),
          ],
          Expanded(
            child: _resultUrl != null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '支持鼠标滚轮缩放与拖拽查看细节',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: Cat.muted),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (!ownApiMode.value)
                            TextButton.icon(
                              onPressed: _sendResultToImg2Img,
                              icon: const Icon(Icons.brush_rounded, size: 16),
                              label: const Text('发往图生图',
                                  style: TextStyle(fontSize: 12.5)),
                            ),
                          FilledButton.tonalIcon(
                            onPressed: _saveCurrentResult,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              minimumSize: const Size(0, 34),
                            ),
                            icon:
                                const Icon(Icons.download_rounded, size: 16),
                            label: const Text('保存图片 (Ctrl+S)',
                                style: TextStyle(fontSize: 12.5)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Cat.card,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Cat.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InteractiveViewer(
                            minScale: 0.5,
                            maxScale: 5.0,
                            child: Center(
                              child: Image.file(
                                File(_resultUrl!),
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome_outlined,
                            size: 46, color: Cat.blush),
                        const SizedBox(height: 12),
                        Text(
                          '生成结果会直接显示在这里',
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: Cat.ink),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '快捷键：Ctrl + Enter 立即出图 · Ctrl + S 保存结果图',
                          style: TextStyle(fontSize: 12, color: Cat.muted),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// 图生图 / 蒙版局部重绘折叠卡片
  Widget _buildImg2ImgSection() {
    final hasInit = _initBytes != null;
    final hasMask = _maskBytes != null;
    final summary = !hasInit
        ? '未选底图'
        : (hasMask
            ? '局部重绘 · 强度 ${_i2iStrength.toStringAsFixed(2)}'
            : '图生图 · 强度 ${_i2iStrength.toStringAsFixed(2)}');

    return Container(
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasInit ? Cat.rose.withValues(alpha: .65) : Cat.line,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _secI2i = !_secI2i),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    _secI2i
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 20,
                    color: Cat.roseDeep,
                  ),
                  const SizedBox(width: 6),
                  Text('图生图 / 蒙版重绘',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      summary,
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: hasInit ? Cat.roseDeep : Cat.muted,
                        fontWeight:
                            hasInit ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_secI2i)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 1, color: Cat.line),
                  const SizedBox(height: 10),
                  if (!hasInit)
                    OutlinedButton.icon(
                      onPressed: _pickInitImage,
                      icon: const Icon(Icons.add_photo_alternate_outlined,
                          size: 18),
                      label: const Text('选择底图（本地文件 / 本地图库）'),
                    )
                  else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                _initBytes!,
                                width: 82,
                                height: 104,
                                fit: BoxFit.cover,
                              ),
                            ),
                            if (hasMask)
                              Positioned(
                                bottom: 4,
                                left: 4,
                                right: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Cat.roseDeep.withValues(alpha: .88),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  alignment: Alignment.center,
                                  child: const Text(
                                    '已画蒙版',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 10),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_initW > 0 && _initH > 0)
                                Text(
                                  '底图尺寸：$_initW×$_initH',
                                  style: TextStyle(
                                      fontSize: 11.5, color: Cat.muted),
                                ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: _openMaskEditor,
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    icon: const Icon(Icons.brush_rounded,
                                        size: 15),
                                    label: Text(
                                      hasMask ? '编辑蒙版' : '涂抹蒙版',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  if (hasMask)
                                    OutlinedButton(
                                      onPressed: () => setState(() {
                                        _maskBytes = null;
                                        _maskStrokes = const [];
                                        _maskInverted = false;
                                      }),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        minimumSize: const Size(0, 32),
                                      ),
                                      child: const Text('清蒙版',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                  if (_initW > 0 && _initH > 0)
                                    OutlinedButton(
                                      onPressed: _matchInitImageSize,
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        minimumSize: const Size(0, 32),
                                      ),
                                      child: const Text('匹配尺寸',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                  OutlinedButton(
                                    onPressed: _pickInitImage,
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    child: const Text('换图',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  TextButton(
                                    onPressed: _clearInitImage,
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 6),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    child: Text('清除',
                                        style: TextStyle(
                                            fontSize: 12, color: Cat.danger)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text('重绘强度 (Strength)',
                            style: TextStyle(fontSize: 12, color: Cat.muted)),
                        const Spacer(),
                        Text(
                          _i2iStrength.toStringAsFixed(2),
                          style: TextStyle(
                              fontSize: 12.5,
                              color: Cat.roseDeep,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Slider(
                      value: _i2iStrength,
                      min: 0.05,
                      max: 0.99,
                      divisions: 94,
                      activeColor: Cat.rose,
                      onChanged: (v) => setState(() => _i2iStrength = v),
                    ),
                    Row(
                      children: [
                        Text('额外噪声 (Noise)',
                            style: TextStyle(fontSize: 12, color: Cat.muted)),
                        const Spacer(),
                        Text(
                          _i2iNoise.toStringAsFixed(2),
                          style: TextStyle(
                              fontSize: 12.5,
                              color: Cat.roseDeep,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Slider(
                      value: _i2iNoise,
                      min: 0.0,
                      max: 0.99,
                      divisions: 99,
                      activeColor: Cat.rose,
                      onChanged: (v) => setState(() => _i2iNoise = v),
                    ),
                    if (hasMask)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () =>
                            setState(() => _i2iAddOrig = !_i2iAddOrig),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: _i2iAddOrig,
                                activeColor: Cat.rose,
                                onChanged: (v) =>
                                    setState(() => _i2iAddOrig = v ?? true),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '保留非蒙版区域原图像素（推荐开启）',
                                style:
                                    TextStyle(fontSize: 12, color: Cat.ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatus() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Cat.blushSoft.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Cat.blush.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 只有还在跑的时候才转圈；结束/失败一律不转
              if (_busy)
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Cat.roseDeep),
                  ),
                )
              else
                Icon(Icons.check_circle_rounded,
                    size: 16, color: Cat.success),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _status,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: Cat.ink,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          if (_previewBytes != null || _previewUrl != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _previewBytes != null
                  ? Image.memory(
                      _previewBytes!,
                      height: 220,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 6),
            Text('↑ 中间预览（还在画）',
                style: TextStyle(fontSize: 11.5, color: Cat.muted)),
          ],
        ],
      ),
    );
  }

  Widget _buildError() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Cat.danger.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: Cat.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                  fontSize: 13, color: Cat.danger, height: 1.55),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResult() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Row(
          children: [
            const Spacer(),
            if (!ownApiMode.value)
              TextButton.icon(
                onPressed: _sendResultToImg2Img,
                icon: const Icon(Icons.brush_rounded, size: 16),
                label: const Text('发往图生图',
                    style: TextStyle(fontSize: 12.5)),
              ),
            TextButton.icon(
              onPressed: _saveCurrentResult,
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('保存图片',
                  style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.file(
            File(_resultUrl!),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Padding(
              padding: const EdgeInsets.all(20),
              child: Text('图没加载出来',
                  style: TextStyle(color: Cat.muted, fontSize: 13)),
            ),
          ),
        ),
      ],
    );
  }
}

class _CharSlot {
  final TextEditingController ctl = TextEditingController();
  double x = 0.5;
  double y = 0.5;
  void dispose() => ctl.dispose();
}

class _RefSlot {
  final String name;
  final Uint8List bytes;
  String mode = 'character&style';
  bool preferSameOutfit = true;
  double strength;

  _RefSlot({
    required this.name,
    required this.bytes,
    this.strength = 1.0,
  });
}

class _TagSug {
  final String tag;
  final String cn;
  const _TagSug(this.tag, this.cn);
}

class _TokenSpan {
  final int start;
  final int end;
  final String text;
  const _TokenSpan(this.start, this.end, this.text);
}
