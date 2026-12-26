import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../ai_censor_engine.dart';
import '../ai_upscale_engine.dart';
import '../app_info.dart';
import '../bus.dart';
import '../desktop_utils.dart';
import '../save.dart';
import '../store.dart';
import '../tagdict.dart';
import '../theme.dart';

/// 应用设置页（纯本地开源版：外观、保存目录、内置离线词库、AI 模型缓存与创作偏好）
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key});

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  int _aiModelBytes = 0;
  int _aiModelCount = 0;
  int _dictBytes = 0;
  String _savePath = '';

  @override
  void initState() {
    super.initState();
    _loadLocalStats();
    if (DesktopUtils.isDesktop) _loadSavePath();
  }

  Future<void> _loadLocalStats() async {
    int mb = 0;
    int mc = 0;
    try {
      final dir = await getApplicationSupportDirectory();
      final sub = Directory('${dir.path}${Platform.pathSeparator}models');
      if (await sub.exists()) {
        await for (final f in sub.list()) {
          if (f is File && f.path.endsWith('.onnx')) {
            mb += await f.length();
            mc++;
          }
        }
      }
    } catch (_) {}
    final db = await TagDictService.dbSizeBytes();
    if (mounted) {
      setState(() {
        _aiModelBytes = mb;
        _aiModelCount = mc;
        _dictBytes = db;
      });
    }
  }

  Future<void> _loadSavePath() async {
    final p = await currentDesktopSavePath();
    if (mounted) setState(() => _savePath = p);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmClearAiModels() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清理已释放的 AI 模型缓存'),
        content: Text(
          '当前已释放 $_aiModelCount 个本地模型（共 ${(_aiModelBytes / 1024 / 1024).toStringAsFixed(1)} MB）。'
          '清理后可腾出磁盘空间，下次使用时会自动从内置资源重新释放，无需联网。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认清理'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AiUpscaleEngine.clearAllCache();
    await AiCensorEngine.clearCache();
    await _loadLocalStats();
    _snack('已清理本地模型释放缓存');
  }

  Future<void> _pickSaveDir() async {
    final chosen = await DesktopUtils.pickFolder(initialDir: _savePath);
    if (chosen == null || chosen.isEmpty) return;
    await Store.setSaveDir(chosen);
    await _loadSavePath();
    _snack('图片保存目录已改为：$chosen');
  }

  Future<void> _setTheme(int mode) async {
    await Store.setThemeMode(mode);
    if (mode == 2) {
      appDark.value = true;
    } else if (mode == 1) {
      appDark.value = false;
    } else {
      appDark.value =
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = DesktopUtils.isDesktop;
    final themeMode = Store.themeMode;

    return Scaffold(
      appBar: AppBar(title: const Text('应用设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
        children: [
          const CatLabel('外观与界面'),
          Container(
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: appStudioUi,
                  builder: (_, studio, __) => SwitchListTile(
                    secondary: Icon(Icons.auto_awesome_rounded,
                        color: Cat.roseDeep, size: 20),
                    title: Text('Studio 光学毛玻璃 UI',
                        style: TextStyle(fontSize: 14, color: Cat.ink)),
                    subtitle: Text('关闭可随时无损切回经典原版工作台',
                        style: TextStyle(fontSize: 11.5, color: Cat.muted)),
                    value: studio,
                    onChanged: (v) async {
                      await Store.setStudioUi(v);
                      appStudioUi.value = v;
                    },
                  ),
                ),
                Divider(height: 1, color: Cat.line),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('经典版明暗主题',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Cat.ink)),
                      const SizedBox(height: 10),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('跟随系统')),
                          ButtonSegment(value: 1, label: Text('浅色')),
                          ButtonSegment(value: 2, label: Text('深色')),
                        ],
                        selected: {themeMode},
                        onSelectionChanged: (s) => _setTheme(s.first),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const CatLabel('创作偏好'),
          Container(
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(Icons.auto_fix_normal_rounded,
                      color: Cat.roseDeep, size: 20),
                  title: Text('出图页显示词包与通配符入口',
                      style: TextStyle(fontSize: 14, color: Cat.ink)),
                  subtitle: Text('在正面提示词上方显示快捷词包与 __通配符__ 按钮',
                      style: TextStyle(fontSize: 11.5, color: Cat.muted)),
                  value: Store.showPromptSnippets,
                  onChanged: (v) async {
                    await Store.setShowPromptSnippets(v);
                    showSnippetsNotifier.value = v;
                    setState(() {});
                  },
                ),
                Divider(height: 1, color: Cat.line),
                ListTile(
                  leading: Icon(Icons.school_outlined,
                      color: Cat.roseDeep, size: 20),
                  title: Text('重播新手交互引导',
                      style: TextStyle(fontSize: 14, color: Cat.ink)),
                  subtitle: Text('返回出图页重新演示工作台重点功能',
                      style: TextStyle(fontSize: 11.5, color: Cat.muted)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: Cat.muted),
                  onTap: () {
                    replayTourRev.value++;
                    shellTab.value = 0;
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ),

          if (isDesktop) ...[
            const SizedBox(height: 18),
            const CatLabel('桌面端保存设置'),
            Container(
              decoration: BoxDecoration(
                color: Cat.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Cat.line),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.folder_outlined,
                        color: Cat.roseDeep, size: 20),
                    title: Text('图片保存目录',
                        style: TextStyle(fontSize: 14, color: Cat.ink)),
                    subtitle: Text(
                      _savePath.isEmpty ? '默认系统图片目录' : _savePath,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: Cat.muted),
                    ),
                    trailing: TextButton(
                      onPressed: _pickSaveDir,
                      child: const Text('更改'),
                    ),
                  ),
                  Divider(height: 1, color: Cat.line),
                  SwitchListTile(
                    secondary: Icon(Icons.save_alt_rounded,
                        color: Cat.roseDeep, size: 20),
                    title: Text('出图后自动保存到本地目录',
                        style: TextStyle(fontSize: 14, color: Cat.ink)),
                    value: Store.autoSaveDesktop,
                    onChanged: (v) async {
                      await Store.setAutoSaveDesktop(v);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 18),
          const CatLabel('内置离线资源与缓存'),
          Container(
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.menu_book_rounded,
                      color: Cat.roseDeep, size: 20),
                  title: Text('内置 Danbooru 离线标签词库',
                      style: TextStyle(fontSize: 14, color: Cat.ink)),
                  subtitle: Text(
                    _dictBytes > 0
                        ? '已就绪（${(_dictBytes / 1024 / 1024).toStringAsFixed(1)} MB · 纯离线）'
                        : '首次启动自动从内置资源释放，无需联网',
                    style: TextStyle(fontSize: 11.5, color: Cat.muted),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      await TagDictService.initAndCheck();
                      await _loadLocalStats();
                      _snack('内置离线词库已检查就绪');
                    },
                    child: const Text('校验'),
                  ),
                ),
                Divider(height: 1, color: Cat.line),
                ListTile(
                  leading: Icon(Icons.memory_rounded,
                      color: Cat.roseDeep, size: 20),
                  title: Text('本地 AI 模型释放缓存',
                      style: TextStyle(fontSize: 14, color: Cat.ink)),
                  subtitle: Text(
                    _aiModelCount > 0
                        ? '已释放 $_aiModelCount 个模型（${(_aiModelBytes / 1024 / 1024).toStringAsFixed(1)} MB）'
                        : '4 个超分/打码模型已内置，使用时自动按需释放',
                    style: TextStyle(fontSize: 11.5, color: Cat.muted),
                  ),
                  trailing: _aiModelCount > 0
                      ? TextButton(
                          onPressed: _confirmClearAiModels,
                          child: const Text('清理'),
                        )
                      : null,
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Cat.line),
            ),
            child: Text(
              '$appDisplayName v$appVersionName+$appVersionCode · $appLicense 开源版 · 纯本地零私有服务器',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Cat.muted),
            ),
          ),
        ],
      ),
    );
  }
}
