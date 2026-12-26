import 'package:material_ui/material_ui.dart';

/// 小猫绘图配色
///
/// 明暗两套：`Cat.apply(true)` 切换到深色。
/// 这些是可变静态字段（不是 const），所以用到它们的组件不能写 const。
class Cat {
  static bool dark = false;
  static bool studio = false;

  static Color cream = const Color(0xFFFFF6F0);
  static Color creamDeep = const Color(0xFFFFEDE3);
  static Color blush = const Color(0xFFFFC7D8);
  static Color blushSoft = const Color(0xFFFFE4EC);
  static Color rose = const Color(0xFFE099AC);
  static Color roseDeep = const Color(0xFFC97B93);
  static Color ink = const Color(0xFF4A3A34);
  static Color muted = const Color(0xFF9A8A83);
  static Color card = const Color(0xFFFFFDFB);
  static Color line = const Color(0xFFF2E4DC);
  static Color success = const Color(0xFF67A98A);
  static Color danger = const Color(0xFFD98A8A);
  static Color gradTop = const Color(0xFFFFEDE3);
  static Color gradMid = const Color(0xFFFFD9E4);

  static void apply(bool isDark, {bool isStudio = false}) {
    studio = isStudio;
    if (isStudio) {
      dark = true;
      cream = const Color(0xFF090A0F);
      creamDeep = const Color(0xFF12141E);
      blush = const Color(0xFFE5E7F0);
      blushSoft = const Color(0x24FFFFFF);
      rose = const Color(0xFFFFFFFF);
      roseDeep = const Color(0xFFFFFFFF);
      ink = const Color(0xFFF5F6FA);
      muted = const Color(0xFF9CA3B5);
      card = const Color(0xB8161923);
      line = const Color(0x22FFFFFF);
      success = const Color(0xFF34D399);
      danger = const Color(0xFFF87171);
      gradTop = const Color(0xFF101524);
      gradMid = const Color(0xFF151226);
      return;
    }
    dark = isDark;
    if (isDark) {
      cream = const Color(0xFF171413);
      creamDeep = const Color(0xFF211C1A);
      blush = const Color(0xFFDB93AB);
      blushSoft = const Color(0xFF35262C);
      rose = const Color(0xFFDB93AB);
      roseDeep = const Color(0xFFE7A3B9);
      ink = const Color(0xFFF2EDE8);
      muted = const Color(0xFF9B8F88);
      card = const Color(0xFF221E1C);
      line = const Color(0xFF393230);
      success = const Color(0xFF7FC2A3);
      danger = const Color(0xFFE49595);
      gradTop = const Color(0xFF2A2023);
      gradMid = const Color(0xFF241C20);
    } else {
      cream = const Color(0xFFFFF6F0);
      creamDeep = const Color(0xFFFFEDE3);
      blush = const Color(0xFFFFC7D8);
      blushSoft = const Color(0xFFFFE4EC);
      rose = const Color(0xFFE099AC);
      roseDeep = const Color(0xFFC97B93);
      ink = const Color(0xFF4A3A34);
      muted = const Color(0xFF9A8A83);
      card = const Color(0xFFFFFDFB);
      line = const Color(0xFFF2E4DC);
      success = const Color(0xFF67A98A);
      danger = const Color(0xFFD98A8A);
      gradTop = const Color(0xFFFFEDE3);
      gradMid = const Color(0xFFFFD9E4);
    }
  }
}

/// 当前是否深色（全局）
final ValueNotifier<bool> appDark = ValueNotifier<bool>(false);

/// 当前是否启用 Studio 光学毛玻璃新版 UI（全局，随时可切回经典原版）
final ValueNotifier<bool> appStudioUi = ValueNotifier<bool>(true);

ThemeData buildCatTheme({bool dark = false, bool studio = false}) {
  final effectiveDark = studio ? true : dark;
  final brightness = effectiveDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: studio ? const Color(0xFF60A5FA) : Cat.blush,
    brightness: brightness,
  ).copyWith(
    primary: Cat.roseDeep,
    secondary: Cat.blush,
    surface: Cat.card,
    onSurface: Cat.ink,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);

  return base.copyWith(
    scaffoldBackgroundColor: Cat.cream,
    textTheme: base.textTheme.apply(
      bodyColor: Cat.ink,
      displayColor: Cat.ink,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: studio ? const Color(0xCC0D0F17) : Cat.cream,
      foregroundColor: Cat.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: Cat.ink,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: .4,
      ),
    ),
    cardTheme: CardThemeData(
      color: Cat.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(studio ? 20 : 18),
        side: BorderSide(color: Cat.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: studio ? const Color(0x10FFFFFF) : Cat.card,
      hintStyle: TextStyle(color: Cat.muted, fontSize: 14),
      labelStyle: TextStyle(color: Cat.muted, fontSize: 13.5),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(studio ? 14 : 16),
        borderSide: BorderSide(color: Cat.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(studio ? 14 : 16),
        borderSide: BorderSide(color: Cat.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(studio ? 14 : 16),
        borderSide: BorderSide(
          color: studio ? Colors.white.withValues(alpha: 0.45) : Cat.rose,
          width: 1.5,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: studio ? Colors.white : Cat.roseDeep,
        foregroundColor: studio
            ? const Color(0xFF090A0F)
            : (effectiveDark ? const Color(0xFF241A20) : Colors.white),
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(studio ? 999 : 16),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: studio ? Colors.white : Cat.roseDeep,
        side: BorderSide(
          color: studio ? Colors.white.withValues(alpha: 0.24) : Cat.blush,
          width: 1.2,
        ),
        minimumSize: const Size.fromHeight(46),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(studio ? 999 : 16),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: studio
          ? const Color(0xE8161923)
          : (effectiveDark ? const Color(0xFFEDE7E2) : Cat.ink),
      contentTextStyle: TextStyle(
        color: studio
            ? Colors.white
            : (effectiveDark ? const Color(0xFF231E1C) : Colors.white),
        fontSize: 13.5,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(studio ? 999 : 14),
        side: studio ? BorderSide(color: Cat.line) : BorderSide.none,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Cat.card,
      indicatorColor: Cat.blushSoft,
      elevation: 0,
      height: 66,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          color: states.contains(WidgetState.selected)
              ? Cat.roseDeep
              : Cat.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? Cat.roseDeep
              : Cat.muted,
        ),
      ),
    ),
    dividerTheme: DividerThemeData(color: Cat.line, thickness: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: studio ? const Color(0xF0141722) : Cat.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Cat.line),
      ),
    ),
    iconTheme: IconThemeData(color: Cat.ink),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: Cat.rose),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: studio ? Colors.white : Cat.rose,
      thumbColor: studio ? Colors.white : Cat.rose,
      inactiveTrackColor:
          studio ? Colors.white.withValues(alpha: 0.16) : Cat.line,
      trackHeight: studio ? 3.5 : null,
      activeTickMarkColor: Cat.card,
      inactiveTickMarkColor: Cat.card,
    ),
    switchTheme: studio
        ? SwitchThemeData(
            thumbColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.selected)
                    ? const Color(0xFF090A0F)
                    : Colors.white.withValues(alpha: 0.8)),
            trackColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.selected)
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.16)),
            trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.selected)
                    ? Colors.transparent
                    : Colors.white.withValues(alpha: 0.22)),
          )
        : null,
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Cat.roseDeep),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: studio ? const Color(0x10FFFFFF) : Cat.card,
      selectedColor: studio ? Colors.white : Cat.blushSoft,
      side: BorderSide(color: Cat.line),
      labelStyle: TextStyle(color: Cat.ink, fontSize: 12.5),
    ),
  );
}

/// 统一的“小标题”样式
class CatLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const CatLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: Cat.blush,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Cat.ink,
              letterSpacing: .3,
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}
