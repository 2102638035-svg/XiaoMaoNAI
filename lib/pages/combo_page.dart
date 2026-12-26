import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../combo.dart';
import '../theme.dart';

/// 本地组合库
///
/// 存常用的预设片段、固定场景词、固定人物词。
/// 全部在本机，点一下就塞进出图页的提示词。
class ComboPage extends StatefulWidget {
  const ComboPage({super.key});

  @override
  State<ComboPage> createState() => _ComboPageState();
}

class _ComboPageState extends State<ComboPage> {
  List<Combo> get _items => ComboLib.items;

  Future<void> _edit({Combo? one}) async {
    final tc = TextEditingController(text: one?.title ?? '');
    final xc = TextEditingController(text: one?.text ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(one == null ? '新建词条' : '编辑词条',
            style: const TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: tc,
                maxLength: 30,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(
                  labelText: '名字',
                  hintText: '例如：雨夜场景 / 白发红瞳',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: xc,
                maxLines: 6,
                minLines: 3,
                style: const TextStyle(fontSize: 13.5, height: 1.5),
                decoration: const InputDecoration(
                  labelText: '内容',
                  hintText: '1girl, rain, night street, neon light, ...',
                ),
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
    if (xc.text.trim().isEmpty) return;
    final name = tc.text.trim().isEmpty
        ? xc.text.trim().split(',').first.trim()
        : tc.text.trim();
    if (one == null) {
      await ComboLib.add(name, xc.text);
    } else {
      await ComboLib.update(one.id, name, xc.text);
    }
    if (mounted) setState(() {});
  }

  Future<void> _use(Combo c) async {
    appendToPrompt.value = c.text;
    shellTab.value = 0;
    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final list = _items;
    return Scaffold(
      backgroundColor: Cat.studio ? Colors.transparent : null,
      appBar: AppBar(
        backgroundColor: Cat.studio ? Colors.transparent : null,
        title: const Text('组合库'),
        actions: [
          IconButton(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add_rounded, size: 23),
            tooltip: '新建',
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: list.isEmpty
            ? _empty()
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => _card(list[i]),
              ),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.collections_bookmark_outlined,
                size: 46, color: Cat.blush),
            const SizedBox(height: 16),
            Text('组合库',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 8),
            Text(
              '把常用的人物词、场景词、整套预设存进来，\n出图时点一下就填进去。\n只存在这台手机上。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Cat.muted, height: 1.9),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建第一条'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(Combo c) {
    return Material(
      color: Cat.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _use(c),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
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
                      c.title.isEmpty ? '未命名' : c.title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink),
                    ),
                  ),
                  InkWell(
                    onTap: () => _edit(one: c),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.edit_outlined,
                          size: 17, color: Cat.muted),
                    ),
                  ),
                  InkWell(
                    onTap: () => _confirmDelete(c),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.delete_outline_rounded,
                          size: 17, color: Cat.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                c.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: Cat.muted, height: 1.6),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => _use(c),
                    icon: const Icon(Icons.north_west_rounded, size: 15),
                    label: const Text('填进出图',
                        style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: c.text));
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(const SnackBar(content: Text('已复制')));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label:
                        const Text('复制', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(Combo c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('删掉这条？', style: TextStyle(fontSize: 16)),
        content: Text(c.title, style: TextStyle(fontSize: 13, color: Cat.muted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('算了')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await ComboLib.remove(c.id);
    if (mounted) setState(() {});
  }
}
