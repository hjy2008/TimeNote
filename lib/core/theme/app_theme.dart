import 'package:flutter/material.dart';

/// 应用主题：深色渐变背景 + iOS 风格强调色
class AppTheme {
  AppTheme._();

  static const Color accent = Color(0xFF0A84FF); // iOS 蓝
  static const Color accentAlt = Color(0xFF6E5BFF); // 紫
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xB3FFFFFF);

  /// 浅色模式文字（墨色）
  static const Color ink = Color(0xFF141821);

  /// 浅色模式背景渐变（晨雾蓝灰）
  static const LinearGradient backgroundGradientLight = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFFDCE3F3),
      Color(0xFFE6EBF8),
      Color(0xFFD8DFEF),
      Color(0xFFEAEFF9),
    ],
    stops: [0.0, 0.4, 0.75, 1.0],
  );

  /// 背景渐变（深空蓝紫），为玻璃提供可折射的底色
  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF070B1A),
      Color(0xFF0E1533),
      Color(0xFF1A2350),
      Color(0xFF241A4A),
    ],
    stops: [0.0, 0.4, 0.75, 1.0],
  );

  static ThemeData light() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFFDCE3F3),
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        secondary: accentAlt,
        surface: const Color(0xFFE6EBF8),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: ink,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFF070B1A),
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        secondary: accentAlt,
        surface: const Color(0xFF0E1533),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: textPrimary,
      ),
    );
  }
}

/// 自适应前景色：跟随系统深浅色模式。
/// 深色 = 白系文字/填充；浅色 = 墨色文字/低透明度深色填充（iOS 浅色玻璃惯例）。
extension AppAdaptiveColor on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  Color fg(double opacity) => isDark
      ? Colors.white.withOpacity(opacity)
      : AppTheme.ink.withOpacity(opacity);
}
