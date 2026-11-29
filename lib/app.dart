import 'package:flutter/material.dart';

import 'core/app_settings.dart';
import 'core/theme/animations.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/channel_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'features/home/home_page.dart';
import 'features/onboarding/guide_page.dart';
import 'features/onboarding/privacy_policy_page.dart';
import 'features/settings/message_guard_page.dart';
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
            child: _RootGate(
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

/// 启动落地页：首次打开先展示「使用指引」，看过后进入主页。
///
/// 「已看过」存在 SQLite（`AppSettings.onboardingDone`），不会每次启动都弹；
/// 想重看可走 设置 → 关于 → 使用指引（独立路由，不影响这里）。
class _RootGate extends StatelessWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;

  const _RootGate({
    required this.repository,
    required this.channelRepository,
    required this.pipeline,
  });

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    // 首次启动（含升级上来的旧用户）先展示隐私政策：
    // 「同意并继续」才进入使用指引 / 主页，「不同意」直接退出。
    if (!settings.privacyAccepted) {
      return const PrivacyPolicyPage(key: ValueKey('privacy'));
    }
    final done = settings.onboardingDone;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 360),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: done
          ? HomePage(
              key: const ValueKey('home'),
              repository: repository,
              channelRepository: channelRepository,
              pipeline: pipeline,
            )
          : GuidePage(
              key: const ValueKey('guide'),
              onFinished: () => AppSettings.instance.setOnboardingDone(true),
              onSkip: () => AppSettings.instance.setOnboardingDone(true),
              openGuard: () => Navigator.of(context).push(
                GlassPageRoute(page: MessageGuardPage()),
              ),
            ),
    );
  }
}
