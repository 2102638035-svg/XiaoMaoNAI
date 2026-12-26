import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../store.dart';
import '../theme.dart';

/// 离线灵感法典 & 个人词库（内置全量 15 本法典词条 + 收藏 / 常用词包 / 随机通配符，100% 纯本地零联网）
class CodexPage extends StatefulWidget {
  const CodexPage({super.key});

  @override
  State<CodexPage> createState() => _CodexPageState();
}

class _CodexPageState extends State<CodexPage> {
  static Map<String, dynamic>? _cachedData;

  String _tab = 'codex'; // 'codex' | 'mine'
  String _mineTab = 'favs'; // 'favs' | 'snippets' | 'wildcards'
  bool _showImages = true; // 是否加载原站 CDN（assets.quicktagcloud.com）参考图

  bool _loading = true;
  String _err = '';

  List<Map<String, dynamic>> _books = [];
  Map<String, List<Map<String, dynamic>>> _entriesByBook = {};
  String _book = '';
  String _cat = '';
  final _searchCtl = TextEditingController();
  String _query = '';
  int _page = 1;
  static const int _pageSize = 40;

  List<Map<String, dynamic>> _favs = Store.codexFavorites;
  List<Map<String, String>> _snippets = Store.promptSnippets;
  Map<String, List<String>> _wildcards = Store.customWildcards;

  @override
  void initState() {
    super.initState();
    _loadOfflineCodex();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  static Map<String, dynamic> _decodeGz(Uint8List gzBytes) {
    final raw = gzip.decode(gzBytes);
    final decoded = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    return decoded;
  }

  Future<void> _loadOfflineCodex() async {
    setState(() {
      _loading = true;
      _err = '';
    });
    try {
      Map<String, dynamic> data;
      if (_cachedData != null) {
        data = _cachedData!;
      } else {
        final bd = await rootBundle.load('assets/data/codex.json.gz');
        final gz = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
        data = await compute(_decodeGz, gz);
        _cachedData = data;
      }

      final books = ((data['books'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final entriesRaw = (data['entries'] as Map?) ?? const {};
      final byBook = <String, List<Map<String, dynamic>>>{};
      for (final e in entriesRaw.entries) {
        final list = (e.value as List? ?? const [])
            .whereType<Map>()
            .map((x) => Map<String, dynamic>.from(x))
            .toList();
        byBook[e.key.toString()] = list;
      }

      if (!mounted) return;
      setState(() {
        _books = books;
        _entriesByBook = byBook;
        if (_book.isEmpty && books.isNotEmpty) {
          _book = books.first['id'].toString();
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _err = '加载内置离线法典失败：$e';
      });
    }
  }

  List<Map<String, dynamic>> get _currentCats {
    final b = _books.firstWhere(
      (e) => e['id'].toString() == _book,
      orElse: () => const {},
    );
    return ((b['cats'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<Map<String, dynamic>> get _filteredEntries {
    final all = _entriesByBook[_book] ?? const [];
    final q = _query.trim().toLowerCase();
    return all.where((it) {
      final pathList = (it['path'] is List)
          ? (it['path'] as List).map((e) => e.toString()).toList()
          : const <String>[];
      if (_cat.isNotEmpty) {
        final c = (it['cat'] ?? it['category'] ?? '').toString();
        final matchPath = pathList.isNotEmpty && pathList.first == _cat;
        if (c != _cat && !matchPath) return false;
      }
      if (q.isNotEmpty) {
        final hay = [
          it['title'] ?? '',
          it['name'] ?? '',
          it['tags'] ?? '',
          it['prompt'] ?? '',
          it['tag'] ?? '',
          it['cn'] ?? '',
          it['desc'] ?? '',
          it['cat'] ?? '',
          pathList.join(' '),
        ].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  void _appendPositive(String tag) {
    final t = tag.trim();
    if (t.isEmpty) {
      _snack('没有可追加的正面提示词');
      return;
    }
    appendToPrompt.value = '';
    appendToPrompt.value = t;
    _snack('已追加到正面提示词');
  }

  void _appendNegative(String tag) {
    final t = tag.trim();
    if (t.isEmpty) {
      _snack('没有可追加的负面提示词');
      return;
    }
    appendToNegative.value = '';
    appendToNegative.value = t;
    _snack('已追加到负面提示词');
  }

  Future<void> _toggleFav(Map<String, dynamic> it) async {
    final added = await Store.toggleCodexFavorite(it);
    setState(() => _favs = Store.codexFavorites);
    _snack(added ? '已收藏到我的法典' : '已取消收藏');
  }

  bool _isFav(Map<String, dynamic> it) {
    final k = (it['id'] ?? it['prompt'] ?? it['title'] ?? '').toString();
    return _favs.any(
        (e) => (e['id'] ?? e['prompt'] ?? e['title'] ?? '').toString() == k);
  }

  Future<void> _editSnippet([int? idx]) async {
    final origin = idx != null ? _snippets[idx] : null;
    final nameCtl = TextEditingController(text: origin?['name'] ?? '');
    final posCtl = TextEditingController(text: origin?['prompt'] ?? '');
    final negCtl = TextEditingController(text: origin?['negative'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        title: Text(origin == null ? '新建词包' : '编辑词包',
            style: const TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtl,
                  decoration: const InputDecoration(hintText: '词包名称')),
              const SizedBox(height: 8),
              TextField(
                  controller: posCtl,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(hintText: '正面词内容')),
              const SizedBox(height: 8),
              TextField(
                  controller: negCtl,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(hintText: '负面词（可选）')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtl.text.trim();
    final pos = posCtl.text.trim();
    if (name.isEmpty || pos.isEmpty) return;
    final list = List<Map<String, String>>.from(_snippets);
    final item = {'name': name, 'prompt': pos, 'negative': negCtl.text.trim()};
    if (idx != null) {
      list[idx] = item;
    } else {
      list.insert(0, item);
    }
    await Store.setPromptSnippets(list);
    setState(() => _snippets = list);
  }

  Future<void> _editWildcard([String? oldKey]) async {
    final keyCtl = TextEditingController(text: oldKey ?? '');
    final valsCtl = TextEditingController(
        text: oldKey != null ? (_wildcards[oldKey] ?? []).join('\n') : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        title: Text(oldKey == null ? '新建随机通配符' : '编辑通配符',
            style: const TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: keyCtl,
                decoration:
                    const InputDecoration(hintText: '名称（使用时写 __名称__）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: valsCtl,
                minLines: 5,
                maxLines: 10,
                decoration:
                    const InputDecoration(hintText: '每行一个候选项，出图时随机抽一条'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final k = keyCtl.text.trim();
    final vals = valsCtl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (k.isEmpty || vals.isEmpty) return;
    final map = Map<String, List<String>>.from(_wildcards);
    if (oldKey != null && oldKey != k) map.remove(oldKey);
    map[k] = vals;
    await Store.setCustomWildcards(map);
    setState(() => _wildcards = map);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('灵感法典'),
        actions: [
          if (_tab == 'codex')
            IconButton(
              tooltip: _showImages ? '隐藏参考图（纯离线省流量）' : '显示原站参考图',
              icon: Icon(
                _showImages
                    ? Icons.image_outlined
                    : Icons.hide_image_outlined,
                size: 20,
              ),
              onPressed: () => setState(() => _showImages = !_showImages),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'codex', label: Text('法典词库')),
                ButtonSegment(value: 'mine', label: Text('我的')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
        ],
      ),
      body: _tab == 'codex' ? _buildCodexBody() : _buildMineBody(),
    );
  }

  Widget _buildCodexBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2.5),
            SizedBox(height: 12),
            Text('正在加载内置离线法典…'),
          ],
        ),
      );
    }
    if (_err.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_err, style: TextStyle(color: Cat.danger)),
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: _loadOfflineCodex, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    final filtered = _filteredEntries;
    final totalPages = (filtered.length / _pageSize).ceil().clamp(1, 9999);
    final safePage = _page.clamp(1, totalPages);
    final start = (safePage - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, filtered.length);
    final pageItems = filtered.sublist(start, end);
    final cats = _currentCats;

    return Column(
      children: [
        // 书目横向切换条
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            itemCount: _books.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final b = _books[i];
              final id = b['id'].toString();
              final active = id == _book;
              return ChoiceChip(
                label: Text(
                  '${b['title'] ?? id} (${b['count'] ?? 0})',
                  style: const TextStyle(fontSize: 12),
                ),
                selected: active,
                onSelected: (_) => setState(() {
                  _book = id;
                  _cat = '';
                  _page = 1;
                }),
              );
            },
          ),
        ),
        // 搜索框
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
          child: TextField(
            controller: _searchCtl,
            onChanged: (v) => setState(() {
              _query = v;
              _page = 1;
            }),
            decoration: InputDecoration(
              hintText: '离线秒搜当前法典的标签、中文名或画师…',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchCtl.clear();
                        setState(() {
                          _query = '';
                          _page = 1;
                        });
                      },
                    )
                  : null,
            ),
          ),
        ),
        // 分类筛选条
        if (cats.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: cats.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final isAll = i == 0;
                final name = isAll
                    ? ''
                    : (cats[i - 1]['name'] ?? cats[i - 1]['cat'] ?? '')
                        .toString();
                final label = isAll
                    ? '全部 (${(_entriesByBook[_book] ?? const []).length})'
                    : '$name (${cats[i - 1]['count'] ?? ''})';
                return FilterChip(
                  label: Text(label, style: const TextStyle(fontSize: 11.5)),
                  selected: _cat == name,
                  onSelected: (_) => setState(() {
                    _cat = name;
                    _page = 1;
                  }),
                );
              },
            ),
          ),
        const SizedBox(height: 6),
        Expanded(
          child: pageItems.isEmpty
              ? Center(
                  child: Text('没有匹配的法典词条',
                      style: TextStyle(color: Cat.muted)),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                  itemCount: pageItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _buildEntryCard(pageItems[i]),
                ),
        ),
        // 分页栏
        if (totalPages > 1)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Cat.card,
              border: Border(top: BorderSide(color: Cat.line)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: safePage > 1
                      ? () => setState(() => _page = safePage - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  label: const Text('上一页'),
                ),
                Text(
                  '第 $safePage / $totalPages 页 · 共 ${filtered.length} 条',
                  style: TextStyle(fontSize: 12, color: Cat.muted),
                ),
                TextButton.icon(
                  onPressed: safePage < totalPages
                      ? () => setState(() => _page = safePage + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  label: const Text('下一页'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void _openRefImage(String url, String title, String prompt) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black.withValues(alpha: 0.92),
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title.isNotEmpty ? title : '参考图预览',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.68,
                  maxWidth: MediaQuery.sizeOf(ctx).width * 0.9,
                ),
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 5.0,
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    loadingBuilder: (_, child, prog) => prog == null
                        ? child
                        : const SizedBox(
                            height: 220,
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                    errorBuilder: (_, _, _) => const SizedBox(
                      height: 180,
                      child: Center(
                        child: Text('参考图加载失败（请检查网络）',
                            style: TextStyle(color: Colors.white70)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (prompt.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        prompt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        _appendPositive(prompt);
                        Navigator.pop(ctx);
                      },
                      child: const Text('加正面'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryCard(Map<String, dynamic> it) {
    final pathList = (it['path'] is List)
        ? (it['path'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final titleRaw =
        (it['title'] ?? it['name'] ?? it['cn'] ?? '').toString().trim();
    final title = titleRaw.isNotEmpty
        ? titleRaw
        : (pathList.isNotEmpty ? pathList.join(' / ') : '');
    final prompt =
        (it['tags'] ?? it['prompt'] ?? it['tag'] ?? '').toString().trim();
    final neg = (it['negative'] ?? it['neg'] ?? '').toString().trim();
    final catRaw = (it['cat'] ?? it['category'] ?? '').toString().trim();
    final cat =
        catRaw.isNotEmpty ? catRaw : (pathList.isNotEmpty ? pathList.first : '');
    final thumbUrl = (it['thumbUrl'] ?? it['imgUrl'] ?? '').toString().trim();
    final fullUrl = (it['imgUrl'] ?? it['thumbUrl'] ?? '').toString().trim();
    final fav = _isFav(it);

    final contentCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title.isNotEmpty ? title : prompt,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Cat.ink,
                ),
              ),
            ),
            if (cat.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Cat.blushSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(cat,
                    style: TextStyle(fontSize: 10.5, color: Cat.roseDeep)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                fav ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 19,
                color: fav ? Colors.amber : Cat.muted,
              ),
              onPressed: () => _toggleFav(it),
            ),
          ],
        ),
        if (prompt.isNotEmpty) ...[
          const SizedBox(height: 4),
          SelectableText(
            prompt,
            style: TextStyle(fontSize: 12.5, height: 1.45, color: Cat.muted),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _appendPositive(prompt),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('加正面', style: TextStyle(fontSize: 12)),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            if (neg.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _appendNegative(neg),
                icon: const Icon(Icons.remove_circle_outline, size: 15),
                label: const Text('加负面', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: prompt));
                _snack('已复制提示词');
              },
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text('复制', style: TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
          ],
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Cat.line),
      ),
      child: (_showImages && thumbUrl.isNotEmpty)
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => _openRefImage(fullUrl, title, prompt),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 82,
                      height: 112,
                      color: Cat.line.withValues(alpha: 0.3),
                      child: Image.network(
                        thumbUrl,
                        width: 82,
                        height: 112,
                        fit: BoxFit.cover,
                        cacheWidth: 220,
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(Icons.broken_image_outlined,
                              size: 22, color: Cat.muted),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: contentCol),
              ],
            )
          : contentCol,
    );
  }

  Widget _buildMineBody() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                        value: 'favs', label: Text('收藏 (${_favs.length})')),
                    ButtonSegment(
                        value: 'snippets',
                        label: Text('词包 (${_snippets.length})')),
                    ButtonSegment(
                        value: 'wildcards',
                        label: Text('通配符 (${_wildcards.length})')),
                  ],
                  selected: {_mineTab},
                  onSelectionChanged: (s) =>
                      setState(() => _mineTab = s.first),
                ),
              ),
              if (_mineTab == 'snippets') ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: '新建词包',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _editSnippet(),
                ),
              ] else if (_mineTab == 'wildcards') ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: '新建通配符',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _editWildcard(),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _mineTab == 'favs'
              ? (_favs.isEmpty
                  ? Center(
                      child: Text('还没有收藏法典词条',
                          style: TextStyle(color: Cat.muted)))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      itemCount: _favs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _buildEntryCard(_favs[i]),
                    ))
              : _mineTab == 'snippets'
                  ? ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      itemCount: _snippets.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final sp = _snippets[i];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Cat.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Cat.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(sp['name'] ?? '',
                                        style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: Cat.ink)),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onPressed: () => _editSnippet(i),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.delete_outline_rounded,
                                        size: 18, color: Cat.danger),
                                    onPressed: () async {
                                      final list =
                                          List<Map<String, String>>.from(
                                              _snippets)
                                            ..removeAt(i);
                                      await Store.setPromptSnippets(list);
                                      setState(() => _snippets = list);
                                    },
                                  ),
                                ],
                              ),
                              Text(sp['prompt'] ?? '',
                                  style: TextStyle(
                                      fontSize: 12.5, color: Cat.muted)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () =>
                                        _appendPositive(sp['prompt'] ?? ''),
                                    child: const Text('加正面'),
                                  ),
                                  if ((sp['negative'] ?? '').isNotEmpty)
                                    OutlinedButton(
                                      onPressed: () =>
                                          _appendNegative(sp['negative'] ?? ''),
                                      child: const Text('加负面'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      itemCount: _wildcards.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final key = _wildcards.keys.elementAt(i);
                        final vals = _wildcards[key] ?? const [];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Cat.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Cat.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text('__${key}__ (${vals.length}项)',
                                        style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: Cat.ink)),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onPressed: () => _editWildcard(key),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.delete_outline_rounded,
                                        size: 18, color: Cat.danger),
                                    onPressed: () async {
                                      final map =
                                          Map<String, List<String>>.from(
                                              _wildcards)
                                            ..remove(key);
                                      await Store.setCustomWildcards(map);
                                      setState(() => _wildcards = map);
                                    },
                                  ),
                                ],
                              ),
                              Text(vals.take(6).join(' / '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12, color: Cat.muted)),
                              const SizedBox(height: 8),
                              FilledButton.tonal(
                                onPressed: () => _appendPositive('__${key}__'),
                                child: const Text('插入 __通配符__'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
