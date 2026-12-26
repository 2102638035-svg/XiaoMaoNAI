import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../store.dart';
import '../pick_image.dart';
import '../png_meta.dart';
import '../theme.dart';

/// 元数据解析
///
/// 图片在自己手机上解析（PNG 的 tEXt/iTXt 文本块），不上传。
/// 注意：站内出图默认会去掉元数据（wm_keep_meta=strip），
/// 所以从图库挑出来的图大概率读不到参数，这是正常的。
class MetaPage extends StatefulWidget {
  const MetaPage({super.key});

  @override
  State<MetaPage> createState() => _MetaPageState();
}

class _MetaPageState extends State<MetaPage> {
  String? _path;
  Uint8List? _bytes;
  MetaView? _view;
  bool _busy = false;
  String? _err;
  bool _showRaw = false;

  Future<void> _pick() async {
    final p = await pickImage(context);
    if (p == null) return;
    await _loadBytes(p.name, p.bytes, p.serverPath);
  }
  Future<void> _loadBytes(
      String name, Uint8List bytes, String? serverPath) async {
    setState(() {
      _view = null;
      _err = null;
      _showRaw = false;
    });
    try {
      final text = readImageText(bytes);
      final v = buildMetaView(text);
      if (!mounted) return;
      setState(() {
        _path = serverPath ?? name;
        _bytes = bytes;
        _view = v;
        if (v.isEmpty) {
          _err = '这张图里没有可读的元数据（经过去隐私处理或社交平台压缩的图片不含生成参数）。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = e.toString());
    }
  }
  void _copy(String label, String text) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已复制$label')));
  }

  void _apply() {
    final v = _view;
    if (v == null || v.isEmpty) return;
    final params = <String, dynamic>{};
    if (v.prompt.isNotEmpty) params['prompt'] = v.prompt;
    if (v.negative.isNotEmpty) params['negative'] = v.negative;
    final w = int.tryParse(v.basics['width'] ?? '') ??
        int.tryParse(v.basics['Width'] ?? '');
    final h = int.tryParse(v.basics['height'] ?? '') ??
        int.tryParse(v.basics['Height'] ?? '');
    if (w != null && h != null) {
      params['width'] = w;
      params['height'] = h;
    } else {
      final size = v.basics['尺寸'];
      if (size != null && size.contains('×')) {
        final parts = size.split('×');
        final ww = int.tryParse(parts[0]);
        final hh = int.tryParse(parts[1]);
        if (ww != null && hh != null) {
          params['width'] = ww;
          params['height'] = hh;
        }
      }
    }
    final steps = int.tryParse(
        v.basics['步数'] ?? v.basics['Steps'] ?? '');
    if (steps != null) params['steps'] = steps;
    final scale = double.tryParse(
        v.basics['CFG'] ?? v.basics['CFG scale'] ?? v.basics['Scale'] ?? '');
    if (scale != null) params['scale'] = scale;
    final seed = int.tryParse(v.basics['种子'] ?? v.basics['Seed'] ?? '');
    if (seed != null) params['seed'] = seed;
    final sampler = v.basics['采样器'] ?? v.basics['Sampler'];
    if (sampler != null && sampler.isNotEmpty) params['sampler'] = sampler;
    final model = v.basics['模型'] ?? v.basics['Model'];
    if (model != null && model.isNotEmpty) params['model'] = model;

    if (params.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('这张图没有可套用的参数')));
      return;
    }
    pendingParams.value = params;
    shellTab.value = 0;
    Navigator.of(context).maybePop();
  }

  Future<void> _saveAsPreset() async {
    final v = _view;
    if (v == null || v.prompt.isEmpty) return;
    final ctl = TextEditingController(text: '来自图片 ${DateTime.now().month}/${DateTime.now().day}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('存成我的预设', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: ctl,
          maxLength: 40,
          style: const TextStyle(fontSize: 14),
          decoration: const InputDecoration(hintText: '预设名字'),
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
    try {
      final list = Store.localPresets;
      final nextId = list.fold<int>(
              0,
              (mx, e) => ((e['id'] as num?)?.toInt() ?? 0) > mx
                  ? ((e['id'] as num?)?.toInt() ?? 0)
                  : mx) +
          1;
      list.insert(0, {
        'id': nextId,
        'name': ctl.text.trim().isEmpty ? '图片参数' : ctl.text.trim(),
        'content': v.prompt,
        'negative': v.negative,
      });
      await Store.setLocalPresets(list);
      userPresetRev.value++;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已保存到本地预设')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('解析元数据')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Cat.blushSoft.withValues(alpha: .5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Cat.blush.withValues(alpha: .45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 17, color: Cat.roseDeep),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '图片在本地直接解析，不上传。若图片经过去隐私处理则不含参数，'
                      '所以从图库挑出来的图多半读不到东西。',
                      style:
                          TextStyle(fontSize: 12, color: Cat.ink, height: 1.65),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: Text(_busy ? '处理中…' : '从图库选一张'),
            ),
            if (_err != null) ...[
              const SizedBox(height: 14),
              Text(_err!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: _view?.isEmpty ?? true ? Cat.muted : Cat.danger,
                      height: 1.7)),
            ],
            if (_view != null) ..._buildResult(_view!),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildResult(MetaView v) {
    final out = <Widget>[];
    if (v.source.isNotEmpty) {
      out.add(const SizedBox(height: 18));
      out.add(CatLabel('来源'));
      out.add(Text(v.source,
          style: TextStyle(fontSize: 13.5, color: Cat.ink)));
    }
    if (v.basics.isNotEmpty) {
      out.add(const SizedBox(height: 18));
      out.add(CatLabel('参数'));
      out.add(Container(
        decoration: BoxDecoration(
          color: Cat.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Cat.line),
        ),
        child: Column(
          children: [
            for (var i = 0; i < v.basics.length; i++) ...[
              if (i > 0) Divider(height: 1, color: Cat.line, indent: 14, endIndent: 14),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Text(v.basics.keys.elementAt(i),
                        style: TextStyle(fontSize: 12.5, color: Cat.muted)),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        v.basics.values.elementAt(i),
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            color: Cat.ink,
                            fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ));
    }
    if (v.prompt.isNotEmpty) {
      out.add(const SizedBox(height: 18));
      out.add(CatLabel('提示词',
          trailing: TextButton(
            onPressed: () => _copy('提示词', v.prompt),
            child: const Text('复制', style: TextStyle(fontSize: 12)),
          )));
      out.add(Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Cat.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Cat.line),
        ),
        child: Text(v.prompt,
            style: TextStyle(fontSize: 13, color: Cat.ink, height: 1.65)),
      ));
    }
    if (v.negative.isNotEmpty) {
      out.add(const SizedBox(height: 16));
      out.add(CatLabel('负面提示词',
          trailing: TextButton(
            onPressed: () => _copy('负面提示词', v.negative),
            child: const Text('复制', style: TextStyle(fontSize: 12)),
          )));
      out.add(Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Cat.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Cat.line),
        ),
        child: Text(v.negative,
            style: TextStyle(fontSize: 12.5, color: Cat.muted, height: 1.6)),
      ));
    }
    if (v.raw.isNotEmpty) {
      out.add(const SizedBox(height: 18));
      out.add(InkWell(
        onTap: () => setState(() => _showRaw = !_showRaw),
        child: Row(
          children: [
            CatLabel('原始文本块'),
            const Spacer(),
            Icon(
                _showRaw
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: Cat.muted),
          ],
        ),
      ));
      if (_showRaw) {
        for (final e in v.raw.entries) {
          out.add(Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${e.key}: ${e.value.length > 400 ? '${e.value.substring(0, 400)}…' : e.value}',
              style: TextStyle(
                  fontSize: 11, color: Cat.muted, fontFamily: 'monospace', height: 1.5),
            ),
          ));
        }
      }
    }
    if (!v.isEmpty) {
      out.add(const SizedBox(height: 20));
      out.add(FilledButton.icon(
        onPressed: _apply,
        icon: const Icon(Icons.north_west_rounded, size: 18),
        label: const Text('套用到出图参数'),
      ));
      out.add(const SizedBox(height: 10));
      out.add(OutlinedButton.icon(
        onPressed: _saveAsPreset,
        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
        label: const Text('存成我的预设'),
      ));
    }
    out.add(const SizedBox(height: 10));
    out.add(Text(
      '原始字节：${_bytes?.length ?? 0} 字节',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 11, color: Cat.muted),
    ));
    out.add(Text(
      _path ?? '',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 10, color: Cat.muted),
    ));
    return out;
  }
}
