import 'package:material_ui/material_ui.dart';

/// 一个可注册的页面入口
///
/// 加新功能的完整流程：
///   1. 在 lib/pages/ 下写你的新页面
///   2. 打开 lib/core/app_pages.dart，register 一条 AppPage
///   3. 完成 —— 「我的」页面会自动出现这个入口
///
/// 不需要改 settings_page.dart，也不需要改任何现有页面。
class AppPage {
  final String key;
  final String title;

  /// 副标题，一句话说明这功能干什么
  final String? subtitle;

  final IconData icon;

  /// 分组标题（「创作」「账号」…），默认归到「更多功能」
  final String? group;

  /// 是否显示。返回 false 就藏起来，配合 Features 用。
  final bool Function()? visible;

  /// 排序，小的在上面
  final int order;

  final WidgetBuilder builder;

  const AppPage({
    required this.key,
    required this.title,
    required this.icon,
    required this.builder,
    this.subtitle,
    this.group,
    this.visible,
    this.order = 100,
  });

  bool get shown => visible?.call() ?? true;
}

/// 页面注册表（全局单例）
class PageRegistry {
  static final List<AppPage> _all = <AppPage>[];

  /// 注册（同 key 会覆盖，方便热更新式替换）
  static void register(AppPage page) {
    _all.removeWhere((e) => e.key == page.key);
    _all.add(page);
    _all.sort((a, b) => a.order.compareTo(b.order));
  }

  static void registerAll(List<AppPage> pages) {
    for (final p in pages) {
      register(p);
    }
  }

  static List<AppPage> get all => List<AppPage>.unmodifiable(_all);

  static List<AppPage> visible() => _all.where((e) => e.shown).toList();

  /// 按分组返回，保持注册顺序
  static Map<String, List<AppPage>> grouped() {
    final out = <String, List<AppPage>>{};
    for (final p in visible()) {
      final g = p.group ?? '更多功能';
      out.putIfAbsent(g, () => <AppPage>[]).add(p);
    }
    return out;
  }

  static AppPage? find(String key) {
    for (final p in _all) {
      if (p.key == key) return p;
    }
    return null;
  }
}
