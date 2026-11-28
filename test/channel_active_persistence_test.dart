import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/models/llm_channel.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';

/// 不碰 SQLite 的存储：模拟 settings 表里的「当前渠道 id」
class _FakeStore {
  final List<LlmChannel> channels = [];
  String? activeId;
}

class _FakeChannelRepository extends ChannelRepository {
  final _FakeStore store;
  _FakeChannelRepository(this.store);

  @override
  Future<List<LlmChannel>> readChannels() async => List.of(store.channels);

  @override
  Future<void> writeChannel(LlmChannel c) async {
    store.channels.removeWhere((e) => e.id == c.id);
    store.channels.add(c);
  }

  @override
  Future<void> eraseChannel(String id) async {
    store.channels.removeWhere((e) => e.id == id);
  }

  @override
  Future<String?> readActiveChannelId() async => store.activeId;

  @override
  Future<void> writeActiveChannelId(String id) async {
    store.activeId = id;
  }
}

LlmChannel _ch(String id, {String name = ''}) => LlmChannel(
      id: id,
      name: name.isEmpty ? id : name,
      protocol: LlmProtocol.openai,
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'sk-$id',
      models: const ['m1'],
      selectedModel: 'm1',
    );

/// 等 unawaited 的持久化微任务跑完
Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('首次启动默认第一个渠道，并把它写进设置', () async {
    final store = _FakeStore()..channels.addAll([_ch('c1'), _ch('c2')]);
    final repo = _FakeChannelRepository(store);
    await repo.load();
    await _flush();
    expect(repo.active?.id, 'c1');
    expect(store.activeId, 'c1');
  });

  test('切换渠道后重启，仍是切换后的那个（不是列表第一个）', () async {
    final store = _FakeStore()..channels.addAll([_ch('c1'), _ch('c2')]);
    final repo = _FakeChannelRepository(store);
    await repo.load();
    await _flush();
    expect(repo.active?.id, 'c1');

    repo.setActive('c2');
    expect(repo.active?.id, 'c2');
    await _flush();
    expect(store.activeId, 'c2');

    // 模拟重启：新的仓库实例读同一个存储
    final restarted = _FakeChannelRepository(store);
    await restarted.load();
    await _flush();
    expect(restarted.active?.id, 'c2');
    expect(store.activeId, 'c2');
  });

  test('当前渠道被删除后回落到第一个并写回设置', () async {
    final store = _FakeStore()..channels.addAll([_ch('c1'), _ch('c2')]);
    final repo = _FakeChannelRepository(store);
    await repo.load();
    repo.setActive('c2');
    await _flush();
    expect(store.activeId, 'c2');

    await repo.remove('c2');
    await _flush();
    expect(repo.active?.id, 'c1');
    expect(store.activeId, 'c1');
  });

  test('切到不存在的渠道不生效', () async {
    final store = _FakeStore()..channels.addAll([_ch('c1')]);
    final repo = _FakeChannelRepository(store);
    await repo.load();
    await _flush();
    repo.setActive('nope');
    expect(repo.active?.id, 'c1');
  });

  test('保存的 active id 指向已删除渠道时回落第一个', () async {
    final store = _FakeStore()
      ..channels.addAll([_ch('c1'), _ch('c2')])
      ..activeId = 'ghost';
    final repo = _FakeChannelRepository(store);
    await repo.load();
    await _flush();
    expect(repo.active?.id, 'c1');
    expect(store.activeId, 'c1');
  });
}
