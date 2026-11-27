import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/models/raw_notification.dart';
import 'package:tasks_flutter/services/llm/schedule_extractor.dart';

/// 提取失败原因（用于「日程提取失败」系统通知的文案）：
/// 抽不出日程时 lastError 要说明具体原因，而不是笼统一句失败。
void main() {
  RawNotification notif() => RawNotification(
        id: 'notif-1',
        packageName: 'com.tencent.mm',
        appName: '微信',
        title: '周五 19:00 饺子文化节',
        text: '鸿博园三楼',
        receivedAt: DateTime(2026, 11, 28, 10, 0),
      );

  test('没有可用的大模型渠道时，lastError 说明是渠道问题', () async {
    final extractor = ScheduleExtractor(() => null);
    final item = await extractor.extract(notif());
    expect(item, isNull);
    expect(extractor.lastError, '未配置可用的大模型渠道');
  });

  test('再次调用提取会重置上一次的失败原因', () async {
    final extractor = ScheduleExtractor(() => null);
    extractor.lastError = '旧错误';
    await extractor.extract(notif());
    expect(extractor.lastError, '未配置可用的大模型渠道');
  });
}
