import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/models/raw_notification.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../services/background/notification_pipeline.dart';
import '../detail/detail_page.dart';
import '../settings/settings_page.dart';
import 'widgets/schedule_card.dart';

/// 主页：液态玻璃时间线（错峰入场动画 + 平滑转场）
class HomePage extends StatelessWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;
  const HomePage({
    super.key,
    required this.repository,
    required this.channelRepository,
    this.pipeline,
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
              page: SettingsPage(
                  channelRepository: channelRepository,
                  repository: repository,
                  pipeline: pipeline,
                ),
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

  void _showInputSheet(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _ManualInputSheet(pipeline: pipeline),
    );
  }

  Widget _glassFab(BuildContext context) {
    return LiquidGlass(
      radius: 22,
      blur: 18,
      tint: 0.22,
      padding: const EdgeInsets.all(16),
      onTap: () => _showInputSheet(context),
      child: const Icon(Icons.edit_note_rounded, color: Colors.white, size: 24),
    );
  }
}

/// 手动输入消息 → 走同一条「关键词 → 本地模型 → AI 提取」管线
class _ManualInputSheet extends StatefulWidget {
  final NotificationPipeline? pipeline;
  const _ManualInputSheet({this.pipeline});

  @override
  State<_ManualInputSheet> createState() => _ManualInputSheetState();
}

class _ManualInputSheetState extends State<_ManualInputSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final pipeline = widget.pipeline;
    final messenger = ScaffoldMessenger.of(context);
    if (pipeline == null) {
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('分析管线尚未就绪，请稍后再试')),
      );
      return;
    }
    pipeline.handle(RawNotification(
      id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
      packageName: 'manual',
      appName: '手动输入',
      title: '手动输入',
      text: text,
      receivedAt: DateTime.now(),
    ));
    Navigator.of(context).pop();
    messenger.showSnackBar(
      const SnackBar(content: Text('已提交分析，判定与结果见 设置 → 日志')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 28),
        child: LiquidGlass(
          radius: 26,
          blur: 26,
          tint: 0.24,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded,
                      size: 20, color: Color(0xFF0A84FF)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('输入消息 · AI 添加日程',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(Icons.close_rounded,
                        size: 20, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                cursorColor: const Color(0xFF0A84FF),
                decoration: const InputDecoration(
                  hintText: '例如：明天下午 3 点在会议室评审，记得带电脑',
                  hintStyle: TextStyle(color: Colors.white38, fontSize: 14),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '消息会走同一条管线：关键词 → 本地模型置信度 → AI 提取并添加日程。',
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Colors.white.withOpacity(0.5)),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: LiquidGlass(
                  radius: 14,
                  tint: 0.3,
                  blur: 12,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 10),
                  onTap: _submit,
                  child: const Text('分析并添加',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
