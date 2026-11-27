import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/data/repositories/schedule_repository.dart';
import 'package:tasks_flutter/features/home/home_page.dart';

/// 手动输入 → 右下角按钮状态机：
/// 点「分析并添加」后按钮转圈；成功变绿勾，失败变红叹号；随后恢复新建图标。
ScheduleItem _item() => ScheduleItem(
      id: 'manual-test-1',
      title: '项目评审',
      sourceApp: '手动输入',
      rawText: '明天下午三点开项目评审会',
      confidence: 1,
      createdAt: DateTime(2026, 11, 27, 21, 0),
    );

Widget _app({Future<ScheduleItem?> Function(String)? analyzer}) => MaterialApp(
      home: HomePage(
        repository: ScheduleRepository(),
        channelRepository: ChannelRepository(),
        manualAnalyzer: analyzer,
      ),
    );

/// 打开输入面板 → 输入文本 → 点「分析并添加」并等面板收起
Future<void> _submit(WidgetTester tester, String text) async {
  await tester.tap(find.byIcon(Icons.edit_note_rounded));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.text('分析并添加'));
  await tester.pump(); // 触发 pop
  await tester.pump(const Duration(milliseconds: 500)); // 面板收起动画
  await tester.pump(const Duration(milliseconds: 100)); // 应用 loading 状态
}

/// 收尾：把残留动画计时器走完，避免 pending timer 报错
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('AI 输入面板的 Text 不再继承黄色双下划线 fallback', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.byIcon(Icons.edit_note_rounded));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('分析并添加'));
    final style = DefaultTextStyle.of(context).style;
    expect(style.decoration, isNot(TextDecoration.underline),
        reason: '面板文字仍带下划线 fallback');
    expect(style.debugLabel, isNot(contains('fallback')),
        reason: '面板文字仍使用 fallback 样式');

    // 关掉面板，结束测试
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await _drain(tester);
  });

  testWidgets('点「分析并添加」后右下角按钮转圈', (tester) async {
    final completer = Completer<ScheduleItem?>();
    await tester.pumpWidget(_app(analyzer: (_) => completer.future));
    await _submit(tester, '明天下午三点开项目评审会');

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.edit_note_rounded), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsNothing);

    completer.complete(_item());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('分析成功 → 绿色对勾，随后恢复新建图标', (tester) async {
    final completer = Completer<ScheduleItem?>();
    await tester.pumpWidget(_app(analyzer: (_) => completer.future));
    await _submit(tester, '明天下午三点开项目评审会');

    completer.complete(_item());
    await tester.pump(); // 应用成功状态
    await tester.pump(const Duration(milliseconds: 700)); // 打勾弹出动画
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // 结果反馈只在按钮上，底部不再出现提示条
    expect(find.byType(SnackBar), findsNothing);

    // 1600ms 后恢复为空闲新建图标
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.byIcon(Icons.edit_note_rounded), findsOneWidget);

    await _drain(tester);
  });

  testWidgets('分析失败 → 红色叹号，随后恢复新建图标', (tester) async {
    final completer = Completer<ScheduleItem?>();
    await tester.pumpWidget(_app(analyzer: (_) => completer.future));
    await _submit(tester, '明天下午三点开项目评审会');

    completer.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byIcon(Icons.priority_high_rounded), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.priority_high_rounded), findsNothing);
    expect(find.byIcon(Icons.edit_note_rounded), findsOneWidget);

    await _drain(tester);
  });

  testWidgets('分析抛异常也按失败处理', (tester) async {
    await tester.pumpWidget(
        _app(analyzer: (_) async => throw Exception('network down')));
    await _submit(tester, '明天下午三点开项目评审会');

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byIcon(Icons.priority_high_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await _drain(tester);
  });
}
