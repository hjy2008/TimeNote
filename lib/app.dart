import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'features/home/home_page.dart';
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
    return MaterialApp(
      title: '日程',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomePage(
        repository: repository,
        channelRepository: channelRepository,
        pipeline: pipeline,
      ),
    );
  }
}
