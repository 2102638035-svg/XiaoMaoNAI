import 'package:material_ui/material_ui.dart';

/// NovelAI V4 / V4.5 原生 5×5 可视化角色站位棋盘
/// 格点坐标对应 0.1 / 0.3 / 0.5 / 0.7 / 0.9（A1..E5）
class CharPositionGrid extends StatelessWidget {
  final double x;
  final double y;
  final bool autoPos;
  final void Function(double x, double y, bool autoPos) onChanged;

  const CharPositionGrid({
    super.key,
    required this.x,
    required this.y,
    required this.autoPos,
    required this.onChanged,
  });

  static const List<double> _stops = [0.1, 0.3, 0.5, 0.7, 0.9];
  static const List<String> _cols = ['A', 'B', 'C', 'D', 'E'];

  int _nearest(double v) {
    int best = 2;
    double bestD = 999;
    for (int i = 0; i < _stops.length; i++) {
      final d = (v - _stops[i]).abs();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colIdx = _nearest(x);
    final rowIdx = _nearest(y);
    final label = autoPos ? 'AI 自动站位' : '${_cols[colIdx]}${rowIdx + 1} (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.grid_on_rounded, size: 13, color: cs.primary),
            const SizedBox(width: 4),
            Text(
              '站位：$label',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: cs.onSurface.withValues(alpha: 0.8),
              ),
            ),
            const Spacer(),
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => onChanged(x, y, !autoPos),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: autoPos
                      ? cs.primary.withValues(alpha: 0.16)
                      : cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: autoPos
                        ? cs.primary.withValues(alpha: 0.6)
                        : cs.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  autoPos ? 'AI 自动 ✓' : '自定义格点',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: autoPos ? cs.primary : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (!autoPos) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: List.generate(5, (r) {
                return Row(
                  children: List.generate(5, (c) {
                    final active = r == rowIdx && c == colIdx;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => onChanged(_stops[c], _stops[r], false),
                          child: Container(
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active
                                  ? cs.primary
                                  : cs.surface.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: active
                                    ? cs.primary
                                    : cs.outlineVariant.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              '${_cols[c]}${r + 1}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? cs.onPrimary
                                    : cs.onSurfaceVariant.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                );
              }),
            ),
          ),
        ],
      ],
    );
  }
}
