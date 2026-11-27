import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/app_theme.dart';
import 'package:tasks_flutter/features/settings/update_dialog.dart';
import 'package:tasks_flutter/services/update/apk_installer.dart';
import 'package:tasks_flutter/services/update/update_service.dart';

/// 更新弹窗的关键文案与按钮：不依赖网络 / 原生通道，直接摆好服务状态后渲染。
AppRelease makeRelease() => AppRelease(
      version: '2.10.1',
      tagName: 'v2.10.1',
      notes: '- 修复若干问题\n- 优化下载速度',
      pageUrl: Uri.parse(
          'https://github.com/hjy2008/TimeNote/releases/tag/v2.10.1'),
      apkFileName: 'tasks-shijian-2.10.1.apk',
      directApkUrl: Uri.parse(
          'https://github.com/hjy2008/TimeNote/releases/download/v2.10.1/tasks-shijian-2.10.1.apk'),
      apkUrl: Uri.parse(
          'https://gh-proxy.org/https://github.com/hjy2008/TimeNote/releases/download/v2.10.1/tasks-shijian-2.10.1.apk'),
      apkSize: 63572496,
    );

void main() {
  final service = UpdateService.instance;

  tearDown(() {
    service.phase = UpdatePhase.idle;
    service.release = null;
    service.apkPath = null;
    service.apkInfo = null;
  });

  testWidgets('发现新版本：展示版本号 / 体积 / 更新说明与操作按钮', (tester) async {
    service.release = makeRelease();
    service.phase = UpdatePhase.available;

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const UpdateDialog(auto: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('v2.10.1'), findsOneWidget);
    expect(find.textContaining('60.6 MB'), findsOneWidget);
    expect(find.textContaining('修复若干问题'), findsOneWidget);
    expect(find.textContaining('gh-proxy.org'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
  });

  testWidgets('下载完成：提示安装并展示签名校验结果', (tester) async {
    service.release = makeRelease();
    service.phase = UpdatePhase.downloaded;
    service.apkPath =
        '/data/user/0/com.example.tasks_flutter/cache/update/tasks-shijian-2.10.1.apk';
    service.apkInfo = const ApkInfo(
      packageName: 'com.example.tasks_flutter',
      versionName: '2.10.1',
      versionCode: 15,
      certSha256:
          '34:52:C0:9D:D4:BD:EF:18:FB:D6:45:97:6B:39:DF:9A:52:A5:8E:E4',
      sameSignature: true,
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const UpdateDialog(auto: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('安装新版本'), findsOneWidget);
    expect(find.text('下载完成，是否安装？'), findsOneWidget);
    expect(find.textContaining('签名校验通过'), findsOneWidget);
    expect(find.textContaining('34:52:C0:9D'), findsOneWidget);
    expect(find.text('立即安装'), findsOneWidget);
    expect(find.text('稍后再装'), findsOneWidget);
  });

  testWidgets('已是最新版本：给出当前版本号与关闭按钮', (tester) async {
    service.release = makeRelease();
    service.phase = UpdatePhase.upToDate;

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const UpdateDialog(auto: true)),
    );
    await tester.pumpAndSettle();

    expect(find.text('已是最新版本'), findsOneWidget);
    expect(find.textContaining('当前 v'), findsOneWidget);
    expect(find.text('好的'), findsOneWidget);
  });

  testWidgets('打开弹窗带生长动画：先小后大，结束回到原大小', (tester) async {
    service.release = makeRelease();
    service.phase = UpdatePhase.available;

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              onPressed: () => showUpdateDialog(ctx, auto: true),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pump(); // 路由入场动画开始（第一帧还是 0.84 倍大小）

    // 最外层的 ScaleTransition 就是弹窗的「生长」动画
    ScaleTransition routeScale() => tester.widget<ScaleTransition>(
          find
              .ancestor(
                of: find.text('发现新版本'),
                matching: find.byType(ScaleTransition),
              )
              .last,
        );

    expect(routeScale().scale.value, lessThan(0.95)); // 还小一圈，正在长

    await tester.pumpAndSettle();
    expect(routeScale().scale.value, closeTo(1.0, 0.01)); // 长得刚好原大小
  });

  testWidgets('阶段切换有淡入淡出过渡：旧内容先留一帧再消失', (tester) async {
    service.phase = UpdatePhase.checking;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const UpdateDialog(auto: true),
    ));
    await tester.pump(); // 正在检查
    expect(find.text('正在从 GitHub 获取最新版本…'), findsOneWidget);

    service.release = makeRelease();
    service.phase = UpdatePhase.available;
    service.notifyListeners();
    await tester.pump(const Duration(milliseconds: 60)); // 过渡中

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('正在从 GitHub 获取最新版本…'), findsOneWidget); // 还在淡出

    await tester.pumpAndSettle();
    expect(find.text('正在从 GitHub 获取最新版本…'), findsNothing);
    expect(find.text('发现新版本'), findsOneWidget);
  });
}
