import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/home/widgets/swipe_actions.dart';

/// SwipeActions 手势行为回归测试：
/// 右滑过阈值 → 完成；左滑过阈值 → 删除；未过阈值 → 什么都不做；点击 → onTap。
void main() {
  Widget host({
    required VoidCallback onTap,
    required VoidCallback onToggleDone,
    required VoidCallback onDelete,
    bool completed = false,
    bool swapSides = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: SwipeActions(
              completed: completed,
              swapSides: swapSides,
              onTap: onTap,
              onToggleDone: onToggleDone,
              onDelete: onDelete,
              barBottomInset: 14,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Container(
                  height: 80,
                  alignment: Alignment.center,
                  child: const Text('日程卡片'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('右滑过阈值 → 标记完成（不删除）', (tester) async {
    var toggles = 0;
    var deletes = 0;
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () => toggles++,
      onDelete: () => deletes++,
    ));
    await tester.drag(find.byType(SwipeActions), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(toggles, 1);
    expect(deletes, 0);
  });

  testWidgets('左滑过阈值 → 退场动画结束后删除', (tester) async {
    var toggles = 0;
    var deletes = 0;
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () => toggles++,
      onDelete: () => deletes++,
    ));
    await tester.drag(find.byType(SwipeActions), const Offset(-160, 0));
    await tester.pump(); // 退场动画开始
    expect(deletes, 0, reason: '退场动画期间不应立刻回调删除');
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(toggles, 0);
  });

  testWidgets('滑动未过阈值 → 回弹且不触发', (tester) async {
    var toggles = 0;
    var deletes = 0;
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () => toggles++,
      onDelete: () => deletes++,
    ));
    await tester.drag(find.byType(SwipeActions), const Offset(-30, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SwipeActions), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(toggles, 0);
    expect(deletes, 0);
  });

  testWidgets('拖动过程露出操作条文案（已完成显示取消完成）', (tester) async {
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () {},
      onDelete: () {},
      completed: true,
    ));
    // 第一次移动只越过 touch slop（不被计为位移），第二次才是实际拖动量
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SwipeActions)),
    );
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(find.text('取消完成'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('对调后：左滑 → 标记完成（不删除）', (tester) async {
    var toggles = 0;
    var deletes = 0;
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () => toggles++,
      onDelete: () => deletes++,
      swapSides: true,
    ));
    await tester.drag(find.byType(SwipeActions), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(toggles, 1);
    expect(deletes, 0);
  });

  testWidgets('对调后：右滑 → 退场动画结束后删除', (tester) async {
    var toggles = 0;
    var deletes = 0;
    await tester.pumpWidget(host(
      onTap: () {},
      onToggleDone: () => toggles++,
      onDelete: () => deletes++,
      swapSides: true,
    ));
    await tester.drag(find.byType(SwipeActions), const Offset(160, 0));
    await tester.pump();
    expect(deletes, 0, reason: '退场动画期间不应立刻回调删除');
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(toggles, 0);
  });

  testWidgets('未展开时点击 → onTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(
      onTap: () => taps++,
      onToggleDone: () {},
      onDelete: () {},
    ));
    await tester.tap(find.text('日程卡片'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
