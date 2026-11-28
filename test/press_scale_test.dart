import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tasks_flutter/core/theme/press_scale.dart';

/// 读取 PressScale 内部 Transform.scale 的实际缩放倍数。
double _scaleOf(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find
        .descendant(
          of: find.byType(PressScale),
          matching: find.byType(Transform),
        )
        .first,
  );
  return transform.transform.getMaxScaleOnAxis();
}

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('未按下时就是常态 1.0 倍（回归：进页面不应是 1.3 倍）',
      (tester) async {
    await tester.pumpWidget(_host(
      PressScale(child: Container(width: 80, height: 32)),
    ));

    expect(_scaleOf(tester), closeTo(1.0, 0.001));
  });

  testWidgets('按住后弹性放大到 1.3 倍', (tester) async {
    await tester.pumpWidget(_host(
      PressScale(child: Container(width: 80, height: 32)),
    ));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    // 越过 kPressTimeout 让 onTapDown 触发，再等放大动画走完。
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 300));

    expect(_scaleOf(tester), closeTo(1.3, 0.01));

    // 收尾：松手并等回弹结束，避免动画 controller 未释放。
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('松手后弹回 1.0 倍，不会停在放大状态', (tester) async {
    await tester.pumpWidget(_host(
      PressScale(child: Container(width: 80, height: 32)),
    ));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_scaleOf(tester), greaterThan(1.1));

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(_scaleOf(tester), closeTo(1.0, 0.001));
  });

  testWidgets('点按仍会触发 onTap 回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(
      PressScale(
        onTap: () => taps++,
        child: Container(width: 80, height: 32),
      ),
    ));

    await tester.tap(find.byType(PressScale));
    await tester.pump();

    expect(taps, 1);
  });
}
