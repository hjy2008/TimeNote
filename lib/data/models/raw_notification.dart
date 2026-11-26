/// 从系统通知监听中捕获的一条原始通知
class RawNotification {
  final String id;
  final String packageName; // 来源 App 包名
  final String appName; // 来源 App 名称（可读）
  final String title;
  final String text;
  final DateTime receivedAt;

  /// 处理状态
  final NotificationStatus status;

  /// Tier2 分类得分（未分类前为 null）
  final double? score;

  const RawNotification({
    required this.id,
    required this.packageName,
    required this.appName,
    required this.title,
    required this.text,
    required this.receivedAt,
    this.status = NotificationStatus.pending,
    this.score,
  });

  String get fullText => [title, text].where((s) => s.trim().isNotEmpty).join('｜');

  RawNotification copyWith({NotificationStatus? status, double? score}) =>
      RawNotification(
        id: id,
        packageName: packageName,
        appName: appName,
        title: title,
        text: text,
        receivedAt: receivedAt,
        status: status ?? this.status,
        score: score ?? this.score,
      );
}

enum NotificationStatus {
  pending, // 待分类
  rejected, // Tier1/Tier2 判定为非日程
  isSchedule, // 判定为日程，待 LLM 提取
  extracted, // 已提取为 ScheduleItem
  extractFailed, // LLM 提取失败
}
