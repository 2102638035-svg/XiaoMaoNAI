import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 单笔蒙版笔迹（坐标均归一化到 0.0~1.0，适配任意屏幕与原图分辨率）
class MaskStroke {
  final List<Offset> points;
  final double radiusRatio; // 相对画布短边的半径比例
  final bool erase;

  const MaskStroke({
    required this.points,
    required this.radiusRatio,
    required this.erase,
  });
}

class MaskEditResult {
  final Uint8List? maskBytes; // 纯黑白 PNG（白=重绘区，黑=保留区）；无涂抹时为 null
  final List<MaskStroke> strokes;
  final bool inverted;

  const MaskEditResult({
    required this.maskBytes,
    required this.strokes,
    required this.inverted,
  });

  bool get hasMask => maskBytes != null && maskBytes!.isNotEmpty;
}

/// 蒙版局部重绘涂抹编辑器（支持手机触摸与 PC 鼠标）
class MaskEditorPage extends StatefulWidget {
  final Uint8List imageBytes;
  final List<MaskStroke> initialStrokes;
  final bool initialInverted;

  const MaskEditorPage({
    super.key,
    required this.imageBytes,
    this.initialStrokes = const [],
    this.initialInverted = false,
  });

  @override
  State<MaskEditorPage> createState() => _MaskEditorPageState();
}

class _MaskEditorPageState extends State<MaskEditorPage> {
  ui.Image? _decoded;
  bool _exporting = false;

  late List<MaskStroke> _strokes;
  final List<MaskStroke> _redoStack = [];
  List<Offset>? _activePoints;

  bool _erase = false;
  bool _inverted = false;
  bool _hideMask = false;
  double _brushRatio = 0.055; // 笔刷大小（相对短边比例）

  @override
  void initState() {
    super.initState();
    _strokes = List<MaskStroke>.from(widget.initialStrokes);
    _inverted = widget.initialInverted;
    _decodeImage();
  }

  @override
  void dispose() {
    _decoded?.dispose();
    super.dispose();
  }

  Future<void> _decodeImage() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _decoded = frame.image);
    } catch (_) {}
  }

  Offset _norm(Offset local, Size size) {
    final x = (local.dx / size.width).clamp(0.0, 1.0);
    final y = (local.dy / size.height).clamp(0.0, 1.0);
    return Offset(x, y);
  }

  void _onPanStart(DragStartDetails d, Size size) {
    if (_hideMask) return;
    setState(() {
      _redoStack.clear();
      _activePoints = [_norm(d.localPosition, size)];
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_hideMask || _activePoints == null) return;
    setState(() {
      _activePoints!.add(_norm(d.localPosition, size));
    });
  }

  void _onPanEnd() {
    final pts = _activePoints;
    if (pts == null || pts.isEmpty) return;
    setState(() {
      _strokes.add(MaskStroke(
        points: List<Offset>.from(pts),
        radiusRatio: _brushRatio,
        erase: _erase,
      ));
      _activePoints = null;
    });
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() {
      _redoStack.add(_strokes.removeLast());
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _strokes.add(_redoStack.removeLast());
    });
  }

  void _clear() {
    if (_strokes.isEmpty && !_inverted) return;
    setState(() {
      _strokes.clear();
      _redoStack.clear();
      _inverted = false;
    });
  }

  /// 导出标准黑白蒙版 PNG（白=重绘区，黑=保留区）
  Future<void> _apply() async {
    if (_exporting) return;
    if (_strokes.isEmpty && !_inverted) {
      Navigator.of(context).pop(
        const MaskEditResult(maskBytes: null, strokes: [], inverted: false),
      );
      return;
    }
    final img = _decoded;
    if (img == null) return;

    setState(() => _exporting = true);
    try {
      // 控制导出分辨率上限 1536，兼顾精度与速度
      var w = img.width;
      var h = img.height;
      final maxSide = w > h ? w : h;
      if (maxSide > 1536) {
        final s = 1536.0 / maxSide;
        w = (w * s).round().clamp(64, 1536);
        h = (h * s).round().clamp(64, 1536);
      }

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      );
      final size = Size(w.toDouble(), h.toDouble());

      // 背景底色：未反选时纯黑（保留），反选时纯白（重绘）
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = _inverted ? Colors.white : Colors.black,
      );

      // 在独立图层上绘制笔迹，保证橡皮擦只擦笔迹层
      canvas.saveLayer(Offset.zero & size, Paint());
      final fgColor = _inverted ? Colors.black : Colors.white;
      final shortSide = size.shortestSide;
      for (final st in _strokes) {
        final paint = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke
          ..strokeWidth = (st.radiusRatio * shortSide * 2).clamp(2.0, 600.0);
        if (st.erase) {
          paint
            ..blendMode = BlendMode.clear
            ..color = Colors.transparent;
        } else {
          paint.color = fgColor;
        }

        if (st.points.length == 1) {
          final p = Offset(
            st.points.first.dx * size.width,
            st.points.first.dy * size.height,
          );
          final fillPaint = Paint()
            ..style = PaintingStyle.fill
            ..blendMode = paint.blendMode
            ..color = paint.color;
          canvas.drawCircle(p, paint.strokeWidth / 2, fillPaint);
        } else if (st.points.length > 1) {
          final path = Path()
            ..moveTo(
              st.points.first.dx * size.width,
              st.points.first.dy * size.height,
            );
          for (var i = 1; i < st.points.length; i++) {
            path.lineTo(
              st.points[i].dx * size.width,
              st.points[i].dy * size.height,
            );
          }
          canvas.drawPath(path, paint);
        }
      }
      canvas.restore();

      final pic = recorder.endRecording();
      final outImg = await pic.toImage(w, h);
      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      pic.dispose();

      if (!mounted) return;
      Navigator.of(context).pop(MaskEditResult(
        maskBytes: bd?.buffer.asUint8List(),
        strokes: List<MaskStroke>.from(_strokes),
        inverted: _inverted,
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('生成蒙版失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final img = _decoded;
    final aspect = (img != null && img.height > 0)
        ? img.width / img.height
        : 0.75;

    return Scaffold(
      backgroundColor: const Color(0xFF141115),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1D181E),
        foregroundColor: Colors.white,
        title: const Text('涂抹蒙版（局部重绘）', style: TextStyle(fontSize: 15.5)),
        actions: [
          TextButton(
            onPressed: _exporting ? null : _apply,
            child: _exporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    '应用蒙版',
                    style: TextStyle(
                      color: Cat.blush,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFF1D181E),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Text(
              _inverted
                  ? '当前已反选：未涂抹的粉色区域将被重绘，已涂抹处保留原图'
                  : '粉色涂抹区域将被 AI 重绘，其余区域尽量保留原图',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ),
          Expanded(
            child: Center(
              child: img == null
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : Padding(
                      padding: const EdgeInsets.all(14),
                      child: AspectRatio(
                        aspectRatio: aspect,
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final size = Size(c.maxWidth, c.maxHeight);
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: GestureDetector(
                                onPanStart: (d) => _onPanStart(d, size),
                                onPanUpdate: (d) => _onPanUpdate(d, size),
                                onPanEnd: (_) => _onPanEnd(),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      widget.imageBytes,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                    if (!_hideMask)
                                      CustomPaint(
                                        painter: _MaskPreviewPainter(
                                          strokes: _strokes,
                                          activePoints: _activePoints,
                                          activeRadius: _brushRatio,
                                          activeErase: _erase,
                                          inverted: _inverted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF1D181E),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Text('笔刷',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: _brushRatio,
                          min: 0.015,
                          max: 0.16,
                          activeColor: Cat.rose,
                          onChanged: (v) => setState(() => _brushRatio = v),
                        ),
                      ),
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        child: Container(
                          width: (_brushRatio * 120).clamp(6.0, 22.0),
                          height: (_brushRatio * 120).clamp(6.0, 22.0),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _erase
                                ? Colors.white30
                                : Cat.rose.withValues(alpha: .75),
                            border: Border.all(color: Colors.white, width: 1),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      _toolChip(
                        icon: Icons.brush_rounded,
                        label: '画笔',
                        active: !_erase,
                        onTap: () => setState(() => _erase = false),
                      ),
                      _toolChip(
                        icon: Icons.auto_fix_off_rounded,
                        label: '橡皮',
                        active: _erase,
                        onTap: () => setState(() => _erase = true),
                      ),
                      _toolChip(
                        icon: Icons.undo_rounded,
                        label: '撤销',
                        enabled: _strokes.isNotEmpty,
                        onTap: _undo,
                      ),
                      _toolChip(
                        icon: Icons.redo_rounded,
                        label: '重做',
                        enabled: _redoStack.isNotEmpty,
                        onTap: _redo,
                      ),
                      _toolChip(
                        icon: Icons.invert_colors_rounded,
                        label: '反选',
                        active: _inverted,
                        onTap: () => setState(() => _inverted = !_inverted),
                      ),
                      _toolChip(
                        icon: _hideMask
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        label: _hideMask ? '显蒙版' : '看原图',
                        active: _hideMask,
                        onTap: () => setState(() => _hideMask = !_hideMask),
                      ),
                      _toolChip(
                        icon: Icons.delete_sweep_outlined,
                        label: '清空',
                        enabled: _strokes.isNotEmpty || _inverted,
                        onTap: _clear,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolChip({
    required IconData icon,
    required String label,
    bool active = false,
    bool enabled = true,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? Cat.roseDeep
                : Colors.white.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 4),
              Text(label,
                  style: const TextStyle(color: Colors.white, fontSize: 11.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MaskPreviewPainter extends CustomPainter {
  final List<MaskStroke> strokes;
  final List<Offset>? activePoints;
  final double activeRadius;
  final bool activeErase;
  final bool inverted;

  const _MaskPreviewPainter({
    required this.strokes,
    required this.activePoints,
    required this.activeRadius,
    required this.activeErase,
    required this.inverted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final overlayColor = const Color(0xFFFF4D8D).withValues(alpha: 0.48);
    canvas.saveLayer(Offset.zero & size, Paint());
    if (inverted) {
      canvas.drawRect(Offset.zero & size, Paint()..color = overlayColor);
    }

    final shortSide = size.shortestSide;

    void drawOne(List<Offset> pts, double radiusRatio, bool erase) {
      final isClear = inverted ? !erase : erase;
      final paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radiusRatio * shortSide * 2).clamp(2.0, 400.0);
      if (isClear) {
        paint
          ..blendMode = BlendMode.clear
          ..color = Colors.transparent;
      } else {
        paint.color = overlayColor;
      }

      if (pts.length == 1) {
        final p = Offset(pts.first.dx * size.width, pts.first.dy * size.height);
        canvas.drawCircle(
          p,
          paint.strokeWidth / 2,
          Paint()
            ..style = PaintingStyle.fill
            ..blendMode = paint.blendMode
            ..color = paint.color,
        );
      } else if (pts.length > 1) {
        final path = Path()
          ..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
        for (var i = 1; i < pts.length; i++) {
          path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
        }
        canvas.drawPath(path, paint);
      }
    }

    for (final st in strokes) {
      drawOne(st.points, st.radiusRatio, st.erase);
    }
    final active = activePoints;
    if (active != null && active.isNotEmpty) {
      drawOne(active, activeRadius, activeErase);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MaskPreviewPainter old) => true;
}
