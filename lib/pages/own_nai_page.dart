import 'package:material_ui/material_ui.dart';

import '../nai_client.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/nai_quota_banner.dart';

/// NovelAI 账号与反代基址配置页
///
/// Token 仅混淆保存在本机，请求直连 NovelAI 官方或你填写的自定义反代，不经过任何第三方服务器。
class OwnNaiPage extends StatefulWidget {
  const OwnNaiPage({super.key});

  @override
  State<OwnNaiPage> createState() => _OwnNaiPageState();
}

class _OwnNaiPageState extends State<OwnNaiPage> {
  final _tokenCtl = TextEditingController();
  final _imageBaseCtl = TextEditingController();
  final _accountBaseCtl = TextEditingController();

  bool _showToken = false;
  bool _checking = false;
  String? _msg;
  bool _msgOk = false;

  @override
  void initState() {
    super.initState();
    _tokenCtl.text = Store.naiToken;
    _imageBaseCtl.text = Store.naiImageBase;
    _accountBaseCtl.text = Store.naiAccountBase;
  }

  @override
  void dispose() {
    _tokenCtl.dispose();
    _imageBaseCtl.dispose();
    _accountBaseCtl.dispose();
    super.dispose();
  }

  void _say(String m, {bool ok = false}) {
    if (!mounted) return;
    setState(() {
      _msg = m;
      _msgOk = ok;
    });
  }

  Future<void> _saveOnly() async {
    await Store.setNaiToken(_tokenCtl.text.trim());
    await Store.setNaiImageBase(_imageBaseCtl.text.trim());
    await Store.setNaiAccountBase(_accountBaseCtl.text.trim());
    NaiQuotaStore.refresh(force: true);
    _say('配置已保存到本机', ok: true);
  }

  Future<void> _check() async {
    final tk = _tokenCtl.text.trim();
    if (tk.isEmpty) {
      _say('请先填写 NovelAI Persistent Token（pst- 开头）');
      return;
    }
    setState(() => _checking = true);
    await Store.setNaiToken(tk);
    await Store.setNaiImageBase(_imageBaseCtl.text.trim());
    await Store.setNaiAccountBase(_accountBaseCtl.text.trim());

    final r = await NaiClient.checkToken(
      tk,
      accountBase: _accountBaseCtl.text.trim(),
      imageBase: _imageBaseCtl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _checking = false);
    NaiQuotaStore.refresh(force: true);
    if (r['ok'] == true) {
      final anlas = r['anlas'];
      final v5 = r['v5Percent'];
      final tier = (r['tier'] ?? '').toString();
      _say(
        '连接成功${tier.isNotEmpty ? ' · $tier' : ''}'
        '${anlas != null ? ' · Anlas $anlas' : ''}'
        '${v5 != null ? ' · V5免费额度 $v5%' : ''}',
        ok: true,
      );
    } else {
      _say((r['message'] ?? '校验失败').toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('NovelAI 账号与反代配置')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Cat.blushSoft.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Cat.blush.withValues(alpha: .5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.verified_user_outlined,
                      size: 18, color: Cat.roseDeep),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'XiaoMaoNAI 是纯本地开源前端：你的 Token 仅保存在本机，'
                      '生图请求直接发往 NovelAI 官方（或你指定的反代地址），不经过任何中转或私有服务器。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.55,
                        color: Cat.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('NovelAI Persistent Token',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 6),
            TextField(
              controller: _tokenCtl,
              obscureText: !_showToken,
              decoration: InputDecoration(
                hintText: 'pst-xxxxxxxxxxxxxxxx...',
                suffixIcon: IconButton(
                  icon: Icon(_showToken
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined),
                  onPressed: () => setState(() => _showToken = !_showToken),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '获取方式：登录 NovelAI 官网 → User Settings → Account → Get Persistent API Token。',
              style: TextStyle(fontSize: 11.5, color: Cat.muted),
            ),
            const SizedBox(height: 20),
            Text('自定义生图反代地址（可选）',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 6),
            TextField(
              controller: _imageBaseCtl,
              decoration: const InputDecoration(
                hintText: '留空默认 https://image.novelai.net',
              ),
            ),
            const SizedBox(height: 14),
            Text('自定义账号查询反代地址（可选）',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 6),
            TextField(
              controller: _accountBaseCtl,
              decoration: const InputDecoration(
                hintText: '留空默认 https://api.novelai.net',
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _checking ? null : _check,
                    icon: _checking
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline_rounded,
                            size: 18),
                    label: Text(_checking ? '正在校验…' : '保存并校验 Token'),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: _saveOnly,
                  child: const Text('仅保存'),
                ),
              ],
            ),
            if (_msg != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_msgOk ? Colors.green : Cat.danger)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_msgOk ? Colors.green : Cat.danger)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _msg!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _msgOk ? Colors.green.shade700 : Cat.danger,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
