import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/app.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/features/onboarding/privacy_policy_page.dart';

import 'support/test_fakes.dart';

/// 首次启动的「隐私政策」：引导页之前展示，同意后才进 App。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TasksApp(
      repository: FakeScheduleRepository([
        makeItem('a', start: DateTime(2026, 12, 1, 12)),
      ]),
      channelRepository: ChannelRepository(),
    ));
    // UpdatePromptHost 启动 3 秒后会静默检查更新（Future.delayed → Timer）：
    // 推掉它再 settle，避免测试结束时报 "A Timer is still pending"
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  testWidgets('首次启动先展示隐私政策，不会先弹使用指引', (tester) async {
    await pumpApp(tester);

    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('时笺 TimeNote'), findsOneWidget);
    expect(find.text('同意并继续'), findsOneWidget);
    expect(find.text('不同意，退出'), findsOneWidget);
    // 隐私政策正文关键段落
    expect(find.textContaining('通知使用权'), findsWidgets);
    expect(find.textContaining('唯一的外发场景'), findsOneWidget);
    expect(find.textContaining('没有自建服务器'), findsOneWidget);
    // 还没同意：不会出现使用指引
    expect(find.textContaining('使用指引'), findsNothing);
  });

  testWidgets('点「同意并继续」后记录同意并进入使用指引', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('privacy-agree')));
    await tester.pumpAndSettle();

    expect(AppSettings.instance.privacyAccepted, isTrue);
    expect(find.text('隐私政策'), findsNothing);
    expect(find.textContaining('使用指引'), findsOneWidget);
  });

  testWidgets('已同意过的用户启动直接进 App，不再弹隐私政策', (tester) async {
    await AppSettings.instance.acceptPrivacy();
    await pumpApp(tester);

    expect(find.text('隐私政策'), findsNothing);
    expect(find.textContaining('使用指引'), findsOneWidget);
  });

  testWidgets('点「不同意，退出」会退出 App，且不记录同意', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('privacy-decline')));
    await tester.pump();

    expect(calls.any((c) => c.method == 'SystemNavigator.pop'), isTrue);
    expect(AppSettings.instance.privacyAccepted, isFalse);
  });

  testWidgets('设置里回看：只读模式显示「我已了解」，点按返回', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) =>
                        const PrivacyPolicyPage(firstRun: false)),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('我已了解'), findsOneWidget);
    expect(find.text('同意并继续'), findsNothing);
    expect(find.text('不同意，退出'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('privacy-close')));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
  });
}
