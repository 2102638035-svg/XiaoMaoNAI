import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../bus.dart';
import '../gallery_store.dart';
import '../save.dart';
import '../store.dart';
import '../theme.dart';
import 'toolbox_page.dart';

/// 自带接口模式的「纯本地图库」
///
/// 只读写本机 `own_api/` 目录，与站内图库完全隔离，不发任何站内请求。
class LocalGalleryPage extends StatefulWidget {
  const LocalGalleryPage({super.key});

  @override
  State<LocalGalleryPage> createState() => _LocalGalleryPageState();
}

class _LocalGalleryPageState extends State<LocalGalleryPage> {
  late Future<List<_LocalImg>> _future;
  List<_LocalImg> _latestItems = const [];
  String? _selectedDay;

  final TextEditingController _searchCtl = TextEditingController();
  String _query = '';
  bool _favOnly = false;
  Set<String> _favIds = Store.favoriteImageIds;

  bool _sel = false;
  final Set<String> _picked = <String>{};
  bool _busy = false;
  bool _sending = false;
  int _done = 0;
  int _batchTotal = 0;

  @override
  void initState() {
    super.initState();
    _future = _load();
    localGalleryRev.addListener(_onRev);
    focusGalleryUrl.addListener(_onFocusUrl);
  }

  @override
  void dispose() {
    localGalleryRev.removeListener(_onRev);
    focusGalleryUrl.removeListener(_onFocusUrl);
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _onFocusUrl() async {
    final target = focusGalleryUrl.value.trim();
    if (target.isEmpty || !mounted) return;
    focusGalleryUrl.value = '';
    var items = _latestItems;
    if (items.isEmpty) {
      items = await _load();
      if (!mounted) return;
    }
    final hit = items.where((e) => e.file.path == target);
    if (hit.isNotEmpty) {
      _openImage(hit.first);
    }
  }

  String _favKey(_LocalImg img) => img.file.path;

  Future<void> _toggleFav(_LocalImg img) async {
    final added = await Store.toggleFavoriteImage(_favKey(img));
    if (!mounted) return;
    setState(() {
      _favIds = Store.favoriteImageIds;
      _prunePicked();
    });
    _snack(added ? '已收藏本地图片' : '已取消收藏');
  }

  bool _matchesFilter(_LocalImg img) {
    if (_favOnly && !_favIds.contains(_favKey(img))) return false;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      final fileName = img.file.path.split(Platform.pathSeparator).last;
      final hay = <String>[
        fileName,
        img.prompt,
        img.meta,
        (img.params['model'] ?? '').toString(),
        (img.params['seed'] ?? '').toString(),
      ].join(' ').toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }

  ({
    List<_LocalImg> filteredItems,
    List<DayGroup<_LocalImg>> allGroups,
    String? activeDay,
    List<DayGroup<_LocalImg>> visibleGroups,
    List<_LocalImg> visibleFiles,
  }) _computeVisible(List<_LocalImg> items) {
    final filteredItems = items.where(_matchesFilter).toList();
    final allGroups = GalleryStore.groupByDay<_LocalImg>(
      filteredItems,
      (it) => it.mtime,
    );
    final activeDay = _selectedDay != null &&
            allGroups.any((g) => g.dayKey == _selectedDay)
        ? _selectedDay
        : null;
    final visibleGroups = activeDay == null
        ? allGroups
        : allGroups.where((g) => g.dayKey == activeDay).toList();
    final visibleFiles = <_LocalImg>[
      for (final g in visibleGroups) ...g.items,
    ];
    return (
      filteredItems: filteredItems,
      allGroups: allGroups,
      activeDay: activeDay,
      visibleGroups: visibleGroups,
      visibleFiles: visibleFiles,
    );
  }

  List<String> _pickedVisiblePaths() {
    final visiblePaths = _computeVisible(_latestItems)
        .visibleFiles
        .map((e) => e.file.path)
        .toSet();
    return _picked.where(visiblePaths.contains).toList();
  }

  void _prunePicked() {
    if (_picked.isEmpty) return;
    final visiblePaths = _computeVisible(_latestItems)
        .visibleFiles
        .map((e) => e.file.path)
        .toSet();
    _picked.removeWhere((p) => !visiblePaths.contains(p));
    if (_picked.isEmpty) _sel = false;
  }

  Future<void> _sendToImg2Img(_LocalImg img) async {
    if (_sending) {
      _snack('正在加载图片，请稍候…');
      return;
    }
    setState(() => _sending = true);
    try {
      if (!await img.file.exists()) {
        if (!mounted) return;
        _snack('本地文件不存在');
        return;
      }
      final bytes = await img.file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        _snack('未能读取该图片数据');
        return;
      }
      pendingInitImage.value = bytes;
      shellTab.value = 0;
    } catch (e) {
      if (!mounted) return;
      _snack('发往图生图失败：$e');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      } else {
        _sending = false;
      }
    }
  }

  Future<void> _sendToToolbox(_LocalImg img) async {
    if (_sending) {
      _snack('正在加载图片，请稍候…');
      return;
    }
    setState(() => _sending = true);
    try {
      if (!await img.file.exists()) {
        if (!mounted) return;
        _snack('本地文件不存在');
        return;
      }
      final bytes = await img.file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        _snack('未能读取该图片数据');
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ToolboxPage(initialImage: bytes),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _snack('发往工具箱失败：$e');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      } else {
        _sending = false;
      }
    }
  }

  void _onRev() {
    if (!mounted) return;
    _refresh();
  }

  Future<List<_LocalImg>> _load() async {
    Directory? dir;
    try {
      if (Platform.isAndroid) {
        dir = await getExternalStorageDirectory();
      } else {
        dir = await getApplicationDocumentsDirectory();
      }
    } catch (_) {}
    final base = dir ?? Directory.systemTemp;
    final out = Directory('${base.path}${Platform.pathSeparator}own_api');
    if (!await out.exists()) return const [];

    final files = <File>[];
    await for (final ent in out.list()) {
      if (ent is! File) continue;
      final lower = ent.path.toLowerCase();
      if (lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp')) {
        files.add(ent);
      }
    }

    final stats = await Future.wait(files.map((f) async {
      DateTime mtime;
      try {
        mtime = (await f.stat()).modified;
      } catch (_) {
        mtime = DateTime.fromMillisecondsSinceEpoch(0);
      }
      String prompt = '';
      String meta = '';
      Map<String, dynamic> rawMeta = const {};
      try {
        final jf = File('${f.path}.json');
        if (await jf.exists()) {
          final m = jsonDecode(await jf.readAsString());
          if (m is Map) {
            rawMeta = Map<String, dynamic>.from(m);
            prompt = (m['prompt'] ?? '').toString().trim();
            final parts = <String>[];
            if (m['width'] != null && m['height'] != null) {
              parts.add('${m['width']}×${m['height']}');
            }
            final model = (m['model'] ?? '').toString().trim();
            if (model.isNotEmpty) parts.add(model);
            meta = parts.join(' · ');
          }
        }
      } catch (_) {}
      return _LocalImg(
        file: f,
        mtime: mtime,
        prompt: prompt,
        meta: meta,
        params: rawMeta,
      );
    }));

    stats.sort((a, b) => b.mtime.compareTo(a.mtime));
    _latestItems = stats;
    return stats;
  }

  void _refresh() {
    setState(() {
      _future = _load();
      _sel = false;
      _picked.clear();
    });
  }

  void _toggle(String path) {
    setState(() {
      if (_picked.contains(path)) {
        _picked.remove(path);
      } else {
        _picked.add(path);
      }
      if (_picked.isEmpty) _sel = false;
    });
  }

  void _exitSelect() {
    setState(() {
      _sel = false;
      _picked.clear();
    });
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _saveOne(_LocalImg img) async {
    final r = await saveLocalFileToGallery(img.file.path);
    _snack(r.message);
  }

  Future<void> _saveSelected() async {
    if (_picked.isEmpty || _busy) return;
    final targets = _pickedVisiblePaths();
    if (targets.isEmpty) {
      setState(() {
        _picked.clear();
        _sel = false;
      });
      _snack('当前可见列表中没有选中的图片');
      return;
    }
    setState(() {
      _busy = true;
      _done = 0;
      _batchTotal = targets.length;
    });
    var ok = 0;
    var fail = 0;
    for (final p in targets) {
      final r = await saveLocalFileToGallery(p);
      if (r.ok) {
        ok++;
      } else {
        fail++;
      }
      if (!mounted) return;
      setState(() => _done = ok + fail);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _batchTotal = 0;
      _sel = false;
      _picked.clear();
    });
    _snack(fail == 0 ? '已存 $ok 张进相册「小猫绘图」' : '存好 $ok 张，$fail 张没成功');
  }

  Future<void> _deleteFiles(List<String> paths) async {
    if (paths.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除本地图片', style: TextStyle(fontSize: 16)),
        content: Text(
          paths.length == 1
              ? '确定从本机删除这张图片吗？删后无法恢复。'
              : '确定从本机删除选中的 ${paths.length} 张图片吗？删后无法恢复。',
          style: TextStyle(fontSize: 13, color: Cat.ink),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('删除', style: TextStyle(color: Cat.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var removed = 0;
    for (final p in paths) {
      try {
        final f = File(p);
        if (await f.exists()) {
          await f.delete();
          removed++;
        }
        final jf = File('$p.json');
        if (await jf.exists()) await jf.delete();
      } catch (_) {}
    }
    if (!mounted) return;
    _refresh();
    _snack('已删除 $removed 张本地图片');
  }

  void _openImage(_LocalImg img) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .88),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isFav = _favIds.contains(_favKey(img));
          return Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: Stack(
              children: [
                Center(
                  child: InteractiveViewer(
                    minScale: .8,
                    maxScale: 4,
                    child: Image.file(
                      img.file,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Text(
                        '图片加载失败',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () async {
                              await _toggleFav(img);
                              if (ctx.mounted) setDlg(() {});
                            },
                            icon: Icon(
                              isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFav
                                  ? const Color(0xFFFB7185)
                                  : Colors.white,
                              size: 23,
                            ),
                            tooltip: isFav ? '取消收藏' : '收藏图片',
                          ),
                          IconButton(
                            onPressed: () async {
                              await _saveOne(img);
                            },
                            icon: const Icon(Icons.download_rounded,
                                color: Colors.white, size: 24),
                            tooltip: '存到相册',
                          ),
                          IconButton(
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await _sendToImg2Img(img);
                            },
                            icon: const Icon(Icons.brush_rounded,
                                color: Colors.white, size: 22),
                            tooltip: '发往图生图',
                          ),
                          IconButton(
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await _sendToToolbox(img);
                            },
                            icon: const Icon(Icons.auto_fix_high_rounded,
                                color: Colors.white, size: 22),
                            tooltip: '发往工具箱',
                          ),
                          IconButton(
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await _deleteFiles([img.file.path]);
                            },
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.white70, size: 23),
                            tooltip: '删除本地图片',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white, size: 26),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      margin: const EdgeInsets.all(14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .72),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: .14)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (img.prompt.isNotEmpty)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 96),
                              child: SingleChildScrollView(
                                child: Text(
                                  img.prompt,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      height: 1.5),
                                ),
                              ),
                            ),
                          if (img.meta.isNotEmpty) ...[
                            if (img.prompt.isNotEmpty)
                              const SizedBox(height: 4),
                            Text(
                              img.meta,
                              style: const TextStyle(
                                  color: Colors.white60, fontSize: 11),
                            ),
                          ],
                          if (img.prompt.isNotEmpty || img.meta.isNotEmpty)
                            const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (img.prompt.isNotEmpty)
                                FilledButton.icon(
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    if (img.params.isNotEmpty) {
                                      final merged = Map<String, dynamic>.from(
                                          img.params);
                                      merged['prompt'] = img.prompt;
                                      merged['_toast'] = '已从本地图库导入提示词与参数';
                                      pendingParams.value = merged;
                                    } else {
                                      pendingPrompt.value = img.prompt;
                                    }
                                    shellTab.value = 0;
                                  },
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 38),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                  ),
                                  icon: const Icon(Icons.auto_awesome, size: 16),
                                  label: const Text('一键填入生图',
                                      style: TextStyle(fontSize: 12.5)),
                                ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  Navigator.of(ctx).pop();
                                  await _sendToImg2Img(img);
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                      color:
                                          Colors.white.withValues(alpha: .35)),
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                ),
                                icon: const Icon(Icons.brush_rounded, size: 16),
                                label: const Text('发往图生图',
                                    style: TextStyle(fontSize: 12.5)),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  Navigator.of(ctx).pop();
                                  await _sendToToolbox(img);
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                      color:
                                          Colors.white.withValues(alpha: .35)),
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                ),
                                icon: const Icon(Icons.auto_fix_high_rounded,
                                    size: 16),
                                label: const Text('发往工具箱',
                                    style: TextStyle(fontSize: 12.5)),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await _toggleFav(img);
                                  if (ctx.mounted) setDlg(() {});
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isFav
                                      ? const Color(0xFFFB7185)
                                      : Colors.white,
                                  side: BorderSide(
                                    color: isFav
                                        ? const Color(0xFFFB7185)
                                        : Colors.white.withValues(alpha: .35),
                                  ),
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                ),
                                icon: Icon(
                                  isFav
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                ),
                                label: Text(isFav ? '已收藏' : '收藏',
                                    style: const TextStyle(fontSize: 12.5)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSelBar() {
    final visiblePicked = _pickedVisiblePaths();
    final n = visiblePicked.length;
    final total = _batchTotal > 0 ? _batchTotal : n;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        decoration: BoxDecoration(
          color: Cat.card,
          border: Border(top: BorderSide(color: Cat.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _busy
                    ? '正在存 $_done / $total'
                    : (n == 0 ? '点图片来选' : '已选 $n 张'),
                style: TextStyle(fontSize: 13, color: Cat.muted),
              ),
            ),
            TextButton(
              onPressed: (n == 0 || _busy)
                  ? null
                  : () => _deleteFiles(_pickedVisiblePaths()),
              child: Text('删除',
                  style: TextStyle(
                      fontSize: 13,
                      color: (n == 0 || _busy) ? Cat.muted : Cat.danger)),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              onPressed: (n == 0 || _busy) ? null : _saveSelected,
              style: FilledButton.styleFrom(
                minimumSize: const Size(102, 42),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              icon: const Icon(Icons.download_rounded, size: 17),
              label: Text(_busy ? '存中' : '存相册'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_sel ? '已选 ${_picked.length} 张' : '本地图库'),
        leading: _sel
            ? IconButton(
                onPressed: _exitSelect,
                icon: const Icon(Icons.close_rounded, size: 22),
              )
            : null,
        actions: [
          if (!_sel)
            IconButton(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 22),
            ),
        ],
      ),
      bottomNavigationBar: _sel ? _buildSelBar() : null,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Cat.blushSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Cat.blush),
              ),
              child: Text(
                '本地独立图库 · 仅保存自带接口生成的图片，不上传服务器',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Cat.roseDeep,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<_LocalImg>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Cat.rose),
                      ),
                    );
                  }
                  if (snap.hasError) {
                    return _empty('读取本地图库失败', snap.error.toString());
                  }
                  final items = snap.data ?? const [];
                  if (items.isEmpty) {
                    return _empty(
                      '本地图库还是空的',
                      '用自己的接口生成图片后，会自动存到这里（完全独立于站内图库）',
                    );
                  }
                  final favCount =
                      items.where((e) => _favIds.contains(_favKey(e))).length;
                  final view = _computeVisible(items);
                  final filteredItems = view.filteredItems;
                  final allGroups = view.allGroups;
                  final activeDay = view.activeDay;
                  final visibleGroups = view.visibleGroups;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 36,
                                child: TextField(
                                  controller: _searchCtl,
                                  style: TextStyle(
                                      fontSize: 12.5, color: Cat.ink),
                                  onChanged: (v) => setState(() {
                                    _query = v;
                                    _prunePicked();
                                  }),
                                  decoration: InputDecoration(
                                    hintText: '搜文件名 / 提示词 / 模型…',
                                    isDense: true,
                                    prefixIcon: Icon(Icons.search_rounded,
                                        size: 18, color: Cat.muted),
                                    prefixIconConstraints:
                                        const BoxConstraints(
                                            minWidth: 34, minHeight: 34),
                                    suffixIcon: _query.isNotEmpty
                                        ? IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 30, minHeight: 30),
                                            onPressed: () {
                                              _searchCtl.clear();
                                              setState(() {
                                                _query = '';
                                                _prunePicked();
                                              });
                                            },
                                            icon: Icon(Icons.close_rounded,
                                                size: 16, color: Cat.muted),
                                          )
                                        : null,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () => setState(() {
                                _favOnly = !_favOnly;
                                _prunePicked();
                              }),
                              child: Container(
                                height: 36,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _favOnly ? Cat.roseDeep : Cat.card,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color:
                                        _favOnly ? Cat.roseDeep : Cat.line,
                                  ),
                                ),
                                child: Text(
                                  '♥ 收藏 ($favCount)',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: _favOnly
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: _favOnly
                                        ? (Cat.roseDeep.computeLuminance() > 0.5
                                            ? const Color(0xFF090A0F)
                                            : Colors.white)
                                        : Cat.ink,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (allGroups.isNotEmpty)
                        Container(
                          height: 42,
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: Cat.line)),
                          ),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 5),
                            itemCount: allGroups.length + 1,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, idx) {
                              final isAll = idx == 0;
                              final active = isAll
                                  ? activeDay == null
                                  : activeDay == allGroups[idx - 1].dayKey;
                              final label = isAll
                                  ? '全部 (${filteredItems.length})'
                                  : '${allGroups[idx - 1].shortLabel} (${allGroups[idx - 1].items.length})';
                              return GestureDetector(
                                onTap: () => setState(() {
                                  _selectedDay = isAll
                                      ? null
                                      : allGroups[idx - 1].dayKey;
                                  _prunePicked();
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: active ? Cat.roseDeep : Cat.card,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: active ? Cat.roseDeep : Cat.line,
                                    ),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: active
                                          ? (Cat.roseDeep.computeLuminance() >
                                                  0.5
                                              ? const Color(0xFF090A0F)
                                              : Colors.white)
                                          : Cat.ink,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      Expanded(
                        child: filteredItems.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.filter_alt_off_rounded,
                                        size: 38, color: Cat.blush),
                                    const SizedBox(height: 10),
                                    Text('没有符合条件的本地图片',
                                        style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: Cat.ink)),
                                    const SizedBox(height: 10),
                                    OutlinedButton(
                                      onPressed: () {
                                        _searchCtl.clear();
                                        setState(() {
                                          _query = '';
                                          _favOnly = false;
                                          _selectedDay = null;
                                          _prunePicked();
                                        });
                                      },
                                      child: const Text('重置筛选'),
                                    ),
                                  ],
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: () async {
                                  _refresh();
                                  await _future;
                                },
                                color: Cat.rose,
                                child: CustomScrollView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    for (final g in visibleGroups) ...[
                                      SliverToBoxAdapter(
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              14, 12, 14, 6),
                                          child: Row(
                                            children: [
                                              Text(
                                                g.label,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Cat.ink,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '${g.items.length} 张',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Cat.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      SliverPadding(
                                        padding: const EdgeInsets.fromLTRB(
                                            12, 0, 12, 6),
                                        sliver: SliverGrid(
                                          delegate: SliverChildBuilderDelegate(
                                            (context, i) {
                                              final it = g.items[i];
                                              final p = it.file.path;
                                              final picked =
                                                  _picked.contains(p);
                                              final isFav =
                                                  _favIds.contains(_favKey(it));
                                              return GestureDetector(
                                                onTap: () {
                                                  if (_sel) {
                                                    _toggle(p);
                                                  } else {
                                                    _openImage(it);
                                                  }
                                                },
                                                onLongPress: () {
                                                  setState(() {
                                                    _sel = true;
                                                    _picked.add(p);
                                                  });
                                                },
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  child: Stack(
                                                    fit: StackFit.expand,
                                                    children: [
                                                      Image.file(
                                                        it.file,
                                                        fit: BoxFit.cover,
                                                        cacheWidth: 360,
                                                        errorBuilder:
                                                            (_, _, _) =>
                                                                Container(
                                                          color: Cat.creamDeep,
                                                          child: Icon(
                                                              Icons
                                                                  .broken_image_outlined,
                                                              color: Cat.muted,
                                                              size: 22),
                                                        ),
                                                      ),
                                                      if (!_sel)
                                                        Positioned(
                                                          top: 6,
                                                          right: 6,
                                                          child:
                                                              GestureDetector(
                                                            behavior:
                                                                HitTestBehavior
                                                                    .opaque,
                                                            onTap: () =>
                                                                _toggleFav(it),
                                                            child: Container(
                                                              width: 26,
                                                              height: 26,
                                                              decoration:
                                                                  BoxDecoration(
                                                                shape: BoxShape
                                                                    .circle,
                                                                color: Colors
                                                                    .black
                                                                    .withValues(
                                                                        alpha: isFav
                                                                            ? .55
                                                                            : .32),
                                                              ),
                                                              child: Icon(
                                                                isFav
                                                                    ? Icons
                                                                        .favorite_rounded
                                                                    : Icons
                                                                        .favorite_border_rounded,
                                                                size: 15,
                                                                color: isFav
                                                                    ? const Color(
                                                                        0xFFFB7185)
                                                                    : Colors
                                                                        .white
                                                                        .withValues(
                                                                            alpha:
                                                                                .85),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      if (_sel)
                                                        Positioned(
                                                          top: 6,
                                                          right: 6,
                                                          child: Container(
                                                            width: 22,
                                                            height: 22,
                                                            decoration:
                                                                BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              color: picked
                                                                  ? Cat.roseDeep
                                                                  : Colors.black
                                                                      .withValues(
                                                                          alpha:
                                                                              .35),
                                                              border: Border.all(
                                                                  color: Colors
                                                                      .white,
                                                                  width: 1.5),
                                                            ),
                                                            child: picked
                                                                ? const Icon(
                                                                    Icons
                                                                        .check_rounded,
                                                                    size: 14,
                                                                    color: Colors
                                                                        .white)
                                                                : null,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                            childCount: g.items.length,
                                          ),
                                          gridDelegate:
                                              SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount:
                                                (MediaQuery.sizeOf(context)
                                                            .width /
                                                        165)
                                                    .floor()
                                                    .clamp(3, 8),
                                            mainAxisSpacing: 8,
                                            crossAxisSpacing: 8,
                                            childAspectRatio: 0.72,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SliverToBoxAdapter(
                                      child: SizedBox(height: 24),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(String title, String sub) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_library_outlined, size: 42, color: Cat.blush),
            const SizedBox(height: 14),
            Text(title,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 8),
            Text(sub,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12.5, color: Cat.muted, height: 1.7)),
          ],
        ),
      ),
    );
  }
}

class _LocalImg {
  final File file;
  final DateTime mtime;
  final String prompt;
  final String meta;
  final Map<String, dynamic> params;

  const _LocalImg({
    required this.file,
    required this.mtime,
    required this.prompt,
    required this.meta,
    required this.params,
  });
}
