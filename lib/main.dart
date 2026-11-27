import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_settings.dart';
import 'core/bootstrap.dart';
import 'core/theme/glass_shader.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';

/// 保持启动装配的存活引用（通知流订阅挂在它上面）
AppBootstrap? _bootstrap;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 预加载液态玻璃着色器（失败自动回退到纯边框样式）
  await LiquidGlassShader.load();

  final scheduleRepo = ScheduleRepository();
  final channelRepo = ChannelRepository();
  await scheduleRepo.load();
  await channelRepo.load();
  await AppSettings.instance.load();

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
