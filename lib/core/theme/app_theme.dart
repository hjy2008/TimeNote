import 'package:flutter/material.dart';

/// 应用主题：深色渐变背景 + iOS 风格强调色
class AppTheme {
  AppTheme._();

  static const Color accent = Color(0xFF0A84FF); // iOS 蓝
  static const Color accentAlt = Color(0xFF6E5BFF); // 紫
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xB3FFFFFF);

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
