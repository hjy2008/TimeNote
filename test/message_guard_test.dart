import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/settings/message_guard_page.dart';
import 'package:tasks_flutter/services/background/message_guard.dart';

/// 「消息保障」的假原生实现：记录调用、可动态改状态
class _MockNative {
  bool notificationAccess = true;
  bool batteryWhitelisted = false;
  String manufacturer = 'Xiaomi';
  final List<String> calls = <String>[];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    if (call.method == 'getState') {
      return <String, Object?>{
        'notificationAccess': notificationAccess,
        'batteryWhitelisted': batteryWhitelisted,
        'manufacturer': manufacturer,
      };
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
      home: MessageGuardPage(controller: controller),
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
    expect(c.readyCount, 2);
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
  });

  test('确认自启动 / 关联启动写入设置并即时计入就绪数', () async {
    installMock();
    final store = <String, String>{};
    final c = _controller(native, store);
    await c.load();
    expect(c.readyCount, 1); // 只有通知使用权

    await c.setAutoStartConfirmed(true);
    await c.setAssociateStartConfirmed(true);
    expect(store[MessageGuardController.autoStartKey], '1');
    expect(store[MessageGuardController.associateStartKey], '1');
    expect(c.readyCount, 3);

    await c.setAutoStartConfirmed(false);
    expect(store[MessageGuardController.autoStartKey], '0');
    expect(c.readyCount, 2);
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

  testWidgets('消息保障页展示四项状态与进度', (tester) async {
    installMock();
    final c = _controller(native, <String, String>{});
    await c.load();
    await pumpGuard(tester, c);

    expect(find.text('通知使用权'), findsOneWidget);
    expect(find.text('后台白名单'), findsOneWidget);
    expect(find.text('自启动'), findsOneWidget);
    expect(find.text('关联启动'), findsOneWidget);
    expect(find.textContaining('1/4'), findsOneWidget);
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
    expect(find.textContaining('2/4'), findsOneWidget);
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
    expect(find.textContaining('2/4'), findsOneWidget);
  });
}
