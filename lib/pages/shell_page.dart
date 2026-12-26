import 'package:material_ui/material_ui.dart';
import '../bus.dart';
import '../store.dart';
import '../studio_ui.dart';
import '../tagdict.dart';
import '../theme.dart';
import 'gen_page.dart';
import 'studio_gen_page.dart';
import 'local_gallery_page.dart';
import 'codex_page.dart';
import 'combo_page.dart';
import 'history_page.dart';
import 'settings_page.dart';

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    ownApiMode.value = Store.ownApiOn;
    // 启动后初始化内置离线标签词库（首次自动从内置资源解压，零联网）
    Future.delayed(const Duration(milliseconds: 800), () {
      TagDictService.initAndCheck();
    });
    TagDictService.notice.addListener(_onTagDictNotice);
    shellTab.addListener(_onExternalTab);
  }

  void _onTagDictNotice() {
    final msg = TagDictService.notice.value;
    if (msg.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _onExternalTab() {
    if (!mounted) return;
    final v = shellTab.value;
    final maxTabs = 6;
    if (v != _idx && v >= 0 && v < maxTabs) {
      setState(() => _idx = v);
    }
  }

  @override
  void dispose() {
    TagDictService.notice.removeListener(_onTagDictNotice);
    shellTab.removeListener(_onExternalTab);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appStudioUi,
      builder: (_, studio, _) => ValueListenableBuilder<bool>(
        valueListenable: ownApiMode,
        builder: (_, ownOn, _) =>
            studio ? _buildStudioShell(context) : _buildShell(context),
      ),
    );
  }

  /// Studio 光学毛玻璃双端外壳（PC 悬浮毛玻璃侧坞 / 手机底部悬浮毛玻璃 Dock）
  Widget _buildStudioShell(BuildContext context) {
    final pages = [
      const StudioGenPage(),
      const LocalGalleryPage(),
      const HistoryPage(),
      const ComboPage(),
      const CodexPage(),
      const SettingsPage(),
    ];

    final navItems = <(IconData, IconData, String)>[
      (Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, '出图'),
      (Icons.photo_library_outlined, Icons.photo_library_rounded, '图库'),
      (Icons.history_rounded, Icons.history_toggle_off_rounded, '历史'),
      (Icons.collections_bookmark_outlined, Icons.collections_bookmark_rounded, '组合库'),
      (Icons.menu_book_outlined, Icons.menu_book_rounded, '法典'),
      (Icons.pets_outlined, Icons.pets_rounded, '我的'),
    ];

    final wide = MediaQuery.sizeOf(context).width >= 840;

    if (wide) {
      return Scaffold(
        backgroundColor: const Color(0xFF090A0F),
        body: StudioBackdrop(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                StudioGlass(
                  radius: 22,
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                  child: SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.22),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            '猫',
                            style: TextStyle(
                              color: Color(0xFF090A0F),
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              children: List.generate(navItems.length, (i) {
                                final on = _idx == i;
                                final it = navItems[i];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      shellTab.value = i;
                                      setState(() => _idx = i);
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 9, horizontal: 4),
                                      decoration: BoxDecoration(
                                        color: on
                                            ? Colors.white.withValues(alpha: 0.16)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: on
                                              ? Colors.white.withValues(alpha: 0.24)
                                              : Colors.transparent,
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            on ? it.$2 : it.$1,
                                            size: 21,
                                            color: on
                                                ? Colors.white
                                                : const Color(0xFF9CA3B5),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            it.$3,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: on
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: on
                                                  ? Colors.white
                                                  : const Color(0xFF9CA3B5),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const StudioSwitchButton(compact: true),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: IndexedStack(index: _idx, children: pages),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 手机端：改挂左侧毛玻璃侧边导航抽屉（彻底解放底部空间，不再全部挤在底下）
    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      drawer: Drawer(
        width: 248,
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: StudioGlass(
          radius: 0,
          blur: 32,
          color: const Color(0xEB0E1018),
          border: Border(
            right: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          '猫',
                          style: TextStyle(
                            color: Color(0xFF090A0F),
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'XiaoMaoNAI Studio',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: ListView.builder(
                      itemCount: navItems.length,
                      itemBuilder: (ctx, i) {
                        final on = _idx == i;
                        final it = navItems[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              shellTab.value = i;
                              setState(() => _idx = i);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 11),
                              decoration: BoxDecoration(
                                color: on
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: on
                                      ? Colors.white.withValues(alpha: 0.24)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    on ? it.$2 : it.$1,
                                    size: 20,
                                    color: on
                                        ? Colors.white
                                        : const Color(0xFF9CA3B5),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    it.$3,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight:
                                          on ? FontWeight.w700 : FontWeight.w500,
                                      color: on
                                          ? Colors.white
                                          : const Color(0xFF9CA3B5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Divider(color: Colors.white.withValues(alpha: 0.10)),
                  const SizedBox(height: 8),
                  const Center(child: StudioSwitchButton()),
                ],
              ),
            ),
          ),
        ),
      ),
      body: StudioBackdrop(
        child: Column(
          children: [
            // 顶部独立毛玻璃极简导航条（彻底不遮挡子页面任何按钮与标题）
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                child: StudioGlass(
                  radius: 16,
                  blur: 24,
                  color: const Color(0xB8141722),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      Builder(
                        builder: (ctx) => InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Scaffold.of(ctx).openDrawer(),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.menu_rounded,
                                size: 18, color: Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        navItems[_idx.clamp(0, navItems.length - 1)].$3,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      const StudioSwitchButton(),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: IndexedStack(index: _idx, children: pages),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShell(BuildContext context) {
    final pages = [
      const GenPage(),
      const LocalGalleryPage(),
      const HistoryPage(),
      const ComboPage(),
      const CodexPage(),
      const SettingsPage(),
    ];

    final wide = MediaQuery.sizeOf(context).width >= 840;

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                color: Cat.card,
                border: Border(right: BorderSide(color: Cat.line)),
              ),
              child: NavigationRail(
                backgroundColor: Cat.card,
                selectedIndex: _idx,
                labelType: NavigationRailLabelType.all,
                indicatorColor: Cat.blushSoft,
                selectedIconTheme: IconThemeData(color: Cat.roseDeep),
                selectedLabelTextStyle: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Cat.roseDeep,
                ),
                unselectedLabelTextStyle: TextStyle(
                  fontSize: 11.5,
                  color: Cat.muted,
                ),
                leading: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 14),
                  child: Column(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Cat.blushSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.pets_rounded,
                            color: Cat.roseDeep, size: 22),
                      ),
                    ],
                  ),
                ),
                onDestinationSelected: (i) {
                  shellTab.value = i;
                  setState(() => _idx = i);
                },
                destinations: [
                  const NavigationRailDestination(
                    icon: Icon(Icons.auto_awesome_outlined),
                    selectedIcon: Icon(Icons.auto_awesome),
                    label: Text('出图'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.photo_library_outlined),
                    selectedIcon: Icon(Icons.photo_library),
                    label: Text('图库'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.history_rounded),
                    selectedIcon: Icon(Icons.history_toggle_off_rounded),
                    label: Text('历史'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.collections_bookmark_outlined),
                    selectedIcon: Icon(Icons.collections_bookmark),
                    label: Text('组合库'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.menu_book_outlined),
                    selectedIcon: Icon(Icons.menu_book_rounded),
                    label: Text('法典'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.pets_outlined),
                    selectedIcon: Icon(Icons.pets),
                    label: Text('我的'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(index: _idx, children: pages),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(index: _idx, children: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Cat.line)),
        ),
        child: NavigationBar(
          selectedIndex: _idx,
          onDestinationSelected: (i) {
            shellTab.value = i;
            setState(() => _idx = i);
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome),
              label: '出图',
            ),
            const NavigationDestination(
              icon: Icon(Icons.photo_library_outlined),
              selectedIcon: Icon(Icons.photo_library),
              label: '图库',
            ),
            const NavigationDestination(
              icon: Icon(Icons.history_rounded),
              selectedIcon: Icon(Icons.history_toggle_off_rounded),
              label: '历史',
            ),
            const NavigationDestination(
              icon: Icon(Icons.collections_bookmark_outlined),
              selectedIcon: Icon(Icons.collections_bookmark),
              label: '组合库',
            ),
            const NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: '法典',
            ),
            const NavigationDestination(
              icon: Icon(Icons.pets_outlined),
              selectedIcon: Icon(Icons.pets),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }
}
