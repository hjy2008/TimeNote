import 'package:flutter/material.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/models/llm_channel.dart';
import '../../data/repositories/channel_repository.dart';
import '../../services/llm/llm_client.dart';
import 'llm_channel_page.dart';

/// 大模型渠道列表
class LlmChannelsPage extends StatelessWidget {
  final ChannelRepository repository;
  const LlmChannelsPage({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: repository,
            builder: (context, _) {
              final channels = repository.channels;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Row(
                      children: [
                        LiquidGlass(
                          radius: 18,
                          blur: 14,
                          padding: const EdgeInsets.all(9),
                          onTap: () => Navigator.of(context).pop(),
                          child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 16,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 14),
                        const Text('大模型渠道',
                            style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                        const Spacer(),
                        LiquidGlass(
                          radius: 18,
                          blur: 14,
                          padding: const EdgeInsets.all(9),
                          onTap: () => _openEdit(context, null),
                          child: const Icon(Icons.add_rounded,
                              size: 20, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: channels.isEmpty
                        ? _empty(context)
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                            itemCount: channels.length,
                            itemBuilder: (context, i) =>
                                _channelTile(context, channels[i]),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _openEdit(BuildContext context, LlmChannel? existing) {
    Navigator.of(context).push(GlassPageRoute(
      page: LlmChannelPage(repository: repository, existing: existing),
    ));
  }

  Widget _channelTile(BuildContext context, LlmChannel c) => _ChannelTile(
        repository: repository,
        channel: c,
        onEdit: () => _openEdit(context, c),
      );

  Widget _empty(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: LiquidGlass(
            radius: 26,
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.hub_rounded, size: 38, color: Colors.white70),
                const SizedBox(height: 14),
                const Text('还没有渠道',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                const SizedBox(height: 8),
                Text('添加一个大模型渠道（OpenAI / Anthropic / Responses），判定为日程时会用它提取信息。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Colors.white.withOpacity(0.65))),
                const SizedBox(height: 16),
                LiquidGlass(
                  radius: 14,
                  tint: 0.3,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  onTap: () => _openEdit(context, null),
                  child: const Text('添加渠道',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 单个渠道卡片：测试按钮自带加载 / 成功 / 失败状态
enum _TestState { idle, loading, success, failure }

class _ChannelTile extends StatefulWidget {
  final ChannelRepository repository;
  final LlmChannel channel;
  final VoidCallback onEdit;

  const _ChannelTile({
    required this.repository,
    required this.channel,
    required this.onEdit,
  });

  @override
  State<_ChannelTile> createState() => _ChannelTileState();
}

class _ChannelTileState extends State<_ChannelTile> {
  _TestState _test = _TestState.idle;

  /// 对单个渠道发送「你好」测试；按钮内联展示进度与结果
  Future<void> _runTest() async {
    if (_test == _TestState.loading) return;
    setState(() => _test = _TestState.loading);
    try {
      await LlmClient(widget.channel).complete(
        system: '请简短回复。',
        user: '你好',
      );
      if (!mounted) return;
      setState(() => _test = _TestState.success);
    } catch (_) {
      if (!mounted) return;
      setState(() => _test = _TestState.failure);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted && _test != _TestState.loading) {
      setState(() => _test = _TestState.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final active = widget.repository.active?.id == c.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LiquidGlass(
        radius: 22,
        padding: const EdgeInsets.all(18),
        onTap: widget.onEdit,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(c.name.isEmpty ? '未命名渠道' : c.name,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(c.protocol.label,
                      style: const TextStyle(
                          fontSize: 10.5, color: Colors.white70)),
                ),
                const Spacer(),
                if (active)
                  const Icon(Icons.check_circle_rounded,
                      size: 18, color: Color(0xFF00C2A8)),
              ],
            ),
            const SizedBox(height: 6),
            Text(c.baseUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5, color: Colors.white.withOpacity(0.6))),
            const SizedBox(height: 4),
            Text('模型：${c.selectedModel ?? (c.models.isNotEmpty ? c.models.first : "未选择")}',
                style: TextStyle(
                    fontSize: 12.5, color: Colors.white.withOpacity(0.6))),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!active)
                  _pill('设为当前', () => widget.repository.setActive(c.id)),
                const Spacer(),
                _testButton(),
                const SizedBox(width: 8),
                _pill('删除', () async {
                  await widget.repository.remove(c.id);
                }, danger: true),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(String label, VoidCallback onTap, {bool danger = false}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: danger
                ? const Color(0xFFFF6B6B).withOpacity(0.18)
                : Colors.white.withOpacity(0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: danger
                    ? const Color(0xFFFF6B6B).withOpacity(0.5)
                    : Colors.white.withOpacity(0.15)),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12.5,
                  color: danger ? const Color(0xFFFF9B9B) : Colors.white)),
        ),
      );

  Widget _testButton() {
    return GestureDetector(
      onTap: _runTest,
      child: Container(
        width: 72,
        height: 34,
        decoration: BoxDecoration(
          color: _test == _TestState.success
              ? const Color(0xFF00C2A8).withOpacity(0.16)
              : _test == _TestState.failure
                  ? const Color(0xFFFF6B6B).withOpacity(0.16)
                  : Colors.white.withOpacity(0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: _test == _TestState.success
                  ? const Color(0xFF00C2A8).withOpacity(0.5)
                  : _test == _TestState.failure
                      ? const Color(0xFFFF6B6B).withOpacity(0.5)
                      : Colors.white.withOpacity(0.15)),
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: switch (_test) {
              _TestState.idle => const Text('测试',
                  key: ValueKey('idle'),
                  style: TextStyle(fontSize: 12.5, color: Colors.white)),
              _TestState.loading => const SizedBox(
                  key: ValueKey('loading'),
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white70)),
              _TestState.success => const Icon(Icons.check_circle_rounded,
                  key: ValueKey('success'),
                  size: 18,
                  color: Color(0xFF00C2A8)),
              _TestState.failure => const Icon(Icons.cancel_rounded,
                  key: ValueKey('failure'),
                  size: 18,
                  color: Color(0xFFFF6B6B)),
            },
          ),
        ),
      ),
    );
  }
}
