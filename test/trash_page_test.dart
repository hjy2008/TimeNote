import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/features/home/home_page.dart';
import 'package:tasks_flutter/features/trash/trash_page.dart';

import 'support/test_fakes.dart';

ScheduleItem trashedItem(String id) => makeItem(id);

void main() {
  Future<FakeScheduleRepository> pumpTrash(
    WidgetTester tester, {
    List<ScheduleItem>? trashed,
  }) async {
    final repo = FakeScheduleRepository(const [], trashed: trashed);
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TrashPage(repository: repo)));
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('回收站为空时显示空状态', (tester) async {
    await pumpTrash(tester);
    expect(find.text('回收站是空的'), findsOneWidget);
    expect(find.text('左右滑动恢复日程 · 长按按住可永久删除'), findsOneWidget);
  });

  testWidgets('列出回收站里的日程，并显示删除时间', (tester) async {
    final item = makeItem('清空测试').copyWith(deletedAt: DateTime.now());
    await pumpTrash(tester, trashed: [item]);
    expect(find.text('回收站'), findsOneWidget);
    expect(find.text('清空测试'), findsOneWidget);
    expect(find.textContaining('删除于'), findsOneWidget);
    expect(find.text('1 项'), findsOneWidget);
  });

  testWidgets('右滑恢复日程', (tester) async {
    final repo = await pumpTrash(tester, trashed: [trashedItem('右滑恢复')]);
    await tester.drag(find.text('右滑恢复'), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(repo.trashed, isEmpty);
    expect(repo.items.length, 1);
    // 恢复不弹底部提示条（用户要求：不要底下的 bar）
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('左滑同样恢复日程', (tester) async {
    final repo = await pumpTrash(tester, trashed: [trashedItem('左滑恢复')]);
    await tester.drag(find.text('左滑恢复'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(repo.trashed, isEmpty);
    expect(repo.items.length, 1);
  });

  testWidgets('长按按住走满进度后永久删除', (tester) async {
    final repo = await pumpTrash(tester, trashed: [trashedItem('永久删除')]);
    final center = tester.getCenter(find.text('永久删除'));

    final gesture = await tester.startGesture(center);
    // 长按识别（500ms）+ 进度走满（900ms）
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('继续按住永久删除，松手取消'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1000));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(repo.trashed, isEmpty);
    expect(repo.items, isEmpty); // 永久删除不会回主页
    // 永久删除同样不弹底部提示条
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('长按中途松手：不删除', (tester) async {
    final repo = await pumpTrash(tester, trashed: [trashedItem('松手取消')]);
    final gesture = await tester.startGesture(tester.getCenter(find.text('松手取消')));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up(); // 进度还没走满就松手
    await tester.pumpAndSettle();
    expect(repo.trashed.length, 1);
  });

  testWidgets('主页左下角有回收站按钮，点按进入回收站', (tester) async {
    final repo = FakeScheduleRepository(
      [makeItem('日程一')],
      trashed: [trashedItem('日程二')],
    );
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        repository: repo,
        channelRepository: ChannelRepository(),
      ),
    ));
    await tester.pumpAndSettle();

    final fab = find.byKey(const ValueKey('trash-fab'));
    expect(fab, findsOneWidget);
    await tester.tap(fab);
    await tester.pumpAndSettle();
    expect(find.byType(TrashPage), findsOneWidget);
    expect(find.text('日程二'), findsOneWidget);
  });
}
