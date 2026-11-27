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
      extensions: const [AppPalette.light],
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
      extensions: const [AppPalette.dark],
    );
  }
}

/// 自适应前景色：跟随系统深浅色模式。
/// 深色 = 白系文字/填充；浅色 = 墨色文字/低透明度深色填充（iOS 浅色玻璃惯例）。
extension AppAdaptiveColor on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// 当前配色：深浅色切换时由 AnimatedTheme 逐帧插值，
  /// 所以背景渐变、文字、卡片、描边都是渐变过去，不会瞬间跳变。
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ??
      (isDark ? AppPalette.dark : AppPalette.light);

  Color fg(double opacity) => palette.fg(opacity);
}

/// 深浅色调色板：只存一个进度 t（0=浅色，1=深色），
/// 颜色都在浅色值与深色值之间按 t 插值。
///
/// 挂在 ThemeData.extensions 上：MaterialApp 切主题时 AnimatedTheme 会调用
/// [lerp]，让 t 从 0 平滑走到 1（或反向），整页颜色随之过渡。
class AppPalette extends ThemeExtension<AppPalette> {
  /// 0 = 浅色，1 = 深色；切换动画进行中被逐帧插值
  final double t;

  const AppPalette([this.t = 0]);

  static const AppPalette light = AppPalette(0);
  static const AppPalette dark = AppPalette(1);

  /// 在浅色值与深色值之间插值
  Color mix(Color light, Color dark) => Color.lerp(light, dark, t)!;

  /// 在浅色数值与深色数值之间插值（透明度等）
  double mixD(double light, double dark) => _mixD(light, dark, t);

  /// 前景基色：浅色 = 墨色，深色 = 白
  Color get ink => mix(AppTheme.ink, Colors.white);

  Color fg(double opacity) => ink.withOpacity(opacity);

  /// 玻璃卡片填充（tint 为各卡片自己的不透明度档位）
  Color cardFill(double tint) {
    final c = tint.clamp(0.0, 0.5).toDouble();
    return mix(
      Colors.white.withOpacity(0.52 + 0.12 * c),
      Colors.white.withOpacity(0.06 + 0.10 * c),
    );
  }

  /// 玻璃卡片描边
  Color get cardBorder =>
      mix(AppTheme.ink.withOpacity(0.10), Colors.white.withOpacity(0.14));

  /// 玻璃卡片投影
  Color get cardShadow => Colors.black.withOpacity(mixD(0.08, 0.30));

  /// 页面背景渐变（晨雾蓝灰 ⇄ 深空蓝紫），四段颜色逐段插值
  LinearGradient get background => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          for (var i = 0;
              i < AppTheme.backgroundGradient.colors.length;
              i++)
            mix(
              AppTheme.backgroundGradientLight.colors[i],
              AppTheme.backgroundGradient.colors[i],
            ),
        ],
        stops: AppTheme.backgroundGradient.stops,
      );

  /// 背景点阵颜色
  Color get dotColor => mix(const Color(0x0A141821), const Color(0x07FFFFFF));

  /// 暗角颜色
  Color get vignetteColor => Colors.black.withOpacity(mixD(0.14, 0.38));

  /// 不透明浮层（弹窗）背景 / 描边 / 投影
  Color get sheetFill => mix(Colors.white, const Color(0xFF181B22));
  Color get sheetBorder =>
      mix(AppTheme.ink.withOpacity(0.08), Colors.white.withOpacity(0.10));
  Color get sheetShadow => Colors.black.withOpacity(mixD(0.18, 0.45));

  /// 中间层浮层（长按菜单 / 输入卡）
  Color get panelFill => mix(Colors.white, const Color(0xFF1C2440));

  @override
  AppPalette copyWith({double? t}) => AppPalette(t ?? this.t);

  @override
  AppPalette lerp(covariant AppPalette? other, double t) =>
      AppPalette(_mixD(this.t, other?.t ?? 0, t));
}

/// 数值线性插值（调色板内部用）
double _mixD(double light, double dark, double t) =>
    light + (dark - light) * t;
