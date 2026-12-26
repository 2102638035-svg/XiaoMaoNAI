import 'dart:math' as math;
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';

import '../ai_censor_engine.dart';
import '../studio_lab_engine.dart';
import '../studio_ui.dart';
import '../theme.dart';

/// 批量队列中单张待处理条目
class LabBatchItem {
  final int id;
  final String name;
  final Uint8List origBytes;
  Uint8List? editedBytes;
  bool censored;
  String status; // 'wait' | 'run' | 'done' | 'err'
  Uint8List? outBytes;
  String outName;

  LabBatchItem({
    required this.id,
    required this.name,
    required this.origBytes,
    this.editedBytes,
    this.censored = false,
    this.status = 'wait',
    this.outBytes,
    this.outName = '',
  });

  Uint8List get activeBytes => editedBytes ?? origBytes;
}

/// 批量逐张手动打码全屏毛玻璃快修浮层（支持自由涂抹 + 矩形拉框 + 4 种材质 + 保存并下一张）
class BatchCensorDialog extends StatefulWidget {
  final List<LabBatchItem> items;
  final int initialIndex;
  final AiCensorOptions aiOptions;

  const BatchCensorDialog({
    super.key,
    required this.items,
    required this.initialIndex,
    this.aiOptions = const AiCensorOptions(),
  });

  @override
  State<BatchCensorDialog> createState() => _BatchCensorDialogState();
}

class _BatchCensorDialogState extends State<BatchCensorDialog> {
  late int _idx;
  String _shape = 'brush'; // 'brush' | 'rect'
  String _mode = 'mosaic'; // 'mosaic' | 'blur' | 'black' | 'light'
  double _brush = 28;
  int _grain = 14;
  bool _busy = false;

  late Uint8List _curBytes;
  final List<Uint8List> _hist = [];
  List<Offset> _livePts = [];
  bool _dirty = false;
  bool _panMode = false;
  final TransformationController _txCtl = TransformationController();
  double _zoomScale = 1.0;
  Size _stageViewport = Size.zero;
  final GlobalKey _imgKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _txCtl.addListener(_onTxChanged);
    if (widget.items.isEmpty) {
      _idx = 0;
      _curBytes = Uint8List(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop(false);
      });
      return;
    }
    _idx = widget.initialIndex.clamp(0, widget.items.length - 1);
    _loadCurrent();
  }

  @override
  void dispose() {
    _txCtl.removeListener(_onTxChanged);
    _txCtl.dispose();
    super.dispose();
  }

  void _onTxChanged() {
    final s = _txCtl.value.getMaxScaleOnAxis().clamp(1.0, 4.0);
    if ((s - _zoomScale).abs() > 0.01 && mounted) {
      setState(() => _zoomScale = s);
    }
  }

  void _resetZoom() {
    _txCtl.value = Matrix4.identity();
    if (mounted) setState(() => _zoomScale = 1.0);
  }

  void _stepZoom(double factor) {
    final curMat = _txCtl.value;
    final curScale = curMat.getMaxScaleOnAxis().clamp(1.0, 4.0);
    final next = (curScale * factor).clamp(1.0, 4.0);
    if (next <= 1.001) {
      _resetZoom();
      return;
    }
    final curTx = curMat.storage[12];
    final curTy = curMat.storage[13];
    final cx = _stageViewport.width / 2.0;
    final cy = _stageViewport.height / 2.0;
    final ratio = next / curScale;
    final ntx = cx - (cx - curTx) * ratio;
    final nty = cy - (cy - curTy) * ratio;
    _txCtl.value = Matrix4.translationValues(ntx, nty, 0.0)
      ..multiply(Matrix4.diagonal3Values(next, next, 1.0));
    setState(() => _zoomScale = next);
  }

  void _loadCurrent() {
    final it = widget.items[_idx];
    _curBytes = it.activeBytes;
    _hist
      ..clear()
      ..add(_curBytes);
    _livePts = [];
    _dirty = false;
    _panMode = false;
    _txCtl.value = Matrix4.identity();
    _zoomScale = 1.0;
  }

  void _commitCurrent() {
    if (!_dirty) return;
    final it = widget.items[_idx];
    it.editedBytes = _curBytes;
    it.censored = true;
    it.status = 'wait';
    _dirty = false;
  }

  void _deleteCurrent() {
    if (_busy || widget.items.isEmpty) return;
    final removed = widget.items.removeAt(_idx);
    _dirty = false;
    if (widget.items.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已删除「${removed.name}」，批量队列已空')));
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      if (_idx >= widget.items.length) _idx = widget.items.length - 1;
      _loadCurrent();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('已移出「${removed.name}」，剩余 ${widget.items.length} 张')));
  }

  Future<void> _runAiCensorCurrent() async {
    if (_busy || widget.items.isEmpty) return;
    final startId = widget.items[_idx].id;
    setState(() => _busy = true);
    try {
      final (out, boxes) = await AiCensorEngine.autoCensor(
        _curBytes,
        mode: _mode,
        grain: _grain,
        opts: widget.aiOptions,
      );
      if (!mounted ||
          widget.items.isEmpty ||
          _idx >= widget.items.length ||
          widget.items[_idx].id != startId) {
        return;
      }
      if (boxes.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('未检出隐私部位，可直接手动涂抹')));
      } else {
        setState(() {
          _curBytes = out;
          _hist.add(out);
          if (_hist.length > 20) _hist.removeAt(0);
          _dirty = true;
        });
        final sum = AiCensorEngine.summarize(boxes);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
              SnackBar(content: Text('已自动打码 ${boxes.length} 处（$sum）')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('AI 打码失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyStroke(List<Offset> pts) async {
    if (pts.isEmpty || _busy || widget.items.isEmpty) return;
    final startId = widget.items[_idx].id;
    setState(() => _busy = true);
    try {
      final stroke = LabCensorStroke(
        shape: _shape,
        mode: _mode,
        brushRatio: (_brush / 600.0).clamp(0.015, 0.2),
        grain: _grain,
        points: pts,
      );
      final out = await StudioLabEngine.applyCensor(_curBytes, [stroke]);
      if (!mounted ||
          widget.items.isEmpty ||
          _idx >= widget.items.length ||
          widget.items[_idx].id != startId) {
        return;
      }
      setState(() {
        _curBytes = out;
        _hist.add(out);
        if (_hist.length > 16) _hist.removeAt(0);
        _dirty = true;
        _livePts = [];
        _busy = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _livePts = [];
          _busy = false;
        });
      }
    }
  }

  void _undo() {
    if (_busy || _hist.length <= 1) return;
    setState(() {
      _hist.removeLast();
      _curBytes = _hist.last;
      _dirty = true;
    });
  }

  void _resetOrig() {
    if (_busy || widget.items.isEmpty) return;
    final it = widget.items[_idx];
    it.editedBytes = null;
    it.censored = false;
    it.status = 'wait';
    setState(() {
      _curBytes = it.origBytes;
      _hist
        ..clear()
        ..add(_curBytes);
      _dirty = false;
    });
  }

  void _step(int delta) {
    if (_busy || widget.items.isEmpty) return;
    _commitCurrent();
    final nxt = _idx + delta;
    if (nxt < 0 || nxt >= widget.items.length) return;
    setState(() {
      _idx = nxt;
      _loadCurrent();
    });
  }

  void _saveAndNext() {
    if (_busy || widget.items.isEmpty) return;
    _commitCurrent();
    if (_idx + 1 < widget.items.length) {
      setState(() {
        _idx++;
        _loadCurrent();
      });
    } else {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final it = widget.items[_idx];
    final studio = Cat.studio;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final titleText = Text(
      '批量打码 · ${_idx + 1}/${widget.items.length} · ${it.name}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: Cat.ink,
      ),
    );
    final closeBtn = IconButton(
      onPressed: _busy
          ? null
          : () {
              _commitCurrent();
              Navigator.of(context).pop(true);
            },
      icon: const Icon(Icons.close_rounded),
    );
    final actionWidgets = <Widget>[
      IconButton(
        onPressed: (!_busy && _idx > 0) ? () => _step(-1) : null,
        icon: const Icon(Icons.chevron_left_rounded),
        tooltip: '上一张',
      ),
      IconButton(
        onPressed:
            (!_busy && _idx + 1 < widget.items.length) ? () => _step(1) : null,
        icon: const Icon(Icons.chevron_right_rounded),
        tooltip: '下一张',
      ),
      IconButton(
        onPressed: (!_busy && _hist.length > 1) ? _undo : null,
        icon: const Icon(Icons.undo_rounded, size: 20),
        tooltip: '撤销',
      ),
      IconButton(
        onPressed: _busy ? null : _resetOrig,
        icon: const Icon(Icons.restart_alt_rounded, size: 20),
        tooltip: '还原原图',
      ),
      const SizedBox(width: 4),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          foregroundColor: const Color(0xFFFCA5A5),
          side: BorderSide(
            color: const Color(0xFFF87171).withValues(alpha: 0.45),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: _busy ? null : _deleteCurrent,
        icon: const Icon(Icons.delete_outline_rounded, size: 16),
        label: const Text('删除此图'),
      ),
      const SizedBox(width: 6),
      FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: _busy ? null : _saveAndNext,
        child: Text(_idx + 1 < widget.items.length ? '保存并下一张' : '完成'),
      ),
    ];

    final content = SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            // 顶栏（手机竖屏拆两行，避免水平溢出）
            if (narrow) ...[
              Row(
                children: [
                  Expanded(child: titleText),
                  closeBtn,
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: actionWidgets,
                  ),
                ),
              ),
            ] else
              Row(
                children: [
                  Expanded(child: titleText),
                  const SizedBox(width: 8),
                  ...actionWidgets,
                  const SizedBox(width: 6),
                  closeBtn,
                ],
              ),
            const SizedBox(height: 10),

            // 中央打码交互画布（支持缩放/平移 + 精准涂抹 + 实时画笔预览）
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: studio ? 0.45 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Cat.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: LayoutBuilder(
                        builder: (_, box) {
                          _stageViewport = Size(box.maxWidth, box.maxHeight);
                          return InteractiveViewer(
                            transformationController: _txCtl,
                            panEnabled: _panMode,
                            scaleEnabled: _panMode,
                            minScale: 1.0,
                            maxScale: 4.0,
                            child: Center(
                              child: _InteractiveCensorImage(
                                imgKey: _imgKey,
                                bytes: _curBytes,
                                shape: _shape,
                                brushRatio: (_brush / 600.0).clamp(0.015, 0.2),
                                zoom: _zoomScale,
                                livePoints: _livePts,
                                busy: _busy,
                                panMode: _panMode,
                                onPointsChanged: (pts) =>
                                    setState(() => _livePts = pts),
                                onStrokeEnd: _applyStroke,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // 顶部悬浮模式切换 + 缩放控制条
                    Positioned(
                      top: 8,
                      left: 8,
                      right: 8,
                      child: Center(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xCC11141E),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _hudChip(
                                  '🖌 涂抹模式',
                                  !_panMode,
                                  () => setState(() => _panMode = false),
                                ),
                                const SizedBox(width: 4),
                                _hudChip(
                                  '🔍 缩放平移',
                                  _panMode,
                                  () => setState(() => _panMode = true),
                                ),
                                Container(
                                  width: 1,
                                  height: 16,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                                _hudIconBtn(
                                  Icons.remove_rounded,
                                  '缩小',
                                  _zoomScale > 1.02
                                      ? () => _stepZoom(1 / 1.4)
                                      : null,
                                ),
                                GestureDetector(
                                  onTap: _resetZoom,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    child: Text(
                                      _zoomScale <= 1.02
                                          ? '1:1'
                                          : '${_zoomScale.toStringAsFixed(1)}×',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                _hudIconBtn(
                                  Icons.add_rounded,
                                  '放大',
                                  _zoomScale < 3.98
                                      ? () => _stepZoom(1.4)
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 右下角实时画笔大小预览圈（涂抹模式 + 自由涂抹时显示）
                    if (!_panMode && _shape == 'brush')
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: IgnorePointer(
                          child: _brushPreviewBadge(_brush, _zoomScale),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 底部控制条
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _pill('自由涂抹', _shape == 'brush',
                            () => setState(() => _shape = 'brush')),
                        const SizedBox(width: 6),
                        _pill('矩形拉框', _shape == 'rect',
                            () => setState(() => _shape = 'rect')),
                        Container(
                          width: 1,
                          height: 18,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          color: Cat.line,
                        ),
                        _pill('马赛克', _mode == 'mosaic',
                            () => setState(() => _mode = 'mosaic')),
                        const SizedBox(width: 6),
                        _pill('高斯模糊', _mode == 'blur',
                            () => setState(() => _mode = 'blur')),
                        const SizedBox(width: 6),
                        _pill('纯黑条', _mode == 'black',
                            () => setState(() => _mode = 'black')),
                        const SizedBox(width: 6),
                        _pill('白色圣光', _mode == 'light',
                            () => setState(() => _mode = 'light')),
                        Container(
                          width: 1,
                          height: 18,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          color: Cat.line,
                        ),
                        _pill('✨ AI打码此图', true, _runAiCensorCurrent),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (_shape == 'brush')
                        Expanded(
                          child: Row(
                            children: [
                              Text('笔刷 ${_brush.round()}',
                                  style:
                                      TextStyle(fontSize: 11.5, color: Cat.muted)),
                              Expanded(
                                child: Slider(
                                  value: _brush,
                                  min: 10,
                                  max: 90,
                                  onChanged: (v) => setState(() => _brush = v),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_mode == 'mosaic' || _mode == 'blur')
                        Expanded(
                          child: Row(
                            children: [
                              Text(
                                '${_mode == 'mosaic' ? '颗粒' : '模糊'} $_grain',
                                style:
                                    TextStyle(fontSize: 11.5, color: Cat.muted),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _grain.toDouble(),
                                  min: 6,
                                  max: 36,
                                  onChanged: (v) =>
                                      setState(() => _grain = v.round()),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Dialog.fullscreen(
      backgroundColor: Cat.cream,
      child: studio ? StudioBackdrop(child: content) : content,
    );
  }

  Widget _hudChip(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: on ? const Color(0xFF090A0F) : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _hudIconBtn(IconData icon, String tip, VoidCallback? onTap) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            icon,
            size: 16,
            color: onTap != null
                ? Colors.white
                : Colors.white.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }

  Widget _brushPreviewBadge(double brush, double zoom) {
    final ratio = (brush / 600.0).clamp(0.015, 0.2);
    final rb = _imgKey.currentContext?.findRenderObject() as RenderBox?;
    final imgSide =
        (rb != null && rb.hasSize && rb.size.shortestSide > 0)
            ? rb.size.shortestSide
            : 0.0;
    final refSide = imgSide > 0
        ? imgSide
        : (_stageViewport.shortestSide > 0
            ? _stageViewport.shortestSide
            : 320.0);
    final rawDia = ratio * refSide * 2 * zoom;
    final diameter = rawDia.clamp(8.0, 64.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xCC11141E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.25),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '笔刷 ${brush.round()}px',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on
              ? (Cat.studio ? Colors.white : Cat.roseDeep)
              : Cat.blushSoft.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: on ? Colors.transparent : Cat.line,
          ),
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
  }
}

class _InteractiveCensorImage extends StatefulWidget {
  final GlobalKey imgKey;
  final Uint8List bytes;
  final String shape;
  final double brushRatio;
  final double zoom;
  final List<Offset> livePoints;
  final bool busy;
  final bool panMode;
  final ValueChanged<List<Offset>> onPointsChanged;
  final ValueChanged<List<Offset>> onStrokeEnd;

  const _InteractiveCensorImage({
    required this.imgKey,
    required this.bytes,
    required this.shape,
    required this.brushRatio,
    required this.zoom,
    required this.livePoints,
    required this.busy,
    required this.panMode,
    required this.onPointsChanged,
    required this.onStrokeEnd,
  });

  @override
  State<_InteractiveCensorImage> createState() => _InteractiveCensorImageState();
}

class _InteractiveCensorImageState extends State<_InteractiveCensorImage> {
  Offset? _hoverRel;

  Offset? _toRel(Offset localPos) {
    final rb = widget.imgKey.currentContext?.findRenderObject() as RenderBox?;
    if (rb == null || rb.size.width <= 0 || rb.size.height <= 0) return null;
    return Offset(
      (localPos.dx / rb.size.width).clamp(0.0, 1.0),
      (localPos.dy / rb.size.height).clamp(0.0, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canDraw = !widget.busy && !widget.panMode;
    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: MouseRegion(
            cursor: widget.panMode
                ? SystemMouseCursors.grab
                : SystemMouseCursors.precise,
            onHover: (e) {
              final rel = _toRel(e.localPosition);
              if (rel != null) setState(() => _hoverRel = rel);
            },
            onExit: (_) {
              if (_hoverRel != null) setState(() => _hoverRel = null);
            },
            child: GestureDetector(
              onPanStart: canDraw
                  ? (d) {
                      final p = _toRel(d.localPosition);
                      if (p == null) return;
                      widget.onPointsChanged([p]);
                    }
                  : null,
              onPanUpdate: canDraw
                  ? (d) {
                      final p = _toRel(d.localPosition);
                      if (p == null) return;
                      if (widget.shape == 'rect' &&
                          widget.livePoints.isNotEmpty) {
                        widget.onPointsChanged([widget.livePoints.first, p]);
                      } else {
                        widget.onPointsChanged([...widget.livePoints, p]);
                      }
                    }
                  : null,
              onPanEnd: canDraw
                  ? (_) {
                      if (widget.livePoints.isNotEmpty) {
                        widget.onStrokeEnd(List<Offset>.from(widget.livePoints));
                      }
                    }
                  : null,
              onPanCancel: canDraw ? () => widget.onPointsChanged([]) : null,
              child: Stack(
                key: widget.imgKey,
                fit: StackFit.passthrough,
                children: [
                  Image.memory(
                    widget.bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _LiveCensorPainter(
                        widget.shape,
                        widget.livePoints,
                        brushRatio: widget.brushRatio,
                        zoom: widget.zoom,
                        hoverRel: canDraw ? _hoverRel : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.busy)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                ),
                SizedBox(width: 8),
                Text('打码渲染中…',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
      ],
    );
  }
}

class _LiveCensorPainter extends CustomPainter {
  final String shape;
  final List<Offset> pts;
  final double brushRatio;
  final double zoom;
  final Offset? hoverRel;

  _LiveCensorPainter(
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
        canvas.drawRect(
          r,
          Paint()..color = Colors.white.withValues(alpha: 0.22),
        );
        canvas.drawRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 / z
            ..color = Colors.white,
        );
      } else {
        final paint = Paint()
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
          canvas.drawPath(path, paint);
        }
      }
    }

    // 悬停实时画笔预览圈（描边除以当前缩放倍数，避免放大后遮挡细节）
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
  bool shouldRepaint(covariant _LiveCensorPainter old) =>
      old.pts != pts ||
      old.shape != shape ||
      old.brushRatio != brushRatio ||
      old.zoom != zoom ||
      old.hoverRel != hoverRel;
}
