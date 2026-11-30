import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/services/notifications/schedule_notifier.dart';

/// 「成功添加日程」通知的 Dart 侧行为：
/// - 通知参数包含日程 id / 标题 / 时间 / 地点
/// - 发不出去（无权限）时自动申请一次通知权限
/// - 通知按钮写入的标签 / 删除队列会被 applyPending 应用
/// - 原生回调（App 运行中点了按钮）会立刻消费队列

const MethodChannel _channel =
    MethodChannel('tasks_flutter/notification_methods');
const StandardMethodCodec _codec = StandardMethodCodec();

ScheduleItem _item() => ScheduleItem(
      id: 'sched-1',
      title: '饺子文化节',
      startTime: DateTime(2026, 12, 18, 19, 0),
      location: '鸿博园三楼',
      sourceApp: '微信',
      rawText: '12月18日 19:00 饺子文化节 鸿博园三楼',
      confidence: 1,
      createdAt: DateTime(2026, 11, 27, 22, 0),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Future<Object?> Function(MethodCall call) mockHandler;

  TestDefaultBinaryMessenger messenger() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    AppSettings.instance.resetForTest();
    ScheduleNotifier.instance.debugReset();
    mockHandler = (call) async => null;
    messenger().setMockMethodCallHandler(_channel, (call) => mockHandler(call));
  });

  tearDown(() {
    messenger().setMockMethodCallHandler(_channel, null);
    ScheduleNotifier.instance.debugReset();
  });

  test('添加成功后发送通知，参数带上 id / 标题 / 时间 / 地点', () async {
    MethodCall? captured;
    mockHandler = (call) async {
      captured = call;
      return true;
    };

    await ScheduleNotifier.instance.notifyAdded(_item());

    expect(captured, isNotNull);
    expect(captured!.method, 'showScheduleAdded');
    final args = captured!.arguments as Map;
    expect(args['id'], 'sched-1');
    expect(args['title'], '饺子文化节');
    expect(args['time'], contains('12月18日'));
    expect(args['time'], contains('19:00'));
    expect(args['location'], '鸿博园三楼');
  });

  test('没有地点时传空串（原生显示「未填写」）', () async {
    Map? args;
    mockHandler = (call) async {
      args = call.arguments as Map?;
      return true;
    };

    final noLocation = ScheduleItem(
      id: 'sched-2',
      title: '项目评审',
      sourceApp: '手动输入',
      rawText: '明天下午三点开项目评审会',
      confidence: 1,
      createdAt: DateTime(2026, 11, 27, 22, 0),
    );
    await ScheduleNotifier.instance.notifyAdded(noLocation);

    expect(args?['location'], '');
    expect(args?['time'], '时间待定');
  });

  test('通知发不出去时只自动申请一次权限', () async {
    var requestCount = 0;
    mockHandler = (call) async {
      if (call.method == 'showScheduleAdded') return false;
      if (call.method == 'requestNotificationPermission') {
        requestCount++;
        return false;
      }
      return null;
    };

    await ScheduleNotifier.instance.notifyAdded(_item());
    await ScheduleNotifier.instance.notifyAdded(_item());

    expect(requestCount, 1);
  });

  test('applyPending 应用通知按钮写入的标签（旧 index 映射到默认标签）', () async {
    final applied = <String, String>{};
    ScheduleNotifier.instance.attach(
      onSetTag: (id, tagId) async => applied[id] = tagId,
    );
    mockHandler = (call) async {
      if (call.method == 'consumePendingScheduleActions') {
        return <Map<Object?, Object?>>[
          {'type': 'priority', 'id': 'a', 'priority': 2},
          {'type': 'priority', 'id': 'b', 'priority': 0},
          {'type': 'priority', 'id': 'bad', 'priority': 99},
        ];
      }
      return null;
    };

    await ScheduleNotifier.instance.applyPending();

    expect(applied.length, 2, reason: '非法 index 应被丢弃');
    expect(applied['a'], TagCatalog.urgentId);
    expect(applied['b'], TagCatalog.normalId);
  });

  test('applyPending 应用通知上的「删除」动作（删除优先于改标签）', () async {
    final deleted = <String>[];
    ScheduleNotifier.instance.attach(
      onSetTag: (id, tagId) async {},
      onDelete: (id) async => deleted.add(id),
    );
    mockHandler = (call) async {
      if (call.method == 'consumePendingScheduleActions') {
        return <Map<Object?, Object?>>[
          {'type': 'delete', 'id': 'sched-1'},
          {'type': 'delete', 'id': 'sched-2'},
          // 2.12 及更早的原生队列没有 type 字段：按改标签处理，不应误删
          {'id': 'sched-3', 'priority': 1},
        ];
      }
      return null;
    };

    await ScheduleNotifier.instance.applyPending();

    expect(deleted, <String>['sched-1', 'sched-2']);
  });

  test('通知权限刚授予 → 补发刚才没发出去的那条通知', () async {
    ScheduleNotifier.instance.attach(onSetTag: (id, tagId) async {});
    final posted = <MethodCall>[];
    mockHandler = (call) async {
      if (call.method == 'showScheduleAdded') {
        posted.add(call);
        return posted.length > 1; // 第一次无权限失败，授予后补发成功
      }
      if (call.method == 'requestNotificationPermission') return false;
      return null;
    };

    await ScheduleNotifier.instance.notifyAdded(_item());
    await messenger().handlePlatformMessage(
      _channel.name,
      _codec.encodeMethodCall(
          const MethodCall('onNotificationPermissionGranted')),
      (_) {},
    );
    await pumpEventQueue();

    expect(posted.length, 2, reason: '权限授予后应补发一次');
    expect((posted.last.arguments as Map)['id'], 'sched-1');
  });

  test('App 运行中收到原生回调 → 立刻消费队列', () async {
    final applied = <String, String>{};
    ScheduleNotifier.instance.attach(
      onSetTag: (id, tagId) async => applied[id] = tagId,
    );
    mockHandler = (call) async {
      if (call.method == 'consumePendingScheduleActions') {
        return <Map<Object?, Object?>>[
          {'type': 'priority', 'id': 'x', 'priority': 1},
        ];
      }
      return null;
    };

    // 模拟原生 MainActivity 的 invokeMethod("onScheduleAction")
    await messenger().handlePlatformMessage(
      _channel.name,
      _codec.encodeMethodCall(const MethodCall('onScheduleAction')),
      (_) {},
    );
    await pumpEventQueue();

    expect(applied['x'], TagCatalog.mediumId);
  });

  test('提取失败时发「日程提取失败」通知：带来源 / 标题 / 原因', () async {
    MethodCall? captured;
    mockHandler = (call) async {
      captured = call;
      return true;
    };

    await ScheduleNotifier.instance.notifyExtractFailed(
      source: '微信',
      title: '周五 19:00 饺子文化节 鸿博园三楼',
      reason: '未配置可用的大模型渠道',
    );

    expect(captured, isNotNull);
    expect(captured!.method, 'showExtractFailed');
    final args = captured!.arguments as Map;
    expect(args['source'], '微信');
    expect(args['title'], contains('饺子文化节'));
    expect(args['reason'], '未配置可用的大模型渠道');
  });

  test('发送测试通知：走 showTestNotification 通道方法', () async {
    MethodCall? captured;
    mockHandler = (call) async {
      captured = call;
      return true;
    };

    final shown = await ScheduleNotifier.instance.notifyTest();

    expect(shown, isTrue);
    expect(captured?.method, 'showTestNotification');
  });

  test('提取失败通知发不出去时也自动申请一次通知权限', () async {
    var requestCount = 0;
    mockHandler = (call) async {
      if (call.method == 'showExtractFailed') return false;
      if (call.method == 'requestNotificationPermission') {
        requestCount++;
        return false;
      }
      return null;
    };

    await ScheduleNotifier.instance.notifyExtractFailed(
        source: '短信', title: '明天下午三点开会');
    expect(requestCount, 1);
  });

  test('通知上的标签按钮 = 设置里的标签（顺序 / 名称 / id 同步）', () async {
    // 设置里把「紧急」拖到最后（中等 / 一般 / 紧急），再把中等改名「重要」
    final settings = AppSettings.instance;
    await settings.reorderTags(0, 3);
    await settings.updateTag(settings.tags.first.copyWith(name: '重要'));

    Map? args;
    mockHandler = (call) async {
      args = call.arguments as Map?;
      return true;
    };
    await ScheduleNotifier.instance.notifyAdded(_item());

    final buttons = (args?['tagButtons'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    expect(buttons.length, 3);
    expect(buttons.map((b) => b['id']).toList(),
        [TagCatalog.mediumId, TagCatalog.normalId, TagCatalog.urgentId]);
    expect(buttons.map((b) => b['name']).toList(), ['重要', '一般', '紧急']);
    // 旧版原生兼容字段：文案顺序一致
    expect(args?['tagLabels'], ['重要', '一般', '紧急']);
  });

  test('标签多于 3 个时通知只带前 3 个（Android 通知按钮上限）', () async {
    final settings = AppSettings.instance;
    await settings.addTag(const AppTag(
        id: 'tag_work', name: '工作', color: 0xFF00C853, icon: 'work'));
    await settings.addTag(const AppTag(
        id: 'tag_life', name: '生活', color: 0xFFFF9500, icon: 'label'));

    Map? args;
    mockHandler = (call) async {
      args = call.arguments as Map?;
      return true;
    };
    await ScheduleNotifier.instance.notifyAdded(_item());

    final buttons = args?['tagButtons'] as List;
    expect(buttons.length, 3);
    expect((buttons.first as Map)['id'], TagCatalog.urgentId);
  });

  test('applyPending 优先按 tag_id 应用，标签被删时回落默认标签', () async {
    final settings = AppSettings.instance;
    await settings.addTag(const AppTag(
        id: 'tag_work', name: '工作', color: 0xFF00C853, icon: 'work'));
    final applied = <String, String>{};
    ScheduleNotifier.instance.attach(
      onSetTag: (id, tagId) async => applied[id] = tagId,
    );
    mockHandler = (call) async {
      if (call.method == 'consumePendingScheduleActions') {
        return <Map<Object?, Object?>>[
          // 新版原生：直接回传用户标签 id（priority 只作旧版兼容）
          {'type': 'priority', 'id': 'a', 'tag_id': 'tag_work', 'priority': 2},
          // 标签已被删除：回落到默认标签，不会变成无名标签
          {'type': 'priority', 'id': 'b', 'tag_id': 'tag_gone', 'priority': 0},
        ];
      }
      return null;
    };

    await ScheduleNotifier.instance.applyPending();

    expect(applied['a'], 'tag_work');
    expect(applied['b'], TagCatalog.normalId);
  });
}
