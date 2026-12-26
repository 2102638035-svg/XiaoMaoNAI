import 'package:material_ui/material_ui.dart';
import '../bus.dart';
import '../store.dart';
import '../theme.dart';

/// 本地预设管理页（纯本地持久化，支持增删改与一键套用）
class PresetsPage extends StatefulWidget {
  const PresetsPage({super.key});

  @override
  State<PresetsPage> createState() => _PresetsPageState();
}

class _PresetsPageState extends State<PresetsPage> {
  List<_Preset> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final raw = Store.localPresets;
    setState(() {
      _items = raw
          .map((e) => _Preset(
                id: (e['id'] as num?)?.toInt() ?? 0,
                name: (e['name'] ?? '未命名').toString(),
                content: (e['content'] ?? '').toString(),
                negative: (e['negative'] ?? '').toString(),
              ))
          .toList();
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _edit([_Preset? origin]) async {
    final nameCtl = TextEditingController(text: origin?.name ?? '');
    final bodyCtl = TextEditingController(text: origin?.content ?? '');
    final negCtl = TextEditingController(text: origin?.negative ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(origin == null ? '新建本地预设' : '修改预设',
            style: const TextStyle(fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtl,
                  maxLength: 40,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '预设名字',
                    counterStyle: TextStyle(fontSize: 10, color: Cat.muted),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bodyCtl,
                  maxLines: 8,
                  minLines: 5,
                  style: const TextStyle(fontSize: 13.5, height: 1.5),
                  decoration: const InputDecoration(
                    hintText: '正面预设内容（出图时自动前置或后置拼接）',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: negCtl,
                  maxLines: 4,
                  minLines: 2,
                  style: const TextStyle(fontSize: 13, height: 1.5),
                  decoration: const InputDecoration(
                    hintText: '负面词（可选·出图时自动带上）',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final name = nameCtl.text.trim();
    final body = bodyCtl.text.trim();
    if (name.isEmpty || body.isEmpty) {
      _snack('名称和正面预设内容均不能为空');
      return;
    }

    final list = Store.localPresets;
    if (origin != null && origin.id > 0) {
      final idx =
          list.indexWhere((e) => (e['id'] as num?)?.toInt() == origin.id);
      if (idx >= 0) {
        list[idx] = {
          'id': origin.id,
          'name': name,
          'content': body,
          'negative': negCtl.text.trim(),
        };
      }
    } else {
      final nextId = list.fold<int>(
              0,
              (mx, e) => ((e['id'] as num?)?.toInt() ?? 0) > mx
                  ? ((e['id'] as num?)?.toInt() ?? 0)
                  : mx) +
          1;
      list.insert(0, {
        'id': nextId,
        'name': name,
        'content': body,
        'negative': negCtl.text.trim(),
      });
    }
    await Store.setLocalPresets(list);
    userPresetRev.value++;
    _load();
    _snack('已保存到本地');
  }

  Future<void> _delete(_Preset p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('删掉这个预设？', style: TextStyle(fontSize: 16)),
        content: Text('「${p.name}」会被永久删除。',
            style: const TextStyle(fontSize: 13.5, height: 1.6)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('不删'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('删除', style: TextStyle(color: Cat.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final list = Store.localPresets
      ..removeWhere((e) => (e['id'] as num?)?.toInt() == p.id);
    await Store.setLocalPresets(list);
    userPresetRev.value++;
    _load();
    _snack('已删除');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地预设管理'),
        actions: [
          IconButton(
            tooltip: '新建预设',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(),
          ),
        ],
      ),
      body: _items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bookmark_outline_rounded,
                      size: 44, color: Cat.muted),
                  const SizedBox(height: 10),
                  Text('还没有本地预设', style: TextStyle(color: Cat.muted)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _edit(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('新建第一套预设'),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final p = _items[i];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Cat.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Cat.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              p.name,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: Cat.ink,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 19),
                            onPressed: () => _edit(p),
                          ),
                          IconButton(
                            icon: Icon(Icons.delete_outline_rounded,
                                size: 19, color: Cat.danger),
                            onPressed: () => _delete(p),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        p.content,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, height: 1.45, color: Cat.muted),
                      ),
                      if (p.negative.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '负面：${p.negative}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, height: 1.4, color: Cat.muted),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _Preset {
  final int id;
  final String name;
  final String content;
  final String negative;
  const _Preset({
    required this.id,
    required this.name,
    required this.content,
    required this.negative,
  });
}
