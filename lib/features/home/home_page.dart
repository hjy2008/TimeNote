import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../detail/detail_page.dart';
import '../settings/settings_page.dart';
import 'widgets/schedule_card.dart';

/// 主页：液态玻璃时间线（错峰入场动画 + 平滑转场）
class HomePage extends StatelessWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  const HomePage({
    super.key,
    required this.repository,
    required this.channelRepository,
  });

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: repository,
            builder: (context, _) {
              final items = repository.items;
              return CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: FadeSlideIn(
                      offsetY: 12,
                      child: _buildHeader(context, items.length),
                    ),
                  ),
                  if (items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: FadeSlideIn(delay: const Duration(milliseconds: 80), child: _buildEmpty(context)),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                      sliver: SliverList.builder(
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final item = items[i];
                          return FadeSlideIn(
                            delay: Duration(milliseconds: 60 + i * 55),
                            child: ScheduleCard(
                              item: item,
                              onTap: () => Navigator.of(context).push(
                                GlassPageRoute(page: DetailPage(item: item)),
                              ),
                              onCopy: () => Clipboard.setData(
                                ClipboardData(text: item.rawText),
                              ),
                              onDelete: () {
                                repository.remove(item.id);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        floatingActionButton: _glassFab(context),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, int count) {
    final today = DateFormat('M月d日 EEEE').format(DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('日程',
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: Colors.white)),
                const SizedBox(height: 4),
                Text(today,
                    style: TextStyle(
                        fontSize: 14, color: Colors.white.withOpacity(0.65))),
              ],
            ),
          ),
          LiquidGlass(
            radius: 20,
            blur: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.event_note_rounded,
                    size: 16, color: Colors.white),
                const SizedBox(width: 6),
                Text('$count 项',
                    style: const TextStyle(
                        fontSize: 13, color: Colors.white, height: 1)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          LiquidGlass(
            radius: 20,
            blur: 16,
            padding: const EdgeInsets.all(10),
            onTap: () => Navigator.of(context).push(GlassPageRoute(
              page: SettingsPage(channelRepository: channelRepository),
            )),
            child: const Icon(Icons.tune_rounded, size: 18, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: LiquidGlass(
          radius: 28,
          refract: true,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 40, color: Colors.white.withOpacity(0.85)),
              const SizedBox(height: 16),
              const Text('还没有日程',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
              const SizedBox(height: 8),
              Text(
                '开启通知使用权后，来自微信、日历、邮件的日程通知会被自动识别并整理到这里。',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: Colors.white.withOpacity(0.65)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _glassFab(BuildContext context) {
    return LiquidGlass(
      radius: 22,
      blur: 18,
      tint: 0.22,
      padding: const EdgeInsets.all(16),
      onTap: () => Navigator.of(context).push(GlassPageRoute(
        page: SettingsPage(channelRepository: channelRepository),
      )),
      child: const Icon(Icons.add_rounded, color: Colors.white, size: 24),
    );
  }
}
