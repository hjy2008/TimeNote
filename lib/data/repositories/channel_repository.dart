import 'package:flutter/foundation.dart';

import '../local/app_database.dart';
import '../models/llm_channel.dart';

/// LLM 渠道仓库：管理自定义渠道列表与当前激活渠道
class ChannelRepository extends ChangeNotifier {
  final AppDatabase _db;
  List<LlmChannel> _channels = const [];
  String? _activeId;

  /// 是否已经从数据库读过一次渠道列表（首屏判断「未配置」时用，避免闪条）
  bool _loaded = false;

  bool get loaded => _loaded;

  ChannelRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  List<LlmChannel> get channels => _channels;

  LlmChannel? get active {
    if (_channels.isEmpty) return null;
    return _channels.firstWhere((c) => c.id == _activeId,
        orElse: () => _channels.first);
  }

  Future<void> load() async {
    _channels = await _db.allChannels();
    _activeId ??= _channels.isNotEmpty ? _channels.first.id : null;
    _loaded = true;
    notifyListeners();
  }

  Future<void> save(LlmChannel c) async {
    await _db.upsertChannel(c);
    _activeId ??= c.id;
    await load();
  }

  Future<void> remove(String id) async {
    await _db.deleteChannel(id);
    if (_activeId == id) _activeId = null;
    await load();
  }

  void setActive(String id) {
    _activeId = id;
    notifyListeners();
  }
}
