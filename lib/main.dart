import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app_info.dart';
import 'bus.dart';
import 'core/app_pages.dart';
import 'pages/shell_page.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();

  registerAppPages();

  // 0 跟随系统 / 1 浅色 / 2 深色
  final mode = Store.themeMode;
  if (mode == 2) {
    appDark.value = true;
  } else if (mode == 1) {
    appDark.value = false;
  } else {
    appDark.value =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
  }
  appStudioUi.value = Store.studioUi;
  ownApiMode.value = Store.ownApiOn;
  showSnippetsNotifier.value = Store.showPromptSnippets;

  runApp(const XiaomaoNaiApp());
}

class XiaomaoNaiApp extends StatelessWidget {
  const XiaomaoNaiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appStudioUi,
      builder: (context, studio, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: appDark,
          builder: (context, dark, _) {
            final effectiveDark = studio ? true : dark;
            Cat.apply(dark, isStudio: studio);

            SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  effectiveDark ? Brightness.light : Brightness.dark,
              statusBarBrightness:
                  effectiveDark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor:
                  studio ? const Color(0xFF090A0F) : Cat.card,
              systemNavigationBarIconBrightness:
                  effectiveDark ? Brightness.light : Brightness.dark,
            ));

            return MaterialApp(
              title: studio ? '$appName · Studio' : appName,
              debugShowCheckedModeBanner: false,
              locale: const Locale('zh', 'CN'),
              supportedLocales: const [Locale('zh', 'CN')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              theme: buildCatTheme(dark: false, studio: studio),
              darkTheme: buildCatTheme(dark: true, studio: studio),
              themeMode: effectiveDark ? ThemeMode.dark : ThemeMode.light,
              home: const ShellPage(),
            );
          },
        );
      },
    );
  }
}
