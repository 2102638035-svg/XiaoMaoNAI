import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../nai_client.dart';
import '../pages/own_nai_page.dart';
import '../store.dart';
import '../theme.dart';

/// NovelAI 官方账号实时额度快照
class NaiQuotaSnapshot {
  final bool loading;
  final bool hasToken;
  final bool ok;
  final String tier;
  final int? anlas;
  final int? v5Percent;
  final int? v5RefillSec;
  final String error;
  final DateTime? updatedAt;

  const NaiQuotaSnapshot({
    this.loading = false,
    this.hasToken = false,
    this.ok = false,
    this.tier = '',
    this.anlas,
    this.v5Percent,
    this.v5RefillSec,
    this.error = '',
    this.updatedAt,
  });

  NaiQuotaSnapshot copyWith({
    bool? loading,
    bool? hasToken,
    bool? ok,
    String? tier,
    int? anlas,
    int? v5Percent,
    int? v5RefillSec,
    String? error,
    DateTime? updatedAt,
  }) {
    return NaiQuotaSnapshot(
      loading: loading ?? this.loading,
      hasToken: hasToken ?? this.hasToken,
      ok: ok ?? this.ok,
      tier: tier ?? this.tier,
      anlas: anlas ?? this.anlas,
      v5Percent: v5Percent ?? this.v5Percent,
      v5RefillSec: v5RefillSec ?? this.v5RefillSec,
      error: error ?? this.error,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// 全局实时额度状态管理器
class NaiQuotaStore {
  static final ValueNotifier<NaiQuotaSnapshot> notifier =
      ValueNotifier<NaiQuotaSnapshot>(const NaiQuotaSnapshot());

  static bool _inFlight = false;

  static Future<void> refresh({bool force = false}) async {
    final tk = Store.naiToken.trim();
    if (tk.isEmpty) {
      notifier.value = const NaiQuotaSnapshot(hasToken: false);
      return;
    }
    if (ownApiMode.value) return;
    if (_inFlight) return;
    final cur = notifier.value;
    if (!force &&
        cur.ok &&
        cur.updatedAt != null &&
        DateTime.now().difference(cur.updatedAt!) < const Duration(seconds: 20)) {
      return;
    }

    _inFlight = true;
    notifier.value = cur.copyWith(loading: true, hasToken: true, error: '');
    try {
      final r = await NaiClient.checkToken(
        tk,
        accountBase: Store.naiAccountBase,
        imageBase: Store.naiImageBase,
      );
      if (r['ok'] == true) {
        notifier.value = NaiQuotaSnapshot(
          loading: false,
          hasToken: true,
          ok: true,
          tier: (r['tier'] ?? '').toString(),
          anlas: r['anlas'] as int?,
          v5Percent: r['v5Percent'] as int?,
          v5RefillSec: r['v5RefillSec'] as int?,
          error: '',
          updatedAt: DateTime.now(),
        );
      } else {
        notifier.value = NaiQuotaSnapshot(
          loading: false,
          hasToken: true,
          ok: false,
          error: (r['message'] ?? '查询失败').toString(),
          updatedAt: DateTime.now(),
        );
      }
    } catch (e) {
      notifier.value = NaiQuotaSnapshot(
        loading: false,
        hasToken: true,
        ok: false,
        error: '$e',
        updatedAt: DateTime.now(),
      );
    } finally {
      _inFlight = false;
    }
  }
}

/// 首页顶部显眼位置的实时 Anlas 余额 + V5 免费额度条（仅官方 Token 模式显示）
class NaiQuotaBanner extends StatefulWidget {
  final bool studio;
  const NaiQuotaBanner({super.key, this.studio = false});

  @override
  State<NaiQuotaBanner> createState() => _NaiQuotaBannerState();
}

class _NaiQuotaBannerState extends State<NaiQuotaBanner> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => NaiQuotaStore.refresh());
  }

  String _fmtRefill(int? sec) {
    if (sec == null || sec <= 0) return '';
    if (sec < 60) return '${sec}s后+1%';
    final m = (sec / 60).ceil();
    return '${m}m后+1%';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ownApiMode,
      builder: (_, ownOn, _) {
        if (ownOn) return const SizedBox.shrink();
        return ValueListenableBuilder<NaiQuotaSnapshot>(
          valueListenable: NaiQuotaStore.notifier,
          builder: (_, q, _) {
            final isStudio = widget.studio;
            final bg = isStudio
                ? const Color(0x66121520)
                : Cat.card;
            final border = isStudio
                ? Colors.white.withValues(alpha: 0.14)
                : Cat.line;
            final textPrimary = isStudio ? Colors.white : Cat.ink;
            final textSub = isStudio ? const Color(0xFF9CA3B5) : Cat.muted;

            // 未配置 Token 时的显眼引导条
            if (!q.hasToken && Store.naiToken.trim().isEmpty) {
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const OwnNaiPage()),
                  );
                  NaiQuotaStore.refresh(force: true);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Cat.roseDeep.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.key_rounded, size: 16, color: Cat.roseDeep),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '尚未配置 NovelAI 官方 Token · 点击填写后实时显示 Anlas 与 V5 额度',
                          style: TextStyle(fontSize: 12, color: textPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: Cat.roseDeep),
                    ],
                  ),
                ),
              );
            }

            final v5 = q.v5Percent;
            final v5Color = v5 == null
                ? textSub
                : (v5 >= 50
                    ? const Color(0xFF34D399)
                    : (v5 >= 20
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFFF87171)));
            final refillHint =
                (v5 != null && v5 < 100) ? _fmtRefill(q.v5RefillSec) : '';

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  // 订阅徽章
                  if (q.tier.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Cat.roseDeep.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: Cat.roseDeep.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        q.tier,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isStudio ? const Color(0xFFFDA4AF) : Cat.roseDeep,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],

                  if (q.ok) ...[
                    // Anlas 余额
                    const Icon(Icons.bolt_rounded,
                        size: 15, color: Color(0xFFFBBF24)),
                    const SizedBox(width: 3),
                    Text(
                      'Anlas ',
                      style: TextStyle(fontSize: 11.5, color: textSub),
                    ),
                    Text(
                      q.anlas != null ? '${q.anlas}' : '--',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),

                    const SizedBox(width: 14),

                    // V5 免费额度进度条
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            'V5额度',
                            style: TextStyle(fontSize: 11.5, color: textSub),
                          ),
                          const SizedBox(width: 6),
                          if (v5 != null) ...[
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: v5 / 100.0,
                                  minHeight: 6,
                                  backgroundColor:
                                      textSub.withValues(alpha: 0.2),
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(v5Color),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$v5%',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: v5Color,
                              ),
                            ),
                            if (refillHint.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              Text(
                                refillHint,
                                style: TextStyle(fontSize: 10, color: textSub),
                              ),
                            ],
                          ] else
                            Text(
                              '--',
                              style: TextStyle(fontSize: 12, color: textSub),
                            ),
                        ],
                      ),
                    ),
                  ] else if (q.loading) ...[
                    Expanded(
                      child: Text(
                        '正在查询 NovelAI Anlas 与 V5 额度…',
                        style: TextStyle(fontSize: 12, color: textSub),
                      ),
                    ),
                  ] else ...[
                    Icon(Icons.warning_amber_rounded,
                        size: 15, color: Cat.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        q.error.isNotEmpty ? q.error : '点击右侧刷新查询额度',
                        style: TextStyle(fontSize: 11.5, color: Cat.danger),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],

                  const SizedBox(width: 6),
                  // 刷新按钮
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: q.loading
                        ? null
                        : () => NaiQuotaStore.refresh(force: true),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: q.loading
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: textSub,
                              ),
                            )
                          : Icon(Icons.refresh_rounded,
                              size: 16, color: textSub),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
