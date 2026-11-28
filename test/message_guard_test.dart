import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/settings/message_guard_page.dart';
import 'package:tasks_flutter/services/background/message_guard.dart';

/// 「消息保障」的假原生实现：记录调用、可动态改状态
class _MockNative {
  bool notificationAccess = true;
  bool listenerConnected = true;

  /// 原生自动重连状态机状态（null = 按 listenerConnected 推断）
  String? listenerState;

  /// 自动重连已尝试次数（诊断展示用）
  int healAttempts = 0;

  /// rebindListener 是否能把监听「连上」（false 用于模拟 ROM 不响应重绑）
  bool rebindConnects = true;
  bool batteryWhitelisted = false;
  bool keepAliveEnabled = true;
  bool keepAliveRunning = true;
  String manufacturer = 'Xiaomi';
  String diagnostics = '时笺 · 通知监听诊断\n监听状态：rebinding';
  final List<String> calls = <String>[];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    if (call.method == 'getState') {
      return <String, Object?>{
        'notificationAccess': notificationAccess,
        'listenerConnected': listenerConnected,
        'listenerState':
            listenerState ?? (listenerConnected ? 'connected' : 'rebinding'),
        'listenerHealAttempts': healAttempts,
        'batteryWhitelisted': batteryWhitelisted,
        'keepAliveEnabled': keepAliveEnabled,
        'keepAliveRunning': keepAliveRunning,
        'manufacturer': manufacturer,
      };
    }
    if (call.method == 'rebindListener') {
      if (rebindConnects) listenerConnected = true;
      return true;
    }
    if (call.method == 'listenerDiagnostics') return diagnostics;
    if (call.method == 'setKeepAliveEnabled') {
      keepAliveEnabled = call.arguments == true;
      keepAliveRunning = keepAliveEnabled;
      return keepAliveEnabled;
    }
    return true;
  }
}

const _channel = MethodChannel(MessageGuardController.channelName);

MessageGuardController _controller(
  _MockNative native,
  Map<String, String> store,
) =>
    MessageGuardController(
      channel: _channel,
      readSetting: (key) async => store[key],
      writeSetting: (key, value) async => store[key] = value,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockNative native;

  setUp(() {
    native = _MockNative();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  void installMock() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, native.handle);
  }

  Future<void> pumpGuard(
    WidgetTester tester,
    MessageGuardController controller,
  ) async {
    tester.view.physicalSize = const Size(440, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MessageGuardPage(controller: controller, healDelay: Duration.zero),
    ));
    await tester.pumpAndSettle();
  }

  test('load：解析原生状态与本地确认，统计就绪数', () async {
    installMock();
    final c = _controller(native, {MessageGuardController.autoStartKey: '1'});
    await c.load();

    expect(c.notificationAccess, isTrue);
    expect(c.batteryWhitelisted, isFalse);
    expect(c.autoStartConfirmed, isTrue);
    expect(c.associateStartConfirmed, isFalse);
    expect(c.keepAliveEnabled, isTrue);
    expect(c.keepAliveRunning, isTrue);
    expect(c.readyCount, 3);
    expect(c.manufacturer, 'xiaomi');
    expect(c.vendorHint, contains('小米'));
  });

  test('原生通道不可用时静默降级（测试 / 非 Android 环境）', () async {
    // 不装 mock handler → MissingPluginException
    final c = _controller(native, <String, String>{});
    await c.load();

    expect(c.channelAvailable, isFalse);
    expect(c.readyCount, 0);
    expect(c.allReady, isFalse);
    expect(c.keepAliveEnabled, isFalse);
  });

  test('确认自启动 / 关联启动写入设置并即时计入就绪数', () async {
    installMock();
    final store = <String, String>{};
    final c = _controller(native, store);
    await c.load();
    expect(c.readyCount, 2); // 通知使用权 + 后台常驻

    await c.setAutoStartConfirmed(true);
    await c.setAssociateStartConfirmed(true);
    expect(store[MessageGuardController.autoStartKey], '1');
    expect(store[MessageGuardController.associateStartKey], '1');
    expect(c.readyCount, 4);

    await c.setAutoStartConfirmed(false);
    expect(store[MessageGuardController.autoStartKey], '0');
    expect(c.readyCount, 3);
  });

  test('后台常驻开关：调用原生方法并即时计入就绪数', () async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    expect(c.keepAliveEnabled, isTrue);

    native.calls.clear();
    expect(await c.setKeepAliveEnabled(false), isFalse);
    expect(native.calls, <String>['setKeepAliveEnabled']);
    expect(c.keepAliveEnabled, isFalse);
    expect(c.readyCount, 1); // 只剩通知使用权

    await c.load();
    expect(c.keepAliveRunning, isFalse);
    expect(await c.setKeepAliveEnabled(true), isTrue);
    await c.load();
    expect(c.keepAliveEnabled, isTrue);
    expect(c.keepAliveRunning, isTrue);
    expect(c.readyCount, 2);
  });

  testWidgets('后台常驻服务没跑起来时页面给出「重新开启」', (tester) async {
    installMock();
    native.keepAliveRunning = false;
    final c = _controller(native, <String, String>{});
    await c.load();
    await pumpGuard(tester, c);

    expect(find.text('后台常驻'), findsOneWidget);
    expect(find.text('未运行'), findsOneWidget);
    expect(find.text('重新开启'), findsOneWidget);
  });

  test('系统设置跳转调用对应原生方法', () async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    native.calls.clear();

    await c.openNotificationAccess();
    await c.requestBatteryWhitelist();
    await c.openAutoStart();
    await c.openAssociateStart();
    await c.openAppDetails();

    expect(native.calls, <String>[
      'openNotificationAccessSettings',
      'requestBatteryWhitelist',
      'openAutoStartSettings',
      'openAssociateStartSettings',
      'openAppDetailsSettings',
    ]);
  });

  testWidgets('消息保障页展示五项状态与进度', (tester) async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    await pumpGuard(tester, c);

    expect(find.text('通知使用权'), findsOneWidget);
    expect(find.text('后台常驻'), findsOneWidget);
    expect(find.text('常驻中'), findsOneWidget);
    expect(find.text('后台白名单'), findsOneWidget);
    expect(find.text('自启动'), findsOneWidget);
    expect(find.text('关联启动'), findsOneWidget);
    expect(find.textContaining('2/5'), findsOneWidget);
    expect(find.text('已开启'), findsOneWidget);
    expect(find.text('未加入'), findsOneWidget);
    expect(find.text('待确认'), findsNWidgets(2));
    expect(find.textContaining('小米'), findsOneWidget);
  });

  testWidgets('加入白名单走原生通道，回到页面刷新后变绿', (tester) async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    await pumpGuard(tester, c);
    expect(find.text('未加入'), findsOneWidget);

    await tester.tap(find.text('加入白名单'));
    await tester.pumpAndSettle();
    expect(native.calls, contains('requestBatteryWhitelist'));

    // 模拟用户在系统弹窗里点了允许 → 回页面刷新
    native.batteryWhitelisted = true;
    await tester.tap(find.byKey(const ValueKey('guard-refresh')));
    await tester.pumpAndSettle();
    expect(find.text('已加入'), findsOneWidget);
    expect(find.text('已加入白名单'), findsOneWidget);
    expect(find.textContaining('3/5'), findsOneWidget);
  });

  testWidgets('「我已开启」确认自启动并持久化', (tester) async {
    installMock();
    final store = <String, String>{};
    final c = _controller(native, store);
    await c.load();
    await pumpGuard(tester, c);
    expect(find.text('待确认'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('guard-autostart-confirm')));
    await tester.pumpAndSettle();

    expect(store[MessageGuardController.autoStartKey], '1');
    expect(find.text('已确认'), findsOneWidget);
    expect(find.text('撤销确认'), findsOneWidget);
    expect(find.textContaining('3/5'), findsOneWidget);
  });

  test('load：解析监听连接状态（授权还在但系统没重绑）', () async {
    installMock();
    native.listenerConnected = false;
    final c = _controller(native, <String, String>{});
    await c.load();

    expect(c.notificationAccess, isTrue);
    expect(c.listenerConnected, isFalse);
    expect(c.notificationReady, isFalse);
  });

  test('重新连接调用原生 rebindListener', () async {
    installMock();
    native.listenerConnected = false;
    final c = _controller(native, <String, String>{});
    await c.load();
    native.calls.clear();

    expect(await c.rebindListener(), isTrue);
    expect(native.calls, <String>['rebindListener']);
  });

  testWidgets('进页面自动重连：监听未连接时自动 requestRebind 并恢复', (tester) async {
    installMock();
    native.listenerConnected = false;
    final c = _controller(native, <String, String>{});
    await pumpGuard(tester, c);

    // 进页面自动重连（进 App 时原生 onResume 也会重连，这里兜底）
    expect(native.calls, contains('rebindListener'));
    expect(find.text('已开启'), findsOneWidget);
    expect(find.text('监听服务已连接'), findsOneWidget);
    expect(find.text('未连接'), findsNothing);
  });

  testWidgets('自动重连失败时显示「重新连接」，手动重试成功后恢复', (tester) async {
    installMock();
    native.listenerConnected = false;
    native.rebindConnects = false;
    final c = _controller(native, <String, String>{});
    await pumpGuard(tester, c);

    expect(find.text('未连接'), findsOneWidget);
    expect(find.text('重新连接'), findsOneWidget);
    expect(find.textContaining('正在等待系统响应'), findsOneWidget);

    // 用户在系统里放行（或 ROM 第二次响应）后手动重试
    native.rebindConnects = true;
    await tester.tap(find.text('重新连接'));
    await tester.pumpAndSettle();

    expect(find.text('已开启'), findsOneWidget);
    expect(find.text('监听服务已连接'), findsOneWidget);
    expect(find.text('未连接'), findsNothing);
  });

  test('load：解析自动重连状态与尝试次数（2.14.2 状态机）', () async {
    installMock();
    native.listenerConnected = false;
    native.rebindConnects = false;
    native.listenerState = 'rebinding';
    native.healAttempts = 5;
    final c = _controller(native, <String, String>{});
    await c.load();

    expect(c.listenerState, 'rebinding');
    expect(c.listenerHealAttempts, 5);
    expect(c.notificationReady, isFalse);
  });

  test('listenerDiagnostics 返回原生诊断文本（不含通知内容）', () async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    native.calls.clear();

    final text = await c.listenerDiagnostics();
    expect(text, contains('通知监听诊断'));
    expect(native.calls, <String>['listenerDiagnostics']);
  });

  testWidgets('自动重连持续失败：提示手动处理并提供「复制诊断」入口', (tester) async {
    installMock();
    native.listenerConnected = false;
    native.rebindConnects = false;
    native.listenerState = 'needsUser';
    native.healAttempts = 9;
    final c = _controller(native, <String, String>{});
    await pumpGuard(tester, c);

    expect(find.textContaining('系统一直拒绝自动重绑'), findsWidgets);
    expect(find.text('复制诊断'), findsOneWidget);

    await tester.tap(find.text('复制诊断'));
    await tester.pumpAndSettle();
    expect(native.calls, contains('listenerDiagnostics'));
  });
}
