import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tasks_flutter/core/theme/hold_to_clear_pill.dart';

/// 日志页 / 回收站共用的一键清空胶囊：按住走满才执行，中途松手取消。
void main() {
  Widget host({
    required VoidCallback onCleared,
    String doneLabel = '已删除',
  }) =>
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: HoldToClearPill(
              onCleared: onCleared,
              doneLabel: doneLabel,
            ),
          ),
        ),
      );

  testWidgets('按住进度环走满后触发 onCleared，并显示完成文案', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(host(onCleared: () => cleared++));
    expect(find.text('清空'), findsOneWidget);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToClearPill)));
    await tester.pump(const Duration(milliseconds: 200)); // 越过 kPressTimeout
    await tester.pump(const Duration(milliseconds: 1600)); // 1.5s 进度环走满
    await gesture.up();
    await tester.pump();

    expect(cleared, 1);
    expect(find.text('已删除'), findsOneWidget);

    // 2.4s 后恢复常态（同时冲掉定时器，避免测试结束时还有挂起的 timer）
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('清空'), findsOneWidget);
  });

  testWidgets('中途松手不触发，胶囊保持常态', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(host(onCleared: () => cleared++));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToClearPill)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400)); // 不到一半就松手
    await gesture.up();
    await tester.pumpAndSettle();

    expect(cleared, 0);
    expect(find.text('清空'), findsOneWidget);
    expect(find.text('已删除'), findsNothing);
  });

  testWidgets('完成文案可自定义（如回收站用「已清空」）', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(
      host(onCleared: () => cleared++, doneLabel: '已清空'),
    );

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToClearPill)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 1600));
    await gesture.up();
    await tester.pump();

    expect(cleared, 1);
    expect(find.text('已清空'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
  });
}
