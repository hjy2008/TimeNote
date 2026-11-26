import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'features/home/home_page.dart';

class TasksApp extends StatelessWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  const TasksApp({
    super.key,
    required this.repository,
    required this.channelRepository,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '日程',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: HomePage(
        repository: repository,
        channelRepository: channelRepository,
      ),
    );
  }
}
