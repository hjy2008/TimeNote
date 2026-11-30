import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/home/home_page.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/data/repositories/schedule_repository.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';

/// 假仓库：只维护内存列表，不碰 SQLite（widget 测试无需 path_provider）
class FakeScheduleRepository extends ScheduleRepository {
  FakeScheduleRepository(List<ScheduleItem> items, {List<ScheduleItem>? trashed})
      : _list = items,
        _trashed = trashed ?? [];

  List<ScheduleItem> _list;
  List<ScheduleItem> _trashed;

  @override
  List<ScheduleItem> get items => _list;

  @override
  List<ScheduleItem> get trashed => _trashed;

  @override
  Future<void> load() async {}

  @override
  Future<void> loadTrash() async {
    notifyListeners();
  }

  @override
  Future<void> restore(String id) async {
    final back = _trashed.where((e) => e.id == id).toList();
    _trashed = _trashed.where((e) => e.id != id).toList();
    _list = [...back, ..._list];
    notifyListeners();
  }

  @override
  Future<void> purge(String id) async {
    _trashed = _trashed.where((e) => e.id != id).toList();
    notifyListeners();
  }

  @override
  Future<void> purgeAll() async {
    _trashed = [];
    notifyListeners();
  }

  @override
  Future<void> add(ScheduleItem item) async {
    _list = [..._list, item];
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    final gone = _list.where((e) => e.id == id).toList();
    _list = _list.where((e) => e.id != id).toList();
    _trashed = [...gone, ..._trashed];
    notifyListeners();
  }

  @override
  Future<void> setCompleted(String id, bool completed) async {
    _list = _list
        .map((e) => e.id == id ? e.copyWith(completed: completed) : e)
        .toList();
    notifyListeners();
  }

  @override
  Future<void> setTag(String id, String tagId) async {
    _list = _list
        .map((e) => e.id == id ? e.copyWith(tagId: tagId) : e)
        .toList();
    notifyListeners();
  }

  @override
  Future<void> reassignTag(String fromTagId, String toTagId) async {
    _list = _list
        .map((e) => e.tagId == fromTagId ? e.copyWith(tagId: toTagId) : e)
        .toList();
    notifyListeners();
  }

  @override
  Future<void> updateDetail(
    String id, {
    required String title,
    required DateTime? startTime,
    required DateTime? endTime,
    required String? location,
  }) async {
    _list = _list
        .map((e) => e.id == id
            ? e.withDetails(
                title: title,
                startTime: startTime,
                endTime: endTime,
                location: location,
              )
            : e)
        .toList();
    notifyListeners();
  }
}

ScheduleItem makeItem(
  String id, {
  DateTime? start,
  DateTime? created,
  bool completed = false,
  String tagId = TagCatalog.normalId,
}) {
  return ScheduleItem(
    id: id,
    title: id,
    startTime: start ?? DateTime.now(),
    sourceApp: '微信',
    rawText: id,
    confidence: 1,
    createdAt: created ?? DateTime.now(),
    completed: completed,
    tagId: tagId,
  );
}

/// 测试窗口放大，保证列表里的卡片都被构建出来
Future<void> pumpHome(WidgetTester tester, ScheduleRepository repo) async {
  tester.view.physicalSize = const Size(440, 1700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: HomePage(repository: repo, channelRepository: ChannelRepository()),
  ));
  await tester.pumpAndSettle();
}

/// 当前树里的卡片顺序（置顶卡片在最前）
List<String> cardIds(WidgetTester tester) => tester
    .widgetList<ScheduleCard>(find.byType(ScheduleCard))
    .map((c) => c.item.id)
    .toList();
