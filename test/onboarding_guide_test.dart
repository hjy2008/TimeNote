import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/onboarding/guide_page.dart';

/// 首次启动「使用指引」：4 页引导、可跳过、最后一页回调完成；
/// 从设置重看时按钮文案变成「关闭 / 完成」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpGuide(
    WidgetTester tester, {
    VoidCallback? onFinished,
    VoidCallback? onSkip,
    bool fromSettings = false,
    VoidCallback? openGuard,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: GuidePage(
        onFinished: onFinished,
        onSkip: onSkip,
        fromSettings: fromSettings,
        openAccess: () async {},
        openGuard: openGuard,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapPrimary(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('guide-primary')));
    await tester.pumpAndSettle();
  }

  testWidgets('首屏是第 1 页：介绍时笺怎么把通知变成日程', (tester) async {
    await pumpGuide(tester);

    expect(find.text('通知变成日程'), findsOneWidget);
    expect(find.text('使用指引 1/4'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);
    expect(find.text('跳过'), findsOneWidget);
    expect(find.textContaining('6ms'), findsOneWidget);
  });

  testWidgets('逐页翻到最后一页并点「开始使用」→ 触发 onFinished', (tester) async {
    var finished = 0;
    await pumpGuide(tester, onFinished: () => finished++);

    await tapPrimary(tester); // 1 → 2
    expect(find.text('第一步：打开通知使用权'), findsOneWidget);
    expect(find.text('去打开通知使用权'), findsOneWidget);

    await tapPrimary(tester); // 2 → 3
    expect(find.text('第二步：让它在后台活着'), findsOneWidget);

    await tapPrimary(tester); // 3 → 4
    expect(find.text('日常怎么用'), findsOneWidget);
    expect(find.text('开始使用'), findsOneWidget);
    expect(find.text('下一步'), findsNothing);
    expect(finished, 0, reason: '还没点开始使用');

    await tapPrimary(tester);
    expect(finished, 1);
  });

  testWidgets('跳过按钮直接完成（首次启动不强制看完）', (tester) async {
    var finished = 0;
    var skipped = 0;
    await pumpGuide(
      tester,
      onFinished: () => finished++,
      onSkip: () => skipped++,
    );

    await tester.tap(find.byKey(const ValueKey('guide-skip')));
    await tester.pumpAndSettle();

    expect(skipped, 1);
    expect(finished, 0);
  });

  testWidgets('第 3 页的「打开消息保障」回调可跳转', (tester) async {
    var opened = 0;
    await pumpGuide(tester, openGuard: () => opened++);

    await tapPrimary(tester); // → 2
    await tapPrimary(tester); // → 3
    await tester.tap(find.text('打开消息保障'));
    await tester.pumpAndSettle();

    expect(opened, 1);
  });

  testWidgets('设置里重看：顶部是「关闭」，最后一页是「完成」', (tester) async {
    var closed = 0;
    await pumpGuide(
      tester,
      fromSettings: true,
      onFinished: () {},
      onSkip: () => closed++,
    );

    expect(find.text('关闭'), findsOneWidget);
    expect(find.text('跳过'), findsNothing);

    await tapPrimary(tester);
    await tapPrimary(tester);
    await tapPrimary(tester);
    expect(find.text('完成'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('guide-skip')));
    await tester.pumpAndSettle();
    expect(closed, 1);
  });
}
