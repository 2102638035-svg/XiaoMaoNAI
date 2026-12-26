import 'package:material_ui/material_ui.dart';

import '../pages/about_page.dart';
import '../pages/censor_page.dart';
import '../pages/combo_page.dart';
import '../pages/diagnostics_page.dart';
import '../pages/guide_page.dart';
import '../pages/meta_page.dart';
import '../pages/own_api_page.dart';
import '../pages/own_nai_page.dart';
import '../pages/presets_page.dart';
import '../pages/toolbox_page.dart';
import 'features.dart';
import 'page_registry.dart';

/// 功能清单注册表
void registerAppPages() {
  PageRegistry.registerAll(<AppPage>[
    AppPage(
      key: 'naiConfig',
      title: 'NovelAI 账号与反代配置',
      subtitle: '配置 Persistent Token、自定义反代地址与查询 Anlas 余额',
      icon: Icons.key_rounded,
      group: '连接',
      order: 5,
      visible: () => Features.ownNai,
      builder: (_) => const OwnNaiPage(),
    ),
    AppPage(
      key: 'ownApi',
      title: 'OpenAI 兼容接口（可选）',
      subtitle: '可选切换为第三方 /v1/images/generations 兼容接口出图',
      icon: Icons.bolt_rounded,
      group: '连接',
      order: 6,
      visible: () => Features.ownApi,
      builder: (_) => const OwnApiPage(),
    ),
    AppPage(
      key: 'imgToolbox',
      title: 'Studio Lab 后期工作台',
      subtitle: '本地 AI 超分 · 自动打码 · 去隐私 · Gilbert2D 混淆 · 嵌字 · 批量流水线',
      icon: Icons.auto_fix_high_rounded,
      group: '创作',
      order: 9,
      builder: (_) => const ToolboxPage(),
    ),
    AppPage(
      key: 'combo',
      title: '组合库',
      subtitle: '常用场景词、人物词，一点就填',
      icon: Icons.collections_bookmark_outlined,
      group: '创作',
      order: 8,
      visible: () => false, // 已在主导航栏展示
      builder: (_) => const ComboPage(),
    ),
    AppPage(
      key: 'censor',
      title: '隐私打码',
      subtitle: 'AI 自动识别 + 手动框选遮挡，100% 本地处理',
      icon: Icons.blur_on_rounded,
      group: '创作',
      order: 15,
      visible: () => Features.censor,
      builder: (_) => const CensorPage(),
    ),
    AppPage(
      key: 'meta',
      title: '解析元数据',
      subtitle: '从 PNG / JPEG 读取 NovelAI / SD 出图参数并一键回填',
      icon: Icons.data_object_rounded,
      group: '创作',
      order: 18,
      visible: () => Features.metaParse,
      builder: (_) => const MetaPage(),
    ),
    AppPage(
      key: 'presets',
      title: '本地预设管理',
      subtitle: '管理自己常用的画风与正负面提示词模板（纯本地存储）',
      icon: Icons.bookmark_outline_rounded,
      group: '创作',
      order: 20,
      visible: () => Features.presets,
      builder: (_) => const PresetsPage(),
    ),
    AppPage(
      key: 'guide',
      title: '图文手册与抄作业',
      subtitle: '7 章图文教程 · 芯片权重沙盒 · 站位体验 · 8 套一键抄作业配方',
      icon: Icons.menu_book_outlined,
      group: '创作',
      order: 25,
      builder: (_) => const GuidePage(),
    ),
    AppPage(
      key: 'diagnostics',
      title: '环境与连通性诊断',
      subtitle: '查看本地离线资源状态、存储空间与 NovelAI 连通性',
      icon: Icons.troubleshoot_rounded,
      group: '系统',
      order: 45,
      visible: () => Features.diagnostics,
      builder: (_) => const DiagnosticsPage(),
    ),
    AppPage(
      key: 'about',
      title: '关于 XiaoMaoNAI',
      subtitle: '开源许可（GPL-3.0）与版本说明',
      icon: Icons.info_outline_rounded,
      group: '系统',
      order: 60,
      visible: () => Features.about,
      builder: (_) => const AboutPage(),
    ),
  ]);
}
