import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'store.dart';
import 'theme.dart';

/// Krea 风格深色氛围光背景层（微光渐变 + 柔和点阵，零卡顿）
class StudioBackdrop extends StatelessWidget {
  final Widget child;
  const StudioBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF090A0F)),
        IgnorePointer(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.75, -0.82),
                radius: 1.05,
                colors: [Color(0x3D386EC4), Colors.transparent],
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.85, 0.78),
                radius: 1.0,
                colors: [Color(0x337649B8), Colors.transparent],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 光学毛玻璃容器（BackdropFilter + 1px 顶高光细边）
class StudioGlass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final Color? color;
  final Border? border;

  const StudioGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.blur = 24,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? const Color(0x9E14161E),
            borderRadius: BorderRadius.circular(radius),
            border: border ??
                Border.all(
                  color: Colors.white.withValues(alpha: 0.13),
                  width: 1,
                ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 一键即时切换「Studio 毛玻璃 ↔ 经典原版」胶囊按钮
class StudioSwitchButton extends StatelessWidget {
  final bool compact;
  const StudioSwitchButton({super.key, this.compact = false});

  Future<void> _toggle(BuildContext context) async {
    final next = !appStudioUi.value;
    await Store.setStudioUi(next);
    appStudioUi.value = next;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(next ? '已切换至 Studio 光学毛玻璃界面' : '已切回经典原版界面'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appStudioUi,
      builder: (context, studio, _) {
        if (compact) {
          return Tooltip(
            message: studio ? '切回经典原版 UI' : '体验 Studio 毛玻璃 UI',
            child: InkWell(
              onTap: () => _toggle(context),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: studio
                      ? Colors.white.withValues(alpha: 0.10)
                      : Cat.blushSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: studio
                        ? Colors.white.withValues(alpha: 0.18)
                        : Cat.line,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      studio
                          ? Icons.palette_outlined
                          : Icons.blur_on_rounded,
                      size: 18,
                      color: studio ? Colors.white : Cat.roseDeep,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      studio ? '经典版' : 'Studio',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: studio
                            ? Colors.white.withValues(alpha: 0.85)
                            : Cat.roseDeep,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return InkWell(
          onTap: () => _toggle(context),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: studio
                  ? Colors.white.withValues(alpha: 0.12)
                  : Cat.blushSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: studio
                    ? Colors.white.withValues(alpha: 0.22)
                    : Cat.line,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  studio ? Icons.undo_rounded : Icons.auto_awesome_rounded,
                  size: 14,
                  color: studio ? Colors.white : Cat.roseDeep,
                ),
                const SizedBox(width: 5),
                Text(
                  studio ? '切回经典版' : 'Studio 界面',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: studio ? Colors.white : Cat.roseDeep,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
