import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/features/detail/detail_page.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 日程详情页：编辑标题 / 时间（日历日期 + 具体时间）/ 地点。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  ScheduleItem item({DateTime? start, DateTime? end}) => ScheduleItem(
        id: 'sched-1',
        title: '项目评审',
        startTime: start ?? DateTime(2026, 12, 18, 19, 0),
        endTime: end ?? DateTime(2026, 12, 18, 20, 0),
        location: '鸿博园三楼',
        sourceApp: '微信',
        rawText: '12月18日 19:00 项目评审 鸿博园三楼',
        confidence: 1,
        createdAt: DateTime(2026, 11, 27, 22, 0),
      );

  Future<void> pumpDetail(
    WidgetTester tester, {
    ScheduleItem? data,
    Future<void> Function(ScheduleItem updated)? onSave,
    FakeScheduleRepository? repo,
  }) async {
    tester.view.physicalSize = const Size(440, 1900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: DetailPage(
        item: data ?? item(),
        onSave: onSave ??
            (repo == null
                ? null
                : (updated) => repo.updateDetail(
                      updated.id,
                      title: updated.title,
                      startTime: updated.startTime,
                      endTime: updated.endTime,
                      location: updated.location,
                    )),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('没有保存回调时只读：不显示编辑按钮', (tester) async {
    tester.view.physicalSize = const Size(440, 1900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: DetailPage(item: item())));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsNothing);
  });

  testWidgets('编辑标题和地点后保存：页面与回调同步更新', (tester) async {
    ScheduleItem? saved;
    await pumpDetail(tester, onSave: (updated) async => saved = updated);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('编辑日程'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('detail-edit-title')), '周会');
    await tester.enterText(
        find.byKey(const ValueKey('detail-edit-location')), '线上');
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.title, '周会');
    expect(saved!.location, '线上');
    // 没动时间：原时间保持不变
    expect(saved!.startTime, DateTime(2026, 12, 18, 19, 0));
    expect(saved!.endTime, DateTime(2026, 12, 18, 20, 0));
    // 详情页立即显示新值
    expect(find.text('周会'), findsOneWidget);
    expect(find.text('线上'), findsOneWidget);
  });

  testWidgets('自绘日历选日期：不弹系统选择器，时间沿用原值', (tester) async {
    ScheduleItem? saved;
    await pumpDetail(tester, onSave: (updated) async => saved = updated);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-edit-start')));
    await tester.pumpAndSettle();

    // 是 App 内自绘面板，不是系统 / Material 的日期 / 时间对话框
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(find.text('选择日期'), findsOneWidget);
    expect(find.text('2026年12月'), findsOneWidget); // 原开始时间所在月
    expect(find.byKey(const ValueKey('dt-hour-wheel')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt-minute-wheel')), findsOneWidget);

    // 可以翻月：12 月 → 次年 1 月 → 再翻回来
    await tester.tap(find.byKey(const ValueKey('cal-next-month')));
    await tester.pumpAndSettle();
    expect(find.text('2027年1月'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cal-prev-month')));
    await tester.pumpAndSettle();
    expect(find.text('2026年12月'), findsOneWidget);

    // 选 20 号，时间不动（保持原来的 19:00）
    await tester.tap(find.byKey(const ValueKey('cal-day-20')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('dt-confirm')));
    await tester.pumpAndSettle();

    // 回到编辑面板：开始时间行显示 12 月 20 日 19:00
    expect(find.text('2026年12月20日 19:00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.startTime, DateTime(2026, 12, 20, 19, 0));
    // 新的开始时间晚于原结束时间 → 结束时间自动清空（避免非法区间）
    expect(saved!.endTime, isNull);
  });

  testWidgets('时间待定 → 自绘日历选日期后保存（默认当月今天）', (tester) async {
    ScheduleItem? saved;
    final noTime = ScheduleItem(
      id: 'sched-2',
      title: '项目评审',
      location: '鸿博园三楼',
      sourceApp: '微信',
      rawText: '项目评审',
      confidence: 1,
      createdAt: DateTime(2026, 11, 27, 22, 0),
    );
    expect(noTime.startTime, isNull);
    await pumpDetail(
      tester,
      data: noTime,
      onSave: (updated) async => saved = updated,
    );

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-edit-start')));
    await tester.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);

    final now = DateTime.now();
    await tester.tap(find.byKey(const ValueKey('cal-day-15')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('dt-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.startTime, isNotNull);
    expect(saved!.startTime!.year, now.year);
    expect(saved!.startTime!.month, now.month);
    expect(saved!.startTime!.day, 15);
    // 详情页显示具体到分钟的日期时间
    expect(find.textContaining('${now.year}年${now.month}月15日'), findsWidgets);
  });

  testWidgets('取消自绘日历：时间保持原样', (tester) async {
    ScheduleItem? saved;
    await pumpDetail(tester, onSave: (updated) async => saved = updated);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-edit-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cal-day-10')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('dt-cancel')));
    await tester.pumpAndSettle();

    expect(find.text('选择日期'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(saved!.startTime, DateTime(2026, 12, 18, 19, 0));
    expect(saved!.endTime, DateTime(2026, 12, 18, 20, 0));
  });

  testWidgets('清除时间后保存：变回「时间待定」', (tester) async {
    ScheduleItem? saved;
    await pumpDetail(tester, onSave: (updated) async => saved = updated);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.startTime, isNull);
    expect(saved!.endTime, isNull);
    expect(find.text('时间待定'), findsOneWidget);
  });

  testWidgets('标题为空时提示且不关闭面板', (tester) async {
    ScheduleItem? saved;
    await pumpDetail(tester, onSave: (updated) async => saved = updated);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('detail-edit-title')), '');
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(find.text('请输入日程标题'), findsOneWidget);
    expect(find.text('编辑日程'), findsOneWidget); // 面板还在
    expect(saved, isNull);
  });

  testWidgets('主页点开详情编辑后，仓库里的日程同步更新', (tester) async {
    final repo = FakeScheduleRepository([
      item(),
    ]);
    await pumpHome(tester, repo);
    await tester.tap(find.byType(ScheduleCard).first);
    await tester.pumpAndSettle();

    expect(find.text('日程详情'), findsOneWidget);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('detail-edit-title')), '改过的标题');
    await tester.tap(find.byKey(const ValueKey('detail-edit-save')));
    await tester.pumpAndSettle();

    expect(repo.items.single.title, '改过的标题');
  });
}
