import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/bootstrap.dart';
import 'core/theme/glass_shader.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 预加载液态玻璃着色器（失败自动回退到纯边框样式）
  await LiquidGlassShader.load();

  final scheduleRepo = ScheduleRepository();
  final channelRepo = ChannelRepository();
  await scheduleRepo.load();
  await channelRepo.load();

  // 后台管线：加载模型 + 订阅原生通知；失败不阻塞 UI
  unawaited(AppBootstrap(
    repository: scheduleRepo,
    channelRepository: channelRepo,
  ).start());

  runApp(TasksApp(
    repository: scheduleRepo,
    channelRepository: channelRepo,
  ));
}
