import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../core/page_registry.dart';
import '../nai_client.dart';
import '../store.dart';
import '../theme.dart';
import 'app_settings_page.dart';
import 'own_nai_page.dart';

/// 「我的」功能总览页（纯本地开源版，无私有账号登录/签到）
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _statusLine = '';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    if (Store.naiToken.isNotEmpty) {
      _refreshNaiStatus();
    }
  }

  Future<void> _refreshNaiStatus() async {
    if (_checking || Store.naiToken.isEmpty) return;
    setState(() => _checking = true);
    final r = await NaiClient.checkToken(
      Store.naiToken,
      accountBase: Store.naiAccountBase,
    );
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (r['ok'] == true) {
        final tier = (r['tier'] ?? '').toString();
        final anlas = r['anlas'];
        _statusLine =
            '已连接${tier.isNotEmpty ? ' · $tier' : ''}${anlas != null ? ' · $anlas Anlas' : ''}';
      } else {
        _statusLine = (r['message'] ?? '连接异常').toString();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final grouped = PageRegistry.grouped();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('我的与工具'),
        actions: [
          IconButton(
            tooltip: '应用设置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AppSettingsPage()),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          // 顶部 NAI 连接状态卡
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const OwnNaiPage()),
              );
              if (mounted) {
                setState(() {});
                if (Store.naiToken.isNotEmpty) _refreshNaiStatus();
              }
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Cat.line),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset('assets/icon.png', width: 48, height: 48),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appDisplayName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Cat.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          Store.naiToken.isEmpty
                              ? '点击填写 NovelAI Persistent Token 开始出图'
                              : (_statusLine.isEmpty
                                  ? '已配置 NovelAI Token（点击查看或校验）'
                                  : _statusLine),
                          style: TextStyle(fontSize: 12.5, color: Cat.muted),
                        ),
                      ],
                    ),
                  ),
                  if (_checking)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(Icons.chevron_right_rounded, color: Cat.muted),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 快捷外观 / 接口开关条
          ValueListenableBuilder<bool>(
            valueListenable: appStudioUi,
            builder: (_, studio, __) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Cat.line),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 18, color: Cat.roseDeep),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      studio ? '当前：Studio 光学毛玻璃 UI' : '当前：经典原版 UI',
                      style: TextStyle(fontSize: 13.5, color: Cat.ink),
                    ),
                  ),
                  Switch(
                    value: studio,
                    onChanged: (v) async {
                      await Store.setStudioUi(v);
                      appStudioUi.value = v;
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          for (final entry in grouped.entries) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                entry.key,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Cat.muted,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < entry.value.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: Cat.line),
                    ListTile(
                      leading: Icon(entry.value[i].icon,
                          size: 21, color: Cat.roseDeep),
                      title: Text(
                        entry.value[i].title,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Cat.ink),
                      ),
                      subtitle: (entry.value[i].subtitle ?? '').isNotEmpty
                          ? Text(
                              entry.value[i].subtitle!,
                              style:
                                  TextStyle(fontSize: 12, color: Cat.muted),
                            )
                          : null,
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: Cat.muted),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: entry.value[i].builder),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
