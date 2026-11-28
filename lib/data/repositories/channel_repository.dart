import 'dart:async';

import 'package:flutter/foundation.dart';

import '../local/app_database.dart';
import '../models/llm_channel.dart';

/// LLM 渠道仓库：管理自定义渠道列表与当前激活渠道。
///
/// 「当前渠道」持久化在 SQLite settings 表（[activeChannelKey]）：
/// 重启 App 后恢复用户上次选中的渠道，而不是回落成列表第一个。
class ChannelRepository extends ChangeNotifier {
  final AppDatabase _db;
  List<LlmChannel> _channels = const [];
  String? _activeId;

  /// 是否已经从数据库读过一次渠道列表（首屏判断「未配置」时用，避免闪条）
  bool _loaded = false;

  /// settings 表里存「当前渠道 id」的键
  static const String activeChannelKey = 'active_channel_id';

  ChannelRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  /// 是否已经从数据库读过一次渠道列表（首屏判断「未配置」时用，避免闪条）
  bool get loaded => _loaded;

  List<LlmChannel> get channels => _channels;

  LlmChannel? get active {
    if (_channels.isEmpty) return null;
    final id = _activeId;
    if (id != null) {
      for (final c in _channels) {
        if (c.id == id) return c;
      }
    }
    // 还没加载过 / id 失效时兜底第一个，界面不会出现「渠道没选中」
    return _channels.first;
  }

  // ── 持久化读写（独立成方法，测试里覆盖即可，不碰 SQLite） ──
  @protected
  Future<List<LlmChannel>> readChannels() => _db.allChannels();

  @protected
  Future<void> writeChannel(LlmChannel c) => _db.upsertChannel(c);

  @protected
  Future<void> eraseChannel(String id) => _db.deleteChannel(id);

  @protected
  Future<String?> readActiveChannelId() async {
    try {
      return await _db.getSetting(activeChannelKey);
    } catch (_) {
      return null;
    }
  }

  @protected
  Future<void> writeActiveChannelId(String id) async {
    try {
      await _db.setSetting(activeChannelKey, id);
    } catch (_) {
      // 写失败不影响本次会话内的切换，下次启动会回落第一个
    }
  }

  Future<void> load() async {
    _channels = await readChannels();
    // 冷启动时内存里还没有：从数据库恢复上次选中的渠道
    _activeId ??= await readActiveChannelId();
    // 渠道被删除 / 数据损坏：回落到第一个渠道
    if (_activeId == null || !_channels.any((c) => c.id == _activeId)) {
      _activeId = _channels.isNotEmpty ? _channels.first.id : null;
    }
    _loaded = true;
    notifyListeners();
    // 修正后的结果写回，保证下次启动一致（新增第一个 / 删除当前渠道后）
    final id = _activeId;
    if (id != null) unawaited(writeActiveChannelId(id));
  }

  Future<void> save(LlmChannel c) async {
    await writeChannel(c);
    await load();
  }

  Future<void> remove(String id) async {
    await eraseChannel(id);
    if (_activeId == id) _activeId = null;
    await load();
  }

  /// 切换当前渠道：立即生效并持久化，重启后仍是这个
  void setActive(String id) {
    if (!_channels.any((c) => c.id == id)) return;
    if (_activeId == id) return;
    _activeId = id;
    notifyListeners();
    unawaited(writeActiveChannelId(id));
  }
}
