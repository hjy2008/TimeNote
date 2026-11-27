import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/app_theme.dart';
import 'package:tasks_flutter/data/models/llm_channel.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/features/home/widgets/llm_channel_status_chip.dart';
import 'package:tasks_flutter/features/settings/llm_channel_page.dart';

/// 不碰数据库的假仓库：直接给出渠道列表与「已加载」状态
class _FakeChannelRepository extends ChannelRepository {
  final List<LlmChannel> _fake;

  _FakeChannelRepository(this._fake);

  @override
  List<LlmChannel> get channels => _fake;

  @override
  bool get loaded => true;
}

LlmChannel _channel({String baseUrl = 'https://api.example.com', String apiKey = 'sk-1'}) =>
    LlmChannel(
      id: 'c1',
      name: '测试渠道',
      protocol: LlmProtocol.openai,
      baseUrl: baseUrl,
      apiKey: apiKey,
      models: const ['m1'],
      selectedModel: 'm1',
    );

Future<void> _pump(WidgetTester tester, ChannelRepository repo) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: LlmChannelStatusChip(repository: repo)),
  ));
}

void main() {
  const chipKey = ValueKey('llm-channel-status-chip');

  testWidgets('没有任何渠道：显示「大模型未配置」状态条', (tester) async {
    await _pump(tester, _FakeChannelRepository([]));
    expect(find.byKey(chipKey), findsOneWidget);
    expect(find.text('大模型未配置，点按添加渠道'), findsOneWidget);
  });

  testWidgets('渠道缺少 Key：仍算未配置', (tester) async {
    await _pump(tester, _FakeChannelRepository([_channel(apiKey: '')]));
    expect(find.byKey(chipKey), findsOneWidget);
  });

  testWidgets('渠道正常：不显示状态条', (tester) async {
    await _pump(
        tester, _FakeChannelRepository([_channel(), _channel(apiKey: '')]));
    expect(find.byKey(chipKey), findsNothing);
  });

  testWidgets('点按进入「添加渠道」页', (tester) async {
    await _pump(tester, _FakeChannelRepository([]));
    await tester.tap(find.byKey(chipKey));
    await tester.pumpAndSettle();
    expect(find.byType(LlmChannelPage), findsOneWidget);
    expect(find.text('添加渠道'), findsOneWidget);
  });
}
