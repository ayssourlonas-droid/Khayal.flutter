import 'package:flutter/material.dart';

/// ألوان من نفس هوية تطبيق خيال (بنفسجي/أرجواني + أصفر ليموني).
class Pal {
  Pal._();
  static const bg = Color(0xFF0D0817);
  static const surface = Color(0xFF1A0F26);
  static const surface2 = Color(0xFF241433);
  static const purple = Color(0xFFB34DE6);
  static const magenta = Color(0xFFAD00BA);
  static const lime = Color(0xFFE7FF14);
  static const ok = Color(0xFF3DDC84);
  static const warn = Color(0xFFFFB74D);
  static const bad = Color(0xFFFF4D4D);
  static const info = Color(0xFF29B6F6);
  static const teal = Color(0xFF26C6DA);

  static const headerGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF3B0A52), Color(0xFF6A1B8F), Color(0xFFAD00BA)],
  );

  static ShapeBorder cardShape([Color? c]) => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: (c ?? purple).withOpacity(0.35)),
      );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Pal.purple,
    brightness: Brightness.dark,
  ).copyWith(
    primary: Pal.purple,
    secondary: Pal.lime,
    surface: Pal.surface,
  );
  final radius = BorderRadius.circular(14);
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Pal.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: Pal.surface,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: true,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Pal.surface2,
      // نص التلميح والعنوان الافتراضي: رمادي رقيق وخفيف، كي يتميّز عمّا يكتبه المستخدم فعلاً
      hintStyle: const TextStyle(color: Colors.white30, fontWeight: FontWeight.w300),
      labelStyle: const TextStyle(color: Colors.white38, fontWeight: FontWeight.w300),
      floatingLabelStyle: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w300),
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: radius, borderSide: BorderSide(color: Pal.purple.withOpacity(0.25))),
      focusedBorder: OutlineInputBorder(
          borderRadius: radius, borderSide: const BorderSide(color: Pal.purple, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pal.magenta,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Pal.purple,
        side: BorderSide(color: Pal.purple.withOpacity(0.6)),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Pal.ok : Colors.white54),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Pal.ok.withOpacity(0.35) : Colors.white12),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Pal.purple : null),
    ),
    dividerTheme: DividerThemeData(color: Pal.purple.withOpacity(0.25), thickness: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Pal.surface2,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: Pal.purple,
      linearTrackColor: Colors.white12,
      linearMinHeight: 4,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: Pal.purple,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
      iconColor: Pal.purple,
      collapsedIconColor: Colors.white54,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Pal.surface2,
      showDragHandle: true,
      dragHandleColor: Colors.white24,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Pal.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Pal.purple.withOpacity(0.25))),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Pal.surface2,
      side: BorderSide(color: Pal.purple.withOpacity(0.3)),
      shape: const StadiumBorder(),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: Pal.lime,
      foregroundColor: Colors.black,
    ),
  );
}
