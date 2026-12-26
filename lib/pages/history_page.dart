import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../store.dart';
import '../theme.dart';

/// 本地出图历史页（纯本地持久化，与本地图库双向联动，零联网）
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final _searchCtl = TextEditingController();
  List<Map<String, dynamic>> _all = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
    localHistoryRev.addListener(_load);
    focusHistoryPrompt.addListener(_onFocusPrompt);
  }

  @override
  void dispose() {
    localHistoryRev.removeListener(_load);
    focusHistoryPrompt.removeListener(_onFocusPrompt);
    _searchCtl.dispose();
    super.dispose();
  }

  void _onFocusPrompt() {
    final p = focusHistoryPrompt.value.trim();
    if (p.isEmpty) return;
    focusHistoryPrompt.value = '';
    final kw = p.length > 36 ? p.substring(0, 36) : p;
    _searchCtl.text = kw;
    setState(() => _query = kw.toLowerCase());
  }

  void _load() {
    if (!mounted) return;
    setState(() => _all = Store.localHistory);
  }

  List<Map<String, dynamic>> get _filtered {
    if (_query.isEmpty) return _all;
    return _all.where((e) {
      final p = (e['prompt'] ?? '').toString().toLowerCase();
      final n = (e['negative'] ?? '').toString().toLowerCase();
      final m = (e['model'] ?? '').toString().toLowerCase();
      return p.contains(_query) || n.contains(_query) || m.contains(_query);
    }).toList();
  }

  void _applyToGen(Map<String, dynamic> it) {
    pendingParams.value = Map<String, dynamic>.from(it);
    shellTab.value = 0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已回填参数并切到出图页')));
  }

  void _locateInGallery(String path) {
    if (path.isEmpty) return;
    focusGalleryUrl.value = path;
    shellTab.value = 1;
  }

  Future<void> _deleteAt(int indexInAll) async {
    final list = Store.localHistory;
    if (indexInAll >= 0 && indexInAll < list.length) {
      list.removeAt(indexInAll);
      await Store.setLocalHistory(list);
      _load();
    }
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        title: const Text('清空本地历史？', style: TextStyle(fontSize: 16)),
        content: const Text('仅清空历史文字记录，不会删除图库里的图片文件。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('清空', style: TextStyle(color: Cat.danger))),
        ],
      ),
    );
    if (ok != true) return;
    await Store.setLocalHistory([]);
    _load();
  }

  String _fmtTime(dynamic ts) {
    final ms = (ts is num) ? ts.toInt() : 0;
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text('本地历史（${_all.length}）'),
        actions: [
          if (_all.isNotEmpty)
            IconButton(
              tooltip: '清空历史',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _clearAll,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _searchCtl,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: '搜索历史提示词、负面词或模型…',
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.history_rounded, size: 44, color: Cat.muted),
                        const SizedBox(height: 10),
                        Text(
                          _all.isEmpty ? '还没有本地出图历史' : '没有匹配的记录',
                          style: TextStyle(color: Cat.muted),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final it = items[idx];
                      final origIdx = _all.indexOf(it);
                      final prompt = (it['prompt'] ?? '').toString();
                      final model = (it['model'] ?? '').toString();
                      final w = it['width'] ?? '';
                      final h = it['height'] ?? '';
                      final steps = it['steps'] ?? '';
                      final scale = it['scale'] ?? '';
                      final seed = it['seed'] ?? '';
                      final imgPath = (it['path'] ?? '').toString();
                      final hasFile =
                          imgPath.isNotEmpty && File(imgPath).existsSync();

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Cat.card,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Cat.line),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    prompt.isEmpty ? '（空提示词）' : prompt,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.45,
                                      color: Cat.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      if (model.isNotEmpty)
                                        _chip(model.replaceFirst('nai-diffusion-', 'NAI ')),
                                      if (w != '' && h != '') _chip('${w}×$h'),
                                      if (steps != '') _chip('$steps步'),
                                      if (scale != '') _chip('CFG $scale'),
                                      if (seed != '') _chip('Seed $seed'),
                                      if (_fmtTime(it['time']).isNotEmpty)
                                        _chip(_fmtTime(it['time'])),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      TextButton.icon(
                                        onPressed: () => _applyToGen(it),
                                        icon: const Icon(Icons.replay_rounded,
                                            size: 15),
                                        label: const Text('一键回填'),
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () {
                                          Clipboard.setData(
                                              ClipboardData(text: prompt));
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(const SnackBar(
                                                content: Text('已复制提示词')));
                                        },
                                        icon: const Icon(Icons.copy_rounded,
                                            size: 14),
                                        label: const Text('复制'),
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                        ),
                                      ),
                                      if (hasFile)
                                        TextButton.icon(
                                          onPressed: () =>
                                              _locateInGallery(imgPath),
                                          icon: const Icon(
                                              Icons.photo_outlined,
                                              size: 15),
                                          label: const Text('看图'),
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8),
                                          ),
                                        ),
                                      IconButton(
                                        tooltip: '删除此条',
                                        icon: Icon(Icons.delete_outline_rounded,
                                            size: 17, color: Cat.muted),
                                        onPressed: () => _deleteAt(origIdx),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (hasFile) ...[
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: () => _locateInGallery(imgPath),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.file(
                                    File(imgPath),
                                    width: 72,
                                    height: 96,
                                    fit: BoxFit.cover,
                                    cacheWidth: 180,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Cat.line.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(s, style: TextStyle(fontSize: 10.5, color: Cat.muted)),
      );
}
