import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../own_api.dart';
import '../store.dart';
import '../theme.dart';

/// 自带接口出图 · 设置页
///
/// 用户填 OpenAI 兼容接口的 URL / Key / 模型，保存后打开开关，
/// 主出图页就直接走他自己的接口，**完全不经过本站服务器**。
class OwnApiPage extends StatefulWidget {
  const OwnApiPage({super.key});

  @override
  State<OwnApiPage> createState() => _OwnApiPageState();
}

class _OwnApiPageState extends State<OwnApiPage> {
  final _urlCtl = TextEditingController();
  final _keyCtl = TextEditingController();
  final _modelCtl = TextEditingController();

  bool _on = false;
  bool _pass = false;
  bool _showKey = false;
  bool _busy = false;
  bool _pulling = false;
  String? _hint;
  String? _err;
  List<String> _models = const [];

  @override
  void initState() {
    super.initState();
    _urlCtl.text = Store.ownApiUrl;
    _keyCtl.text = Store.ownApiKey;
    _modelCtl.text = Store.ownApiModel;
    _on = Store.ownApiOn;
    _pass = Store.ownApiPass;
  }

  @override
  void dispose() {
    _urlCtl.dispose();
    _keyCtl.dispose();
    _modelCtl.dispose();
    super.dispose();
  }

  void _say(String s, {bool err = false}) {
    setState(() {
      if (err) {
        _err = s;
        _hint = null;
      } else {
        _hint = s;
        _err = null;
      }
    });
  }

  Future<void> _pull() async {
    if (_pulling) return;
    setState(() {
      _pulling = true;
      _err = null;
      _hint = '正在拉取模型列表…';
    });
    try {
      final list = await OwnApi.models(
        baseUrl: _urlCtl.text,
        key: _keyCtl.text,
      );
      setState(() {
        _models = list;
        _hint = list.isEmpty ? '接口没有返回模型' : '拉到 ${list.length} 个模型';
      });
    } catch (e) {
      setState(() {
        _err = e.toString().replaceFirst('Exception: ', '');
        _hint = null;
      });
    } finally {
      if (mounted) setState(() => _pulling = false);
    }
  }

  Future<void> _save() async {
    final url = _urlCtl.text.trim();
    if (_on) {
      if (url.isEmpty) {
        _say('打开自带接口时，接口地址不能为空', err: true);
        return;
      }
      if (OwnApi.normalize(url).isEmpty) {
        _say('地址看着不对', err: true);
        return;
      }
    }
    setState(() {
      _busy = true;
      _err = null;
      _hint = '保存中…';
    });
    try {
      await Store.setOwnApiUrl(url);
      await Store.setOwnApiKey(_keyCtl.text.trim());
      await Store.setOwnApiModel(_modelCtl.text.trim());
      await Store.setOwnApiPass(_pass);
      await Store.setOwnApiOn(_on);
      ownApiMode.value = _on;
      if (!mounted) return;
      _say(_on ? '已保存，回到出图页就会用你的接口' : '已关闭自带接口，恢复使用站内出图');
    } catch (e) {
      _say('保存失败：$e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('自带接口出图')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          // 说明
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Cat.blushSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('这是什么',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Cat.roseDeep)),
                const SizedBox(height: 6),
                Text(
                  '填一个 OpenAI 兼容的出图接口（比如各种中转站、自己搭的跑图站），'
                  '打开开关后出图直接用这个接口，不经过我们的服务器。',
                  style: TextStyle(fontSize: 12.5, color: Cat.ink, height: 1.75),
                ),
                const SizedBox(height: 6),
                Text(
                  '⚠️ 开关打开时，站内的预设、画风、水印、额度、历史、图库全部停用，'
                  '因为那些都要经过服务器。',
                  style: TextStyle(fontSize: 12, color: Cat.danger, height: 1.7),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // 主开关
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Cat.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('用我自己的接口出图',
                          style:
                              TextStyle(fontSize: 14, color: Cat.ink)),
                      const SizedBox(height: 2),
                      Text(
                          Store.guestMode
                              ? '游客模式仅支持自带接口出图，登录账号后可关闭'
                              : '打开后主页面不再走服务器',
                          style: TextStyle(
                              fontSize: 11.5, color: Cat.muted)),
                    ],
                  ),
                ),
                Switch(
                  value: Store.guestMode ? true : _on,
                  activeThumbColor: Cat.roseDeep,
                  onChanged: Store.guestMode
                      ? null
                      : (v) async {
                          setState(() => _on = v);
                          if (!v) {
                            await Store.setOwnApiOn(false);
                            ownApiMode.value = false;
                            if (mounted) {
                              _say('已关闭自带接口，恢复使用站内出图');
                            }
                          }
                        },
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          Text('接口地址',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Cat.muted)),
          const SizedBox(height: 6),
          TextField(
            controller: _urlCtl,
            keyboardType: TextInputType.url,
            style: const TextStyle(fontSize: 13.5),
            decoration: const InputDecoration(
              hintText: '例如 https://api.xxx.com',
              helperText: '填到域名就行，末尾会自动补 /v1/images/generations',
              helperStyle: TextStyle(fontSize: 10.5),
            ),
          ),
          const SizedBox(height: 16),

          Text('API Key',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Cat.muted)),
          const SizedBox(height: 6),
          TextField(
            controller: _keyCtl,
            obscureText: !_showKey,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'sk-...',
              suffixIcon: IconButton(
                icon: Icon(
                    _showKey
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    size: 18),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Text('模型名',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Cat.muted)),
              const Spacer(),
              TextButton(
                onPressed: _pulling ? null : _pull,
                child: Text(_pulling ? '拉取中…' : '拉取列表',
                    style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          TextField(
            controller: _modelCtl,
            style: const TextStyle(fontSize: 13.5),
            decoration: const InputDecoration(
              hintText: '例如 nano-banana / dall-e-3',
            ),
          ),
          if (_models.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _models
                  .take(30)
                  .map((m) => ActionChip(
                        label: Text(m, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () {
                          setState(() => _modelCtl.text = m);
                        },
                      ))
                  .toList(),
            ),
          ],
          const SizedBox(height: 18),

          // 透传开关
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Cat.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('透传额外参数',
                          style: TextStyle(fontSize: 13.5, color: Cat.ink)),
                      const SizedBox(height: 2),
                      Text('把步数 / CFG / 负面词 / 采样器一起发过去，'
                          '只有对方支持时才有效',
                          style: TextStyle(
                              fontSize: 11, color: Cat.muted, height: 1.5)),
                    ],
                  ),
                ),
                Switch(
                  value: _pass,
                  activeThumbColor: Cat.roseDeep,
                  onChanged: (v) => setState(() => _pass = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? '保存中…' : '保存'),
          ),

          if (_hint != null) ...[
            const SizedBox(height: 12),
            Text(_hint!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Cat.success)),
          ],
          if (_err != null) ...[
            const SizedBox(height: 12),
            Text(_err!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Cat.danger)),
          ],
        ],
      ),
    );
  }
}
