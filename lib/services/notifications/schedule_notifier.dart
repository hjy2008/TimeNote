import 'package:flutter/services.dart';

import '../../core/app_settings.dart';
import '../../core/tags/app_tag.dart';
import '../../data/models/schedule_item.dart';

/// 「成功添加日程」系统通知（含用户标签的快捷按钮 + 删除）。
///
/// 原生侧（MainActivity）负责发通知：标题固定「成功添加日程」，正文列
/// 标题 / 时间 / 地点；按钮取「设置 → 标签」里的标签（按用户排序取前 3 个，
/// 改名 / 增删 / 排序都会同步）。点按钮不会拉起 App，而是把动作写进原生队列
/// [PendingScheduleActionStore]：改标签 `{type: priority, id, tag_id}`
/// （旧字段名 priority 保留：旧版原生只回传 priority 数值 0/1/2，按默认标签
/// normal/medium/urgent 映射）、删除 `{type: delete, id}`。
///
/// Dart 侧两条路径消费这个队列：
/// 1. App 正在运行：原生发广播 → MainActivity 回调 `onScheduleAction` → 这里立刻
///    `applyPending()`，仓库刷新后列表即时变色 / 该条进回收站；
/// 2. App 没在运行：下次启动时 [applyPending] 统一补上。
class ScheduleNotifier {
  ScheduleNotifier._();
  static final ScheduleNotifier instance = ScheduleNotifier._();

  static const MethodChannel _channel =
      MethodChannel('tasks_flutter/notification_methods');

  /// 原生回调：按钮点选后写入队列，通知 Dart 消费
  static const String _onScheduleActionMethod = 'onScheduleAction';

  /// 2.12 及更早版本的方法名（原生旧实现），保留兼容
  static const String _onPriorityActionLegacyMethod = 'onPriorityAction';

  /// 原生回调：通知权限刚授予（补发上一条没发出去的通知）
  static const String _onGrantedMethod = 'onNotificationPermissionGranted';

  Future<void> Function(String id, String tagId)? _onTag;

  /// 绑定「删除」动作（通常是 ScheduleRepository.remove，进回收站）
  Future<void> Function(String id)? _onDelete;

  /// 每次启动只自动申请一次通知权限，避免反复弹窗
  bool _permissionAsked = false;

  /// 最近一次添加的日程：权限刚授予时用它补发通知
  ScheduleItem? _lastAdded;

  /// 绑定「应用标签 / 删除」动作（通常是 ScheduleRepository.setTag / remove）
  void attach({
    required Future<void> Function(String id, String tagId) onSetTag,
    Future<void> Function(String id)? onDelete,
  }) {
    _onTag = onSetTag;
    _onDelete = onDelete;
    _channel.setMethodCallHandler(_handlePlatformCall);
  }

  Future<Object?> _handlePlatformCall(MethodCall call) async {
    if (call.method == _onScheduleActionMethod ||
        call.method == _onPriorityActionLegacyMethod) {
      await applyPending();
    } else if (call.method == _onGrantedMethod) {
      // 用户刚点「允许」：把刚才因为没权限而没弹出的那条补发一次
      final last = _lastAdded;
      if (last != null) await _post(last);
    }
    return null;
  }

  /// 落库成功后发通知。失败（无权限 / 非 Android 平台）时静默，并在
  /// 无权限时自动申请一次通知权限。
  Future<void> notifyAdded(ScheduleItem item) async {
    _lastAdded = item;
    try {
      final shown = await _post(item);
      if (shown != true) await _requestPermissionOnce();
    } on MissingPluginException {
      // 测试 / 非 Android 环境：没有原生实现，忽略
    } catch (_) {
      // 通知失败不应影响添加日程本身
    }
  }

  /// 提取失败提醒：后台收到「判定为日程」的通知但大模型没提取成功时发出来，
  /// 提示用户回 App 查看日志或手动补录（无通知权限时静默并申请一次权限）。
  Future<void> notifyExtractFailed({
    required String source,
    required String title,
    String? reason,
  }) async {
    final safeTitle =
        title.length > 80 ? '${title.substring(0, 80)}…' : title;
    try {
      final shown = await _channel.invokeMethod<bool>('showExtractFailed', {
        'source': source,
        'title': safeTitle,
        'reason': reason ?? '渠道未配置或请求失败',
      });
      if (shown != true) await _requestPermissionOnce();
    } on MissingPluginException {
      // 测试 / 非 Android 环境：没有原生实现，忽略
    } catch (_) {
      // 失败提醒本身失败不应影响主流程
    }
  }

  /// 设置页「发送测试通知」：发一条测试通知，用来核对图标 / 提示音 / 权限
  Future<bool> notifyTest() async {
    try {
      final shown = await _channel.invokeMethod<bool>('showTestNotification');
      if (shown != true) await _requestPermissionOnce();
      return shown == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 调原生发通知，返回是否真的发出（null = 通道不可用）
  Future<bool?> _post(ScheduleItem item) async {
    final tagButtons = _tagButtons();
    return _channel.invokeMethod<bool>('showScheduleAdded', {
      'id': item.id,
      'title': item.title,
      'time': item.timeLabel,
      'location': item.location ?? '',
      // 通知上的快捷按钮 = 用户在「设置 → 标签」里的标签（按用户排序取前 3 个），
      // 原生侧只负责显示与回传 id，改标签 / 改名 / 删除 / 排序都会同步。
      'tagButtons': tagButtons,
      // 兼容旧版原生实现：只有文案时按默认三档顺序展示
      'tagLabels': [for (final b in tagButtons) b['name']],
    });
  }

  Future<void> _requestPermissionOnce() async {
    if (_permissionAsked) return;
    _permissionAsked = true;
    try {
      await _channel.invokeMethod<bool>('requestNotificationPermission');
    } on MissingPluginException {
      // 忽略
    } catch (_) {
      // 忽略
    }
  }

  /// 通知按钮：按用户设置里的标签顺序取前 3 个（Android 通知最多显示 3 个按钮）。
  /// 返回 [{id, name}]，原生按顺序展示、点选后把 id 回传。
  static List<Map<String, String>> _tagButtons() {
    final tags = AppSettings.instance.tags;
    return [
      for (final t in tags.take(3)) {'id': t.id, 'name': t.name},
    ];
  }

  /// 取走原生队列里由通知按钮写入的动作（改标签 / 删除）并应用，应用后队列清空。
  ///
  /// 兼容 2.12 及更早的原生队列格式：没有 `type` 字段的按「改标签」处理。
  Future<void> applyPending() async {
    final onSetTag = _onTag;
    final onDelete = _onDelete;
    if (onSetTag == null && onDelete == null) return;
    try {
      final pending = await _channel
          .invokeListMethod<Map<Object?, Object?>>('consumePendingScheduleActions');
      if (pending == null) return;
      for (final entry in pending) {
        final id = entry['id'];
        if (id is! String || id.isEmpty) continue;
        final type = entry['type'] as String? ?? 'priority';
        if (type == 'delete') {
          if (onDelete != null) await onDelete(id);
        } else {
          final tagId = _tagIdForAction(entry);
          if (onSetTag == null || tagId == null) continue;
          await onSetTag(id, tagId);
        }
      }
    } on MissingPluginException {
      // 测试 / 非 Android 环境
    } catch (_) {
      // 队列消费失败不阻塞启动
    }
  }

  /// 队列里的动作 → 标签 id。
  ///
  /// 新版原生回传用户标签的 `tag_id`（改名 / 自定义标签 / 排序都靠它）；
  /// 旧版原生只有 index（2.14 及更早的 low=0 / medium=1 / high=2），按默认三档
  /// 映射。标签被用户删掉时改落到默认标签，旧通知上的按钮也不会把日程变成
  /// 无名标签。
  static String? _tagIdForAction(Map<Object?, Object?> entry) {
    final settings = AppSettings.instance;
    final raw = entry['tag_id'];
    if (raw is String && raw.isNotEmpty) {
      if (settings.tagById(raw) != null) return raw;
      return settings.defaultTag?.id;
    }
    final i = (entry['priority'] as num?)?.toInt();
    if (i == null || i < 0 || i > 2) return null;
    final mapped = TagCatalog.legacyTagIdForPriority(i);
    if (settings.tagById(mapped) != null) return mapped;
    return settings.defaultTag?.id;
  }

  /// 测试用：重置单例状态与平台回调
  void debugReset() {
    _permissionAsked = false;
    _lastAdded = null;
    _onTag = null;
    _onDelete = null;
    _channel.setMethodCallHandler(null);
  }
}
