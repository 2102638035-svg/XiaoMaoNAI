import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../theme.dart';

/// 关于 XiaoMaoNAI（开源离线优先 NovelAI 前端）
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于 XiaoMaoNAI')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset('assets/icon.png', width: 68, height: 68),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    appDisplayName,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Cat.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'v$appVersionName (build $appVersionCode) · $appLicense 开源协议',
                    style: TextStyle(fontSize: 12.5, color: Cat.muted),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '一款专职 NovelAI 的跨平台（Android / Windows）开源离线优先创作前端。\n'
                    '无任何私有后端服务器，除请求你配置的 NovelAI / 模型接口外零额外联网，'
                    '完整词库、离线法典与 ONNX 本地超分/打码引擎均开箱即用。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: Cat.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _infoCard(
              '开源许可（GPL-3.0）',
              '本项目以 GNU General Public License v3.0 协议开源。'
                  '你可以自由使用、学习、修改与分发，但任何基于本项目发布的修改版本亦须以 GPL-3.0 协议开放源代码。',
            ),
            const SizedBox(height: 12),
            _infoCard(
              '隐私与网络边界',
              '• Token、提示词、图库、历史、预设均 100% 存储在你的本机设备中。\n'
                  '• 不收集任何遥测数据，不连接任何第三方统计或私有更新服务器。\n'
                  '• 唯一网络出口为你主动触发的 NovelAI 官方（或自定义反代）/ OpenAI 兼容生图请求。',
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoCard(String title, String body) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Cat.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Cat.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Cat.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(fontSize: 12.5, height: 1.6, color: Cat.muted),
          ),
        ],
      ),
    );
  }
}
