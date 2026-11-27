import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/app_theme.dart';

void main() {
  test('调色板在浅色 / 深色之间插值', () {
    expect(AppPalette.light.t, 0);
    expect(AppPalette.dark.t, 1);

    final mid = AppPalette.light.lerp(AppPalette.dark, 0.5);
    expect(mid.t, closeTo(0.5, 1e-9));

    // 前景色：浅色是墨色，深色是白，中间是灰色（说明真的在渐变而不是跳变）
    expect(AppPalette.light.fg(1), AppTheme.ink);
    expect(AppPalette.dark.fg(1), Colors.white);
    final midInk = mid.ink;
    expect(midInk, isNot(AppTheme.ink));
    expect(midInk, isNot(Colors.white));
    expect(midInk.r, greaterThan(AppTheme.ink.r));
    expect(midInk.r, lessThan(1.0));

    // 背景渐变四段颜色、卡片填充都跟着插值
    expect(mid.background.colors.length,
        AppTheme.backgroundGradient.colors.length);
    expect(mid.background.colors.first,
        isNot(AppTheme.backgroundGradient.colors.first));
    expect(mid.cardFill(0.2), isNot(AppPalette.light.cardFill(0.2)));
    expect(mid.cardFill(0.2), isNot(AppPalette.dark.cardFill(0.2)));
  });

  testWidgets('MaterialApp 切主题时调色板随动画逐帧变化', (tester) async {
    Widget build(ThemeMode mode) => MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          themeAnimationDuration: const Duration(milliseconds: 450),
          themeAnimationCurve: Curves.easeInOutCubic,
          home: Builder(
            builder: (context) => Text(
              't=${context.palette.t.toStringAsFixed(2)}',
              textDirection: TextDirection.ltr,
            ),
          ),
        );

    await tester.pumpWidget(build(ThemeMode.light));
    await tester.pumpAndSettle();
    expect(find.text('t=0.00'), findsOneWidget);

    await tester.pumpWidget(build(ThemeMode.dark));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final mid = double.parse(
      tester.widget<Text>(find.textContaining('t=')).data!.substring(2),
    );
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pumpAndSettle();
    expect(find.text('t=1.00'), findsOneWidget);
  });
}
