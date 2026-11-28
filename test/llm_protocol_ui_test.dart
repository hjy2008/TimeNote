import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/animations.dart';
import 'package:tasks_flutter/core/theme/app_theme.dart';
import 'package:tasks_flutter/data/models/llm_channel.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/features/settings/llm_channel_page.dart';

/// 不碰数据库的假仓库：只记录保存结果
class _FakeChannelRepository extends ChannelRepository {
  _FakeChannelRepository({List<LlmChannel> channels = const []})
      : _fake = channels;
  final List<LlmChannel> _fake;
  LlmChannel? saved;

  @override
  List<LlmChannel> get channels => _fake;

  @override
  bool get loaded => true;

  @override
  Future<void> save(LlmChannel c) async {
    saved = c;
  }
}

/// 打开「添加渠道」页；返回后可直接操作
Future<void> _open(WidgetTester tester, ChannelRepository repo,
    {Size size = const Size(440, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              GlassPageRoute(
                  page: LlmChannelPage(repository: repo)),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), '我的网关');
  await tester.enterText(find.byType(TextField).at(1), 'https://api.example.com/v1');
}

Future<void> _save(WidgetTester tester) async {
  final btn = find.text('保存');
  await tester.scrollUntilVisible(btn, 200,
      scrollable: find.byType(Scrollable).first);
  // 窄屏时只滚到「露出一半」，再 ensureVisible 让按钮完全进入屏幕，否则点不中
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('三个兼容协议都能点选，保存时按所选协议落库', (tester) async {
    final repo = _FakeChannelRepository();
    await _open(tester, repo);

    // 默认 OpenAI 选中；依次点另外两个
    await _fill(tester);
    await tester.tap(find.text('Anthropic'));
    await tester.pump(const Duration(milliseconds: 240));
    await _save(tester);
    expect(repo.saved?.protocol, LlmProtocol.anthropic);

    // 再进来选 Responses
    final repo2 = _FakeChannelRepository();
    await _open(tester, repo2);
    await _fill(tester);
    await tester.tap(find.text('Responses'));
    await tester.pump(const Duration(milliseconds: 240));
    await _save(tester);
    expect(repo2.saved?.protocol, LlmProtocol.responses);
  });

  testWidgets('窄屏下三个协议不溢出、第三个也能点到', (tester) async {
    final repo = _FakeChannelRepository();
    await _open(tester, repo, size: const Size(320, 800));

    // 三个协议文字都完整显示（换行到第二行也不裁切）
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('Anthropic'), findsOneWidget);
    expect(find.text('Responses'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _fill(tester);
    await tester.tap(find.text('Responses'));
    await tester.pump(const Duration(milliseconds: 240));
    await _save(tester);
    expect(repo.saved?.protocol, LlmProtocol.responses);
  });

  testWidgets('切换协议时下方提示跟着变', (tester) async {
    final repo = _FakeChannelRepository();
    await _open(tester, repo);
    expect(find.textContaining('/chat/completions'), findsOneWidget);

    await tester.tap(find.text('Anthropic'));
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.textContaining('/messages'), findsOneWidget);

    await tester.tap(find.text('Responses'));
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.textContaining('/responses'), findsOneWidget);
  });
}
