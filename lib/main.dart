import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_settings.dart';
import 'core/bootstrap.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'services/notifications/schedule_notifier.dart';

/// 保持启动装配的存活引用（通知流订阅挂在它上面）
AppBootstrap? _bootstrap;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final scheduleRepo = ScheduleRepository();
  final channelRepo = ChannelRepository();
  await scheduleRepo.load();
  await channelRepo.load();
  await AppSettings.instance.load();

  // 「成功添加日程」通知：绑定优先级 / 删除按钮回调；
  // 补上 App 未运行期间在通知上点选的动作
  ScheduleNotifier.instance.attach(
    onSetPriority: scheduleRepo.setPriority,
    onDelete: scheduleRepo.remove,
  );
  await ScheduleNotifier.instance.applyPending();

  // 后台管线：加载模型 + 订阅原生通知；失败不阻塞 UI
  final bootstrap = AppBootstrap(
    repository: scheduleRepo,
    channelRepository: channelRepo,
  );
  _bootstrap = bootstrap;
  await bootstrap.start();

  runApp(TasksApp(
    repository: scheduleRepo,
    channelRepository: channelRepo,
    pipeline: bootstrap.pipeline,
  ));
}
