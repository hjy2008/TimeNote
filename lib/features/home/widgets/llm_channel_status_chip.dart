import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/animations.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../data/repositories/channel_repository.dart';
import '../../settings/llm_channel_page.dart';

const _amber = Color(0xFFFF9F0A);

/// 日程主页顶部的「大模型状态」小条，和通知服务状态条同款样式。
///
/// 只有「一个可用渠道都没有」（Base URL / Key 都没填全）时才显示：
/// 点按直达「添加渠道」页；渠道配好并保存后自动消失，不占地方。
class LlmChannelStatusChip extends StatelessWidget {
  /// 大模型渠道仓库（主页用全局实例，测试可注入）
  final ChannelRepository repository;

  const LlmChannelStatusChip({super.key, required this.repository});

  /// 渠道算「正常」：Base URL 与 Key 都不为空（加载完之前一律当作正常，避免闪一下）
  bool get _hasUsableChannel => repository.channels.any(
        (c) => c.baseUrl.trim().isNotEmpty && c.apiKey.trim().isNotEmpty,
      );

  void _openAddChannel(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(GlassPageRoute(page: LlmChannelPage(repository: repository)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        // 渠道已加载完且没有可用渠道时才显示
        if (!repository.loaded || _hasUsableChannel) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: GlassCard(
              key: const ValueKey('llm-channel-status-chip'),
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              onTap: () => _openAddChannel(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                        color: _amber, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.smart_toy_outlined,
                      size: 14, color: _amber),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '大模型未配置，点按添加渠道',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1,
                        fontWeight: FontWeight.w500,
                        color: context.fg(0.72),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded,
                      size: 14, color: context.fg(0.45)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
