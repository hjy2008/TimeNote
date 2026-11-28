import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/core/theme/tag_icon.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/features/settings/tag_settings_page.dart';

import 'support/test_fakes.dart';

/// 标签设置页：增删标签、改名 / 换色 / 换图标、设默认标签、相册图片图标、
/// 删除标签后把该标签下的日程改到默认标签。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  Future<void> pumpPage(
    WidgetTester tester, {
    FakeScheduleRepository? repo,
    Future<String?> Function()? pickImage,
  }) async {
    tester.view.physicalSize = const Size(440, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: TagSettingsPage(
        repository: repo ?? FakeScheduleRepository(const []),
        pickImage: pickImage,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('展示默认三档标签，默认标签带标记', (tester) async {
    await pumpPage(tester);
    expect(find.text('紧急'), findsOneWidget);
    expect(find.text('中等'), findsOneWidget);
    expect(find.text('一般'), findsOneWidget);
    expect(find.text('默认标签'), findsOneWidget);
    expect(find.text('新增标签'), findsOneWidget);
  });

  testWidgets('新增标签：填名称、选图标、设为默认后保存', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('新增标签'));
    await tester.pumpAndSettle();
    expect(find.text('新建标签'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '工作');
    await tester.tap(find.byIcon(Icons.star_rounded));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('设为默认标签'));
    await tester.tap(find.text('设为默认标签'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final settings = AppSettings.instance;
    expect(settings.tags.length, 4);
    final added = settings.tags.last;
    expect(added.name, '工作');
    expect(added.icon, 'star');
    expect(added.color, TagIcons.colorPresets[6]);
    expect(settings.defaultTagId, added.id);
    // 回到列表：新标签与「默认标签」标记都在
    expect(find.text('工作'), findsOneWidget);
    expect(find.text('默认标签'), findsOneWidget);
    // 原来的「一般」不再是默认
    expect(settings.tags.map((e) => e.name), contains('一般'));
  });

  testWidgets('名称为空时保存给出提示，不新增标签', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('新增标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('请输入 1~10 个字的标签名'), findsOneWidget);
    expect(find.text('新建标签'), findsOneWidget); // 面板还在
    expect(AppSettings.instance.tags.length, 3);
  });

  testWidgets('编辑标签：改名 + 换颜色后保存', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('中等'));
    await tester.pumpAndSettle();
    expect(find.text('编辑标签'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '重要');
    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final settings = AppSettings.instance;
    expect(settings.tags[1].name, '重要');
    expect(settings.tags[1].icon, 'favorite');
    expect(find.text('重要'), findsOneWidget);
  });

  testWidgets('从相册选图作为自定义图标', (tester) async {
    final dir = await Directory.systemTemp.createTemp('tag_icon_test');
    final file = File('${dir.path}/icon.png');
    await file.writeAsBytes(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    await pumpPage(tester, pickImage: () async => file.path);
    await tester.tap(find.text('新增标签'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '生日');
    await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
    await tester.pumpAndSettle();
    // 选中图片后出现清除角标（图片本身解码失败会退回占位图标，不影响保存）
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final added = AppSettings.instance.tags.last;
    expect(added.name, '生日');
    expect(added.hasImage, isTrue);
    expect(added.imagePath, file.path);
  });

  testWidgets('删除标签：确认后删除，该标签下的日程改到默认标签', (tester) async {
    final repo = FakeScheduleRepository([
      ScheduleItem(
        id: 'sched-medium',
        title: '项目评审',
        sourceApp: '微信',
        rawText: '项目评审',
        confidence: 1,
        tagId: TagCatalog.mediumId,
        createdAt: DateTime(2026, 1, 1),
      ),
    ]);
    await pumpPage(tester, repo: repo);
    expect(find.text('中等'), findsOneWidget);

    // 第二行的删除按钮 = 中等标签
    await tester.tap(find.byIcon(Icons.delete_outline_rounded).at(1));
    await tester.pumpAndSettle();
    expect(find.text('删除标签「中等」？'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    final settings = AppSettings.instance;
    expect(settings.tags.map((e) => e.name), ['紧急', '一般']);
    expect(find.text('中等'), findsNothing);
    // 日程被改到默认标签
    expect(repo.items.single.tagId, settings.defaultTagId);
    expect(repo.items.single.tagId, TagCatalog.normalId);
  });

  testWidgets('只剩一个标签时不允许删除', (tester) async {
    final settings = AppSettings.instance;
    await settings.removeTag(TagCatalog.urgentId);
    await settings.removeTag(TagCatalog.mediumId);
    expect(settings.tags.length, 1);

    await pumpPage(tester);
    expect(find.text('一般'), findsOneWidget);
    // 删除按钮禁用（不弹确认框）
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('删除标签'), findsNothing);
    expect(settings.tags.length, 1);
  });
}
