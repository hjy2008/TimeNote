import 'package:flutter/services.dart';

import '../../data/models/raw_notification.dart';

/// 与原生 Android NotificationListenerService 通信的桥
///
/// 原生侧（Kotlin）在收到通知时通过 EventChannel 推送 Map：
/// {id, packageName, appName, title, text, timestamp}
class NotificationBridge {
  static const EventChannel _events =
      EventChannel('tasks_flutter/notifications');
  static const MethodChannel _methods =
      MethodChannel('tasks_flutter/notification_methods');

  /// 通知流
  Stream<RawNotification> get notifications =>
      _events.receiveBroadcastStream().map(_parse).where((e) => e != null).cast<RawNotification>();

  RawNotification? _parse(dynamic raw) {
    if (raw is! Map) return null;
    final m = raw.cast<Object?, Object?>();
    return RawNotification(
      id: (m['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()) as String,
      packageName: (m['packageName'] ?? '') as String,
      appName: (m['appName'] ?? '未知') as String,
      title: (m['title'] ?? '') as String,
      text: (m['text'] ?? '') as String,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(
          (m['timestamp'] as int?) ?? DateTime.now().millisecondsSinceEpoch),
    );
  }

  /// 跳转到「通知使用权」授权页（引导用户开启监听权限）
  Future<void> openNotificationAccessSettings() =>
      _methods.invokeMethod('openNotificationAccessSettings');

  /// 查询本 App 的通知使用权是否已开启
  Future<bool> isNotificationAccessEnabled() async {
    try {
      return await _methods.invokeMethod<bool>('isNotificationAccessEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }
}
