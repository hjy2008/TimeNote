import 'package:flutter/material.dart';

import 'core/app_settings.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'features/home/home_page.dart';
import 'features/settings/update_prompt_host.dart';
import 'services/background/notification_pipeline.dart';

class TasksApp extends StatelessWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;
  const TasksApp({
    super.key,
    required this.repository,
    required this.channelRepository,
    this.pipeline,
  });

  @override
  Widget build(BuildContext context) {
    // 主题模式跟随设置页的「外观」选项（浅色 / 深色 / 跟随系统），即时生效
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        return MaterialApp(
          title: '时笺',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          // 深浅色切换过渡：ThemeData（含 AppPalette 调色板）在 450ms 内渐变，
          // 背景渐变 / 文字 / 卡片 / 描边一起平滑变色，不会瞬间跳变
          themeAnimationDuration: const Duration(milliseconds: 450),
          themeAnimationCurve: Curves.easeInOutCubic,
          themeMode: switch (AppSettings.instance.themeMode) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          home: UpdatePromptHost(
            child: HomePage(
              repository: repository,
              channelRepository: channelRepository,
              pipeline: pipeline,
            ),
          ),
        );
      },
    );
  }
}
