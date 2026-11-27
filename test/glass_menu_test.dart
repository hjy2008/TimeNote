import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/glass_menu.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 长按菜单的手感：
/// - 长按卡片、菜单出现的那一刻给一次实体震动（mediumImpact）
/// - 弹出动画从 240ms 缩到 140ms：70ms 时还在过渡，150ms 内已完全就位
void main() {
  Finder popKey() => find.byKey(const ValueKey('glass-menu-pop'));

  double popScale(WidgetTester tester) =>
      tester.widget<Transform>(popKey()).transform.getMaxScaleOnAxis();

  double popDy(WidgetTester tester) =>
      tester.widget<Transform>(popKey()).transform.getTranslation().y;

  testWidgets('长按日程卡片：菜单出现时震动一次', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add(call.arguments);
      }
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      GlassMenu.dismiss();
    });

    await pumpHome(tester, FakeScheduleRepository([makeItem('a')]));
    expect(find.byType(ScheduleCard), findsOneWidget);

    await tester.longPress(find.byType(ScheduleCard).first);
    await tester.pump();

    expect(find.text('查看详情'), findsOneWidget, reason: '长按应弹出菜单');
    expect(
      haptics.where((a) => a == 'HapticFeedbackType.mediumImpact').length,
      1,
      reason: '菜单出现时应恰好震动一次',
    );

    GlassMenu.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('菜单弹出动画缩短到 140ms，并在 150ms 内完全就位', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        }),
      ),
    ));

    expect(GlassMenu.openDuration.inMilliseconds, lessThan(200),
        reason: '动画时长应明显快于原来的 240ms');

    GlassMenu.show(
      ctx,
      anchor: const Rect.fromLTWH(40, 400, 120, 40),
      items: [
        GlassMenuItem(icon: Icons.open_in_new_rounded, label: '查看详情'),
        GlassMenuItem(icon: Icons.delete_outline_rounded, label: '删除'),
      ],
    );
    await tester.pump();

    // 起始帧：菜单从缩小状态弹出（有入场动画）
    expect(popScale(tester), lessThan(1.0));
    expect(popDy(tester).abs(), greaterThan(0.0));

    // 70ms：仍在过渡中
    await tester.pump(const Duration(milliseconds: 70));
    expect(popScale(tester), lessThan(1.0));

    // 150ms：已经到位（旧 240ms 动画此时还差一截）
    await tester.pump(const Duration(milliseconds: 80));
    expect(popScale(tester), closeTo(1.0, 0.001));
    expect(popDy(tester), closeTo(0.0, 0.01));
    final opacity = tester.widget<Opacity>(find
        .descendant(of: popKey(), matching: find.byType(Opacity))
        .first);
    expect(opacity.opacity, 1.0);

    GlassMenu.dismiss();
    await tester.pump();
  });
}
