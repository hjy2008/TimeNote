import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/features/home/home_page.dart';
import 'package:tasks_flutter/features/home/widgets/notification_status_chip.dart';
import 'package:tasks_flutter/services/background/message_guard.dart';

import 'support/test_fakes.dart';

/// 假的「消息保障」原生实现：记录调用、可动态改状态
class _MockNative {
  bool notificationAccess = true;
  bool listenerConnected = true;

  /// rebindListener 是否能把监听「连上」（false 模拟 ROM 不响应重绑）
  bool rebindConnects = true;

  /// 挂起 getState（模拟原生查询慢，用于测「刷新中」与防重入）
  Completer<void>? holdGetState;

  final List<String> calls = <String>[];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    if (call.method == 'getState') {
      final hold = holdGetState;
      if (hold != null) await hold.future;
      return <String, Object?>{
        'notificationAccess': notificationAccess,
        'listenerConnected': listenerConnected,
        'batteryWhitelisted': false,
        'manufacturer': 'Xiaomi',
      };
    }
    if (call.method == 'rebindListener') {
      if (rebindConnects) listenerConnected = true;
      return true;
    }
    return true;
  }

  int countOf(String method) => calls.where((e) => e == method).length;
}

const _channel = MethodChannel(MessageGuardController.channelName);

MessageGuardController _controller(_MockNative native) => MessageGuardController(
      channel: _channel,
      readSetting: (key) async => null,
      writeSetting: (key, value) async {},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockNative native;

  setUp(() {
    native = _MockNative();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, native.handle);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  final chip = find.byKey(const ValueKey('notification-status-chip'));

  /// 渲染独立的状态小条（默认 healDelay 0，测试里不产生真实等待）
  Future<MessageGuardController> pumpChip(
    WidgetTester tester, {
    Duration healDelay = Duration.zero,
  }) async {
    final controller = _controller(native);
    tester.view.physicalSize = const Size(440, 500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: NotificationStatusChip(
            controller: controller,
            healDelay: healDelay,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return controller;
  }

  /// 渲染带状态条的日程主页（空列表，专注头部）
  Future<MessageGuardController> pumpHome(
    WidgetTester tester, {
    Duration healDelay = Duration.zero,
  }) async {
    final controller = _controller(native);
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        repository: FakeScheduleRepository(const []),
        channelRepository: ChannelRepository(),
        guardController: controller,
        guardHealDelay: healDelay,
      ),
    ));
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('已授权且监听已连接：显示「通知监听已连接」', (tester) async {
    await pumpChip(tester);
    expect(find.text('通知监听已连接'), findsOneWidget);
  });

  testWidgets('通知使用权未开启：显示「通知使用权未开启」', (tester) async {
    native.notificationAccess = false;
    native.listenerConnected = false;
    await pumpChip(tester);
    expect(find.text('通知使用权未开启'), findsOneWidget);
    expect(find.text('通知监听未连接'), findsNothing);
  });

  testWidgets('已授权但监听未连接：显示「通知监听未连接」', (tester) async {
    native.listenerConnected = false;
    await pumpChip(tester);
    expect(find.text('通知监听未连接'), findsOneWidget);
    expect(find.text('通知使用权未开启'), findsNothing);
  });

  testWidgets('点按重新查询系统状态并刷新显示', (tester) async {
    native.notificationAccess = false;
    native.listenerConnected = false;
    await pumpChip(tester);
    expect(find.text('通知使用权未开启'), findsOneWidget);
    final before = native.countOf('getState');

    // 用户去系统里打开了通知使用权 → 点小条刷新
    native.notificationAccess = true;
    native.listenerConnected = true;
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(native.countOf('getState'), before + 1);
    expect(find.text('通知监听已连接'), findsOneWidget);
    expect(find.text('通知使用权未开启'), findsNothing);
  });

  testWidgets('已授权未连接：点按自动请求重绑，等待后刷新为已连接', (tester) async {
    native.listenerConnected = false;
    await pumpChip(tester);
    expect(find.text('通知监听未连接'), findsOneWidget);
    final before = native.countOf('getState');

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(native.countOf('rebindListener'), 1);
    // 重连前查一次 + 重连（等待 healDelay）后再查一次
    expect(native.countOf('getState'), before + 2);
    expect(find.text('通知监听已连接'), findsOneWidget);
    expect(find.text('通知监听未连接'), findsNothing);
  });

  testWidgets('重连失败保持未连接，再次点按可重试成功', (tester) async {
    native.listenerConnected = false;
    native.rebindConnects = false;
    await pumpChip(tester);

    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(native.countOf('rebindListener'), 1);
    expect(find.text('通知监听未连接'), findsOneWidget);

    // ROM 第二次响应重绑 / 用户在系统设置里重新打开后手动重试
    native.rebindConnects = true;
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(native.countOf('rebindListener'), 2);
    expect(find.text('通知监听已连接'), findsOneWidget);
  });

  testWidgets('刷新中显示反馈，连点不会重复查询', (tester) async {
    await pumpChip(tester);
    expect(find.text('通知监听已连接'), findsOneWidget);
    final before = native.countOf('getState');

    final gate = Completer<void>();
    native.holdGetState = gate;
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('正在刷新通知状态…'), findsOneWidget);

    // 连点：同一时刻只允许一轮查询
    await tester.tap(chip);
    await tester.pump();
    expect(native.countOf('getState'), before + 1);
    expect(find.text('正在刷新通知状态…'), findsOneWidget);

    native.holdGetState = null;
    gate.complete();
    await tester.pumpAndSettle();
    expect(native.countOf('getState'), before + 1);
    expect(find.text('通知监听已连接'), findsOneWidget);
  });

  testWidgets('首帧查询未完成时不误报「通知使用权未开启」', (tester) async {
    native.notificationAccess = false;
    native.listenerConnected = false;
    final gate = Completer<void>();
    native.holdGetState = gate;

    tester.view.physicalSize = const Size(440, 500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = _controller(native);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: NotificationStatusChip(
            controller: controller,
            healDelay: Duration.zero,
          ),
        ),
      ),
    ));
    await tester.pump(); // 首帧后触发查询，但原生查询被挂起
    expect(find.text('通知使用权未开启'), findsNothing);

    native.holdGetState = null;
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('通知使用权未开启'), findsOneWidget);
  });

  testWidgets('App 回到前台（resumed）自动重新查询状态', (tester) async {
    native.notificationAccess = false;
    native.listenerConnected = false;
    await pumpChip(tester);
    final before = native.countOf('getState');

    // 用户在系统设置里开启权限后返回 App
    native.notificationAccess = true;
    native.listenerConnected = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(native.countOf('getState'), greaterThan(before));
    expect(find.text('通知监听已连接'), findsOneWidget);
  });

  testWidgets('日程页头部显示通知状态，点按刷新并自动重连', (tester) async {
    native.listenerConnected = false;
    await pumpHome(tester);

    expect(chip, findsOneWidget);
    expect(find.text('通知监听未连接'), findsOneWidget);
    final before = native.countOf('getState');

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(native.countOf('rebindListener'), 1);
    expect(native.countOf('getState'), before + 2);
    expect(find.text('通知监听已连接'), findsOneWidget);
  });

  testWidgets('刷新期间刷新图标持续旋转，结束后停住', (tester) async {
    await pumpChip(tester);
    final gate = Completer<void>();
    native.holdGetState = gate;
    await tester.tap(chip);
    await tester.pump();

    const spinKey = ValueKey('notification-refresh-spin');
    expect(find.byKey(spinKey), findsOneWidget);
    double turns() => tester
        .widget<RotationTransition>(find.byKey(spinKey))
        .turns
        .value;
    final t0 = turns();
    await tester.pump(const Duration(milliseconds: 300));
    final t1 = turns();
    // 300ms ≈ 三分之一个 900ms 周期，角度应明显前进
    expect((t1 - t0).abs(), greaterThan(0.15));

    native.holdGetState = null;
    gate.complete();
    await tester.pumpAndSettle();
    // 刷新结束后缓停归位，不再继续转
    expect(turns(), 0.0);
  });
}
