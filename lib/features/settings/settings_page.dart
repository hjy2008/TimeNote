import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/models/llm_channel.dart';
import '../../services/background/notification_bridge.dart';
import 'llm_channels_page.dart';

/// 设置页：阈值、通知权限、大模型渠道、关于
class SettingsPage extends StatefulWidget {
  final ChannelRepository channelRepository;
  const SettingsPage({super.key, required this.channelRepository});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  double _threshold = AppConstants.scheduleThreshold;
  final _bridge = NotificationBridge();

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              FadeSlideIn(child: _topBar()),
              const SizedBox(height: 20),
              FadeSlideIn(delay: const Duration(milliseconds: 40), child: _thresholdSection()),
              const SizedBox(height: 18),
              FadeSlideIn(delay: const Duration(milliseconds: 90), child: _permissionSection()),
              const SizedBox(height: 18),
              FadeSlideIn(delay: const Duration(milliseconds: 140), child: _channelSection()),
              const SizedBox(height: 18),
              FadeSlideIn(delay: const Duration(milliseconds: 190), child: _aboutSection()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() => Row(
        children: [
          LiquidGlass(
            radius: 18,
            blur: 14,
            padding: const EdgeInsets.all(9),
            onTap: () => Navigator.of(context).pop(),
            child: const Icon(Icons.arrow_back_ios_new_rounded,
                size: 16, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Text('设置',
              style: TextStyle(
                  fontSize: 16, color: Colors.white.withOpacity(0.8))),
        ],
      );

  Widget _thresholdSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('识别阈值'),
          LiquidGlass(
            radius: 22,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('日程判定阈值',
                        style: TextStyle(fontSize: 15, color: Colors.white)),
                    const Spacer(),
                    Text(_threshold.toStringAsFixed(2),
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0A84FF))),
                  ],
                ),
                Slider(
                  value: _threshold,
                  min: 0.5,
                  max: 0.95,
                  divisions: 9,
                  onChanged: (v) => setState(() => _threshold = v),
                ),
                Text(
                  'Tier2 本地模型「日程」置信度 ≥ 阈值即判定为日程，并立即触发大模型分析。默认 0.70，与 sce.py 一致。',
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: Colors.white.withOpacity(0.6)),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _permissionSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('通知权限'),
          LiquidGlass(
            radius: 22,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('开启通知使用权',
                    style: TextStyle(fontSize: 15, color: Colors.white)),
                const SizedBox(height: 6),
                Text('读取通知用于本地识别，数据不出设备（仅对确认日程调用大模型）。',
                    style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: Colors.white.withOpacity(0.6))),
                const SizedBox(height: 14),
                _actionButton('去授权', () async {
                  try {
                    await _bridge.openNotificationAccessSettings();
                  } catch (_) {}
                }),
              ],
            ),
          ),
        ],
      );

  Widget _channelSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('大模型渠道'),
          ListenableBuilder(
            listenable: widget.channelRepository,
            builder: (context, _) {
              final active = widget.channelRepository.active;
              return LiquidGlass(
                radius: 22,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.hub_rounded,
                            size: 18, color: Colors.white70),
                        const SizedBox(width: 8),
                        Text(
                          active == null
                              ? '未配置渠道'
                              : active.name.isEmpty
                                  ? '未命名渠道'
                                  : active.name,
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white),
                        ),
                        const Spacer(),
                        if (active != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(active.protocol.label,
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.white70)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      active == null
                          ? '添加 OpenAI / Anthropic / Responses 兼容渠道，用于日程信息提取。'
                          : '当前模型：${active.selectedModel ?? (active.models.isNotEmpty ? active.models.first : "未选择")}',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: Colors.white.withOpacity(0.6)),
                    ),
                    const SizedBox(height: 14),
                    _actionButton('管理渠道', () {
                      Navigator.of(context).push(GlassPageRoute(
                        page: LlmChannelsPage(
                            repository: widget.channelRepository),
                      ));
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      );

  Widget _aboutSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('关于'),
          LiquidGlass(
            radius: 22,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv('本地分类模型', 'structbert-tiny (ONNX)'),
                _kv('模型体积', '33.5 MB'),
                _kv('单条推理延迟', '约 6 ms (CPU)'),
                _kv('判定逻辑', '复刻 sce.py · 阈值 0.7'),
                _kv('版本', '0.1.0'),
              ],
            ),
          ),
        ],
      );

  Widget _sectionTitle(String s) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 10),
        child: Text(s,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white.withOpacity(0.55))),
      );

  Widget _actionButton(String label, VoidCallback onTap) => LiquidGlass(
        radius: 14,
        tint: 0.28,
        blur: 10,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        onTap: onTap,
        child: Text(label,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white)),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Text(k,
                style: TextStyle(
                    fontSize: 13.5, color: Colors.white.withOpacity(0.6))),
            const Spacer(),
            Text(v, style: const TextStyle(fontSize: 13.5, color: Colors.white)),
          ],
        ),
      );
}
