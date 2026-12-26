import 'dart:async';
import 'package:material_ui/material_ui.dart';

/// 单步聚光灯新手引导配置
class TourStep {
  final String title;
  final String body;
  final GlobalKey? targetKey;
  final IconData icon;
  final String? actionLabel;
  final FutureOr<void> Function()? onAction;
  final FutureOr<void> Function()? onEnter;
  final double holePadding;
  final double holeRadius;

  const TourStep({
    required this.title,
    required this.body,
    required this.icon,
    this.targetKey,
    this.actionLabel,
    this.onAction,
    this.onEnter,
    this.holePadding = 6,
    this.holeRadius = 14,
  });
}

/// 游戏级聚光灯分步新手引导（Spotlight Walkthrough）
/// - 全屏半透明遮罩 + 精准挖空高亮当前目标真实控件 + 呼吸微光边框
/// - 每步切换前自动将目标滚动进视口
/// - 引导气泡智能避让（目标在上半屏放下方，在下半屏放上方），永不遮挡目标
class SpotlightTour {
  static Future<void> run(
    BuildContext context, {
    required List<TourStep> steps,
    VoidCallback? onFinish,
  }) async {
    if (steps.isEmpty) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: '新手引导',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => _SpotlightTourOverlay(
        steps: steps,
        onFinish: () {
          Navigator.of(ctx).pop();
          onFinish?.call();
        },
      ),
    );
  }
}

class _SpotlightTourOverlay extends StatefulWidget {
  final List<TourStep> steps;
  final VoidCallback onFinish;

  const _SpotlightTourOverlay({
    required this.steps,
    required this.onFinish,
  });

  @override
  State<_SpotlightTourOverlay> createState() => _SpotlightTourOverlayState();
}

class _SpotlightTourOverlayState extends State<_SpotlightTourOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _index = 0;
  Rect? _holeRect;
  bool _actionRunning = false;
  late final AnimationController _pulseCtl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseCtl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareStep(0));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseCtl.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureTarget();
    });
  }

  Future<void> _prepareStep(int idx) async {
    if (!mounted) return;
    setState(() {
      _index = idx;
      _holeRect = null;
    });
    final step = widget.steps[idx];
    if (step.onEnter != null) {
      try {
        await step.onEnter!();
      } catch (_) {}
    }
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    final keyCtx = step.targetKey?.currentContext;
    if (keyCtx != null && keyCtx.mounted) {
      try {
        await Scrollable.ensureVisible(
          keyCtx,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: 0.45,
        );
      } catch (_) {}
    }
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (mounted) _measureTarget();
  }

  void _measureTarget() {
    final step = widget.steps[_index];
    final keyCtx = step.targetKey?.currentContext;
    if (keyCtx == null || !keyCtx.mounted) {
      if (_holeRect != null) setState(() => _holeRect = null);
      return;
    }
    final ro = keyCtx.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) {
      if (_holeRect != null) setState(() => _holeRect = null);
      return;
    }
    final offset = ro.localToGlobal(Offset.zero);
    final pad = step.holePadding;
    final raw = Rect.fromLTWH(
      offset.dx - pad,
      offset.dy - pad,
      ro.size.width + pad * 2,
      ro.size.height + pad * 2,
    );
    final screen = MediaQuery.sizeOf(context);
    final clamped = Rect.fromLTRB(
      raw.left.clamp(4.0, screen.width - 4.0),
      raw.top.clamp(4.0, screen.height - 4.0),
      raw.right.clamp(4.0, screen.width - 4.0),
      raw.bottom.clamp(4.0, screen.height - 4.0),
    );
    setState(() => _holeRect = clamped);
  }

  void _next() {
    if (_index + 1 >= widget.steps.length) {
      widget.onFinish();
    } else {
      _prepareStep(_index + 1);
    }
  }

  void _prev() {
    if (_index > 0) _prepareStep(_index - 1);
  }

  Future<void> _runAction() async {
    final step = widget.steps[_index];
    if (step.onAction == null || _actionRunning) return;
    setState(() => _actionRunning = true);
    try {
      await step.onAction!();
      if (mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (mounted) _measureTarget();
      }
    } finally {
      if (mounted) setState(() => _actionRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final step = widget.steps[_index];
    final isLast = _index == widget.steps.length - 1;
    final cardMaxW = (size.width - 28).clamp(260.0, 390.0);

    // 智能决定引导气泡放上方还是下方，避免遮挡聚光灯区域
    double? topPos;
    double? bottomPos;
    if (_holeRect == null) {
      topPos = null;
      bottomPos = null;
    } else {
      final spaceBelow = size.height - pad.bottom - _holeRect!.bottom;
      final spaceAbove = _holeRect!.top - pad.top;
      if (spaceBelow >= 235 || spaceBelow >= spaceAbove) {
        topPos = (_holeRect!.bottom + 14).clamp(
          pad.top + 16,
          (size.height - pad.bottom - 230).clamp(pad.top + 16, size.height),
        );
      } else {
        bottomPos = (size.height - _holeRect!.top + 14).clamp(
          pad.bottom + 16,
          (size.height - pad.top - 230).clamp(pad.bottom + 16, size.height),
        );
      }
    }

    // 水平居中对齐目标中心，但不超出屏幕左右边距
    double leftPos = (size.width - cardMaxW) / 2;
    if (_holeRect != null) {
      final ideal = _holeRect!.center.dx - cardMaxW / 2;
      leftPos = ideal.clamp(14.0, (size.width - cardMaxW - 14.0).clamp(14.0, size.width));
    }

    final card = Material(
      color: Colors.transparent,
      child: Container(
        width: cardMaxW,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: const Color(0xFF141824).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF34D399).withValues(alpha: 0.45),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFF34D399).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: const Color(0xFF34D399).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Icon(step.icon, size: 17, color: const Color(0xFF6EE7B7)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    step.title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${_index + 1} / ${widget.steps.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              step.body,
              style: TextStyle(
                fontSize: 12.8,
                height: 1.55,
                color: Colors.white.withValues(alpha: 0.86),
              ),
            ),
            if (step.actionLabel != null && step.onAction != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    foregroundColor: const Color(0xFF6EE7B7),
                    side: BorderSide(
                      color: const Color(0xFF34D399).withValues(alpha: 0.55),
                    ),
                    backgroundColor: const Color(0xFF34D399).withValues(alpha: 0.10),
                  ),
                  onPressed: _actionRunning ? null : _runAction,
                  icon: const Icon(Icons.touch_app_outlined, size: 15),
                  label: Text(
                    _actionRunning ? '正在演示…' : step.actionLabel!,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: Colors.white.withValues(alpha: 0.6),
                  ),
                  onPressed: widget.onFinish,
                  child: const Text('跳过', style: TextStyle(fontSize: 12)),
                ),
                const Spacer(),
                if (_index > 0) ...[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                    ),
                    onPressed: _prev,
                    child: const Text('上一步', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0B0E17),
                  ),
                  onPressed: _next,
                  child: Text(
                    isLast ? '完成引导' : '下一步',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _pulseCtl,
            builder: (_, _) => CustomPaint(
              painter: _SpotlightPainter(
                hole: _holeRect,
                radius: step.holeRadius,
                pulse: _pulseCtl.value,
              ),
            ),
          ),
        ),
        if (_holeRect == null)
          Center(child: Padding(padding: const EdgeInsets.all(16), child: card))
        else
          Positioned(
            left: leftPos,
            top: topPos,
            bottom: bottomPos,
            child: card,
          ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? hole;
  final double radius;
  final double pulse;

  _SpotlightPainter({
    required this.hole,
    required this.radius,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final maskPaint = Paint()..color = Colors.black.withValues(alpha: 0.72);
    if (hole == null) {
      canvas.drawPath(full, maskPaint);
      return;
    }
    final rr = RRect.fromRectAndRadius(hole!, Radius.circular(radius));
    final holePath = Path()..addRRect(rr);
    final diff = Path.combine(PathOperation.difference, full, holePath);
    canvas.drawPath(diff, maskPaint);

    // 呼吸发光外框
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 + pulse * 1.4
      ..color = Color.lerp(
        const Color(0xFF34D399).withValues(alpha: 0.85),
        const Color(0xFF38BDF8).withValues(alpha: 0.95),
        pulse,
      )!;
    canvas.drawRRect(rr.inflate(1.5), glowPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter old) =>
      old.hole != hole || old.pulse != pulse || old.radius != radius;
}
