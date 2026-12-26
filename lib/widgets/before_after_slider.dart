import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';

/// Upscayl 级 Before / After 拖动对比组件（v3.0.1 架构重构版）
/// - 底层支持 `InteractiveViewer` 同步双指/滚轮缩放与平移（两图严格像素对齐）
/// - 分割白线、44px 拖拽手柄、左上/右上角标全部悬浮在缩放层之外：
///   放大至 5× 平移查看细节时，拉杆与角标始终稳稳留在视口内，永不放大变形、永不飞出视口、永不抢手势！
/// - 支持长按画布瞬间切换查看「处理前原图」
class BeforeAfterSlider extends StatefulWidget {
  final Uint8List beforeBytes;
  final Uint8List afterBytes;
  final String beforeLabel;
  final String afterLabel;
  final bool enableZoom;

  const BeforeAfterSlider({
    super.key,
    required this.beforeBytes,
    required this.afterBytes,
    this.beforeLabel = '原图',
    this.afterLabel = '处理后',
    this.enableZoom = true,
  });

  @override
  State<BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<BeforeAfterSlider> {
  double _ratio = 0.5;
  bool _peekingBefore = false;
  final TransformationController _txCtl = TransformationController();

  @override
  void dispose() {
    _txCtl.dispose();
    super.dispose();
  }

  Widget _buildImageLayer(Uint8List bytes) {
    final img = SizedBox.expand(
      child: Image.memory(
        bytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ),
    );
    if (!widget.enableZoom) return img;
    return IgnorePointer(
      child: ValueListenableBuilder<Matrix4>(
        valueListenable: _txCtl,
        builder: (_, matrix, child) => Transform(
          transform: matrix,
          child: child,
        ),
        child: img,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 400.0;
        final dividerX = (w * _ratio).clamp(0.0, w);

        Widget baseContent = Stack(
          fit: StackFit.expand,
          children: [
            // 底层：处理后（After）—— 通过 InteractiveViewer 驱动共享变换矩阵
            if (widget.enableZoom)
              InteractiveViewer(
                transformationController: _txCtl,
                minScale: 1.0,
                maxScale: 5.0,
                child: SizedBox.expand(
                  child: Image.memory(
                    _peekingBefore ? widget.beforeBytes : widget.afterBytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                ),
              )
            else
              Image.memory(
                _peekingBefore ? widget.beforeBytes : widget.afterBytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),

            // 上层视口裁剪：处理前（Before，左侧 0..ratio），与底层共享同一变换矩阵
            if (!_peekingBefore)
              IgnorePointer(
                child: ClipRect(
                  clipper: _LeftSplitClipper(_ratio),
                  child: _buildImageLayer(widget.beforeBytes),
                ),
              ),
          ],
        );

        return ClipRect(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPressStart: (_) => setState(() => _peekingBefore = true),
            onLongPressEnd: (_) => setState(() => _peekingBefore = false),
            onLongPressCancel: () => setState(() => _peekingBefore = false),
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.hardEdge,
                children: [
                  baseContent,

                  // 左上角 / 右上角固定角标（不随缩放放大飞出）
                  Positioned(
                    left: 10,
                    top: 10,
                    child: IgnorePointer(
                      child: _badge(
                        _peekingBefore
                            ? '${widget.beforeLabel}（长按预览）'
                            : widget.beforeLabel,
                      ),
                    ),
                  ),
                  if (!_peekingBefore)
                    Positioned(
                      right: 10,
                      top: 10,
                      child: IgnorePointer(child: _badge(widget.afterLabel)),
                    ),

                  // 悬浮在缩放层之外的分割线与 44px 宽容拖拽热区（中心严格对齐 dividerX）
                  if (!_peekingBefore)
                    Positioned(
                      left: dividerX - 22,
                      top: 0,
                      bottom: 0,
                      width: 44,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragUpdate: (d) {
                            if (w <= 0) return;
                            setState(() {
                              _ratio = (_ratio + d.delta.dx / w).clamp(0.02, 0.98);
                            });
                          },
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 4,
                                color: Colors.black.withValues(alpha: 0.45),
                              ),
                              Container(
                                width: 2,
                                color: Colors.white.withValues(alpha: 0.95),
                              ),
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    width: 1.6,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.compare_arrows_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _badge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.58),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  final double ratio;
  _LeftSplitClipper(this.ratio);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * ratio, size.height);

  @override
  bool shouldReclip(_LeftSplitClipper old) => old.ratio != ratio;
}
