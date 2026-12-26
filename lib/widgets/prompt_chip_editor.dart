import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../tagdict.dart';
import '../utils/prompt_tools.dart';
import '../utils/tag_translator.dart';

/// 可视化提示词 Tag 芯片编辑器（v3.0.2 双语翻译 + 实时推荐词联想版）
/// - 每个芯片自动显示本地词典中文翻译，未命中时自动在线翻译兜底
/// - 输入新词条时实时弹出 Tag 推荐联想条（支持中文搜英文 / 英文搜中文）
/// - 点击芯片弹出快捷权重滑块（`-2.0 ~ 3.0`）、左右移位、静音、删除
class PromptChipEditor extends StatefulWidget {
  final String text;
  final ValueChanged<String> onChanged;
  final double maxHeight;
  final bool showWildcardHint;

  const PromptChipEditor({
    super.key,
    required this.text,
    required this.onChanged,
    this.maxHeight = 175,
    this.showWildcardHint = false,
  });

  @override
  State<PromptChipEditor> createState() => _PromptChipEditorState();
}

class _PromptChipEditorState extends State<PromptChipEditor> {
  late List<PromptToken> _tokens;
  final _addCtl = TextEditingController();
  final _addFocus = FocusNode();

  // 中文翻译映射（token.text -> 中文释义）
  final Map<String, String> _cnMap = <String, String>{};

  // 新词条输入框的实时推荐联想
  List<Map<String, dynamic>> _sugs = const [];
  Timer? _sugDebounce;
  int _sugSeq = 0;

  @override
  void initState() {
    super.initState();
    _tokens = PromptTools.parseTokens(widget.text);
    _addCtl.addListener(_onAddInputChanged);
    _translateAll();
  }

  @override
  void didUpdateWidget(covariant PromptChipEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text.trim().isEmpty && _tokens.isNotEmpty) {
      _tokens = [];
      return;
    }
    if (oldWidget.text != widget.text &&
        widget.text != PromptTools.serializeTokens(_tokens)) {
      _tokens = PromptTools.parseTokens(widget.text);
      _translateAll();
    }
  }

  @override
  void dispose() {
    _sugDebounce?.cancel();
    _addCtl.removeListener(_onAddInputChanged);
    _addCtl.dispose();
    _addFocus.dispose();
    super.dispose();
  }

  void _translateAll() {
    for (final tok in _tokens) {
      final raw = tok.text.trim();
      if (raw.isEmpty || _cnMap.containsKey(raw)) continue;
      final cached = TagTranslator.peek(raw);
      if (cached != null) {
        _cnMap[raw] = cached;
        continue;
      }
      TagTranslator.translate(raw).then((cn) {
        if (!mounted) return;
        if (_cnMap[raw] != cn) {
          setState(() => _cnMap[raw] = cn);
        }
      });
    }
  }

  void _onAddInputChanged() {
    _sugDebounce?.cancel();
    final q = _addCtl.text.trim();
    if (q.isEmpty) {
      if (_sugs.isNotEmpty) setState(() => _sugs = const []);
      return;
    }
    // 如果用户在输入通配符/随机分支，不弹词典推荐
    if (q.startsWith('__') || q.startsWith('{')) {
      if (_sugs.isNotEmpty) setState(() => _sugs = const []);
      return;
    }
    final seq = ++_sugSeq;
    _sugDebounce = Timer(const Duration(milliseconds: 160), () async {
      try {
        final list = await TagDictService.suggest(q, limit: 12);
        if (!mounted || seq != _sugSeq) return;
        setState(() => _sugs = list);
      } catch (_) {
        if (!mounted || seq != _sugSeq) return;
        setState(() => _sugs = const []);
      }
    });
  }

  void _emit() {
    widget.onChanged(PromptTools.serializeTokens(_tokens));
  }

  Color _catColor(PromptCategory c, ColorScheme cs) {
    switch (c) {
      case PromptCategory.artist:
        return const Color(0xFFAB68FF);
      case PromptCategory.character:
        return const Color(0xFF3FA9F5);
      case PromptCategory.quality:
        return const Color(0xFF34C77B);
      case PromptCategory.action:
        return const Color(0xFFF5A623);
      case PromptCategory.wildcard:
        return const Color(0xFFFF5E99);
      case PromptCategory.general:
        return cs.onSurfaceVariant;
    }
  }

  Future<void> _openTokenDialog(int idx) async {
    final tok = _tokens[idx];
    final textCtl = TextEditingController(text: tok.text);
    final cn = _cnMap[tok.text.trim()] ?? '';
    double w = tok.weight.clamp(-5.0, 5.0);
    String fmtW(double v) =>
        v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    final weightCtl = TextEditingController(text: fmtW(w));
    bool muted = tok.muted;

    void syncWeight(void Function(void Function()) setD, double next) {
      final clamped = double.parse(next.clamp(-5.0, 5.0).toStringAsFixed(2));
      setD(() {
        w = clamped;
        final s = fmtW(clamped);
        weightCtl.value = TextEditingValue(
          text: s,
          selection: TextSelection.collapsed(offset: s.length),
        );
      });
    }

    void applyEdits() {
      final parsedW = double.tryParse(weightCtl.text.trim());
      if (parsedW != null && parsedW.isFinite) {
        w = double.parse(parsedW.clamp(-5.0, 5.0).toStringAsFixed(2));
      }
      final nt = textCtl.text.trim();
      if (nt.isEmpty) {
        _tokens.removeAt(idx);
      } else {
        tok.text = nt;
        tok.weight = w;
        tok.muted = muted;
      }
    }

    void moveAndClose(BuildContext ctx, int targetIdx) {
      setState(() {
        applyEdits();
        if (idx < _tokens.length) {
          final t = _tokens.removeAt(idx);
          final clampedTarget = targetIdx.clamp(0, _tokens.length);
          _tokens.insert(clampedTarget, t);
        }
      });
      _translateAll();
      _emit();
      Navigator.pop(ctx);
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('调整词条与权重'),
                if (cn.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    '中文释义：$cn',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: cs.primary,
                    ),
                  ),
                ],
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: textCtl,
                    decoration: const InputDecoration(
                      labelText: '词条内容',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text(
                        '权重',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 10),
                      IconButton.outlined(
                        onPressed: () => syncWeight(setD, w - 0.05),
                        tooltip: '-0.05',
                        icon: const Icon(Icons.remove_rounded, size: 16),
                        constraints:
                            const BoxConstraints(minWidth: 34, minHeight: 34),
                        padding: EdgeInsets.zero,
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 72,
                        child: TextField(
                          controller: weightCtl,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 6, vertical: 8),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            final pv = double.tryParse(v.trim());
                            if (pv != null && pv.isFinite) {
                              w = pv.clamp(-5.0, 5.0);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.outlined(
                        onPressed: () => syncWeight(setD, w + 0.05),
                        tooltip: '+0.05',
                        icon: const Icon(Icons.add_rounded, size: 16),
                        constraints:
                            const BoxConstraints(minWidth: 34, minHeight: 34),
                        padding: EdgeInsets.zero,
                      ),
                      const Spacer(),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => syncWeight(setD, 1.0),
                        child: const Text('重置', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed:
                            idx > 0 ? () => moveAndClose(ctx, 0) : null,
                        icon: const Icon(Icons.first_page_rounded, size: 15),
                        label: const Text('最前', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed:
                            idx > 0 ? () => moveAndClose(ctx, idx - 1) : null,
                        icon: const Icon(Icons.chevron_left_rounded, size: 15),
                        label: const Text('左移', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: idx < _tokens.length - 1
                            ? () => moveAndClose(ctx, idx + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded, size: 15),
                        label: const Text('右移', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: idx < _tokens.length - 1
                            ? () => moveAndClose(ctx, _tokens.length - 1)
                            : null,
                        icon: const Icon(Icons.last_page_rounded, size: 15),
                        label: const Text('最后', style: TextStyle(fontSize: 12)),
                      ),
                      FilterChip(
                        label: Text(
                          muted ? '已停用' : '停用',
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: muted,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setD(() => muted = v),
                        selectedColor: cs.errorContainer,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '提示：开启「停用」后该词条本次出图不生效，但会保留在列表里方便随时恢复。',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setState(() => _tokens.removeAt(idx));
                  _emit();
                  Navigator.pop(ctx);
                },
                child: Text('删除', style: TextStyle(color: cs.error)),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () {
                  setState(applyEdits);
                  _translateAll();
                  _emit();
                  Navigator.pop(ctx);
                },
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      textCtl.dispose();
      weightCtl.dispose();
    });
  }

  void _addNew([String? overrideTag, String? knownCn]) {
    final s = (overrideTag ?? _addCtl.text).trim();
    if (s.isEmpty) return;
    final parsed = PromptTools.parseTokens(s);
    if (parsed.isEmpty) return;
    setState(() {
      _tokens.addAll(parsed);
      if (knownCn != null && knownCn.isNotEmpty && parsed.length == 1) {
        _cnMap[parsed.first.text.trim()] = knownCn;
      }
      _addCtl.clear();
      _sugs = const [];
    });
    _translateAll();
    _emit();
    _addFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_tokens.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '还没有词条，可在下方输入英文或中文搜索添加，或切回文本模式粘贴提示词',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(_tokens.length, (i) {
                  final tok = _tokens[i];
                  final color = _catColor(tok.category, cs);
                  final hasW = (tok.weight - 1.0).abs() >= 0.01;
                  final cn = _cnMap[tok.text.trim()] ?? '';
                  return InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => _openTokenDialog(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: tok.muted
                            ? cs.surfaceContainerHighest
                                .withValues(alpha: 0.35)
                            : color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: tok.muted
                              ? cs.outlineVariant.withValues(alpha: 0.35)
                              : color.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (tok.category == PromptCategory.wildcard) ...[
                            Icon(Icons.shuffle_rounded,
                                size: 12, color: color),
                            const SizedBox(width: 4),
                          ],
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 185),
                            child: Text(
                              tok.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                decoration: tok.muted
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: tok.muted
                                    ? cs.onSurfaceVariant
                                        .withValues(alpha: 0.5)
                                    : cs.onSurface,
                              ),
                            ),
                          ),
                          if (cn.isNotEmpty) ...[
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 110),
                              child: Text(
                                cn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w400,
                                  decoration: tok.muted
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: tok.muted
                                      ? cs.onSurfaceVariant
                                          .withValues(alpha: 0.35)
                                      : cs.onSurfaceVariant
                                          .withValues(alpha: 0.82),
                                ),
                              ),
                            ),
                          ],
                          if (hasW && !tok.muted) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${tok.weight.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: color,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () {
                              setState(() => _tokens.removeAt(i));
                              _emit();
                            },
                            child: Icon(
                              Icons.close_rounded,
                              size: 13,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        // 实时推荐词联想条（紧贴输入框上方，手机/PC 均一眼可见且不挡键盘）
        if (_sugs.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _sugs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final it = _sugs[idx];
                final tag = (it['tag'] ?? '').toString();
                final cn = (it['cn'] ?? '').toString();
                return InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => _addNew(tag, cn),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.38),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tag,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                        if (cn.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Text(
                            cn,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _addCtl,
                focusNode: _addFocus,
                onSubmitted: (_) => _addNew(),
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: widget.showWildcardHint
                      ? '输入中/英文搜词，或 {A|B} / __通配符__ 回车添加…'
                      : '输入英文或中文搜索添加词条…',
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 6),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () => _addNew(),
              child: const Text('添加', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ],
    );
  }
}
