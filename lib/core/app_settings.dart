import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/local/app_database.dart';
import 'tags/app_tag.dart';

/// 应用设置（SQLite 持久化）
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final instance = AppSettings._();

  /// 长按菜单行为：
  ///   true  = 松手后菜单保留，点击菜单项触发（默认）
  ///   false = 松手时按当前高亮项结算，菜单随即消失
  bool longPressMenuPersist = true;

  /// 主题模式：'system' = 跟随系统（默认），'light' = 浅色，'dark' = 深色
  String themeMode = 'system';

  /// 滑动方向是否对调：
  ///   false（默认）= 右滑标记完成、左滑删除
  ///   true          = 左滑标记完成、右滑删除
  bool swipeSwap = false;

  /// 用户点了「稍后」的版本号：同一版本不再自动弹更新框
  /// （自动检查更新是固定行为：每次启动都查，不受开关控制）
  String? skippedUpdateVersion;

  /// 是否已看过首次启动的「使用指引」（看过后不再自动弹出，
  /// 可随时在 设置 → 关于 → 使用指引 里重看）
  bool onboardingDone = false;

  /// 是否已同意「隐私政策」：首次启动先展示隐私政策，同意后才进 App；
  /// 可随时在 设置 → 关于 → 隐私政策 里重看
  bool privacyAccepted = false;

  /// 日程标签（默认：紧急 / 中等 / 一般），设置 →「标签」可增删改
  List<AppTag> tags = TagCatalog.defaults;

  /// 默认标签 id：新识别的日程、标签被删除后的日程都用它
  String defaultTagId = TagCatalog.defaultTagId;

  /// 默认筛选：'all' = 全部（默认），'undone' = 未完成，'done' = 已完成。
  /// 日程页进入时选中它，并把这一项排在最前面。
  String defaultFilter = 'all';

  /// 合法的默认筛选值（脏数据回落全部）
  static const List<String> filterOptions = ['all', 'undone', 'done'];

  static String sanitizeFilter(String? value) =>
      (value != null && filterOptions.contains(value)) ? value : 'all';

  Future<void> load() async {
    final v = await AppDatabase.instance.getSetting('long_press_menu_persist');
    longPressMenuPersist = v != '0';
    final t =
        await AppDatabase.instance.getSetting('theme_mode');
    themeMode =
        (t != null && (t == 'light' || t == 'dark')) ? t : 'system';
    final s = await AppDatabase.instance.getSetting('swipe_swap');
    swipeSwap = s == '1';
    final skip = await AppDatabase.instance.getSetting('skip_update_version');
    skippedUpdateVersion = (skip == null || skip.isEmpty) ? null : skip;
    final onboarded =
        await AppDatabase.instance.getSetting('onboarding_done');
    onboardingDone = onboarded == '1';
    final privacy =
        await AppDatabase.instance.getSetting('privacy_accepted');
    privacyAccepted = privacy == '1';
    // 标签：解析失败 / 首次启动都用默认三档；默认标签被删时回落到第一个
    final rawTags = await AppDatabase.instance.getSetting('tags_json');
    tags = TagCatalog.parse(rawTags);
    final defTag = await AppDatabase.instance.getSetting('default_tag_id');
    defaultTagId = TagCatalog.sanitizeDefaultId(tags, defTag);
    final defFilter =
        await AppDatabase.instance.getSetting('default_filter');
    defaultFilter = sanitizeFilter(defFilter);
    notifyListeners();
  }

  /// 按 id 找标签；找不到（被删除 / 数据损坏）返回 null
  AppTag? tagById(String id) {
    for (final t in tags) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// 兜底标签：默认标签 → 第一个标签
  AppTag get fallbackTag =>
      tagById(defaultTagId) ??
      (tags.isNotEmpty ? tags.first : TagCatalog.defaults.last);

  /// 渲染用：未知 / 已删除标签回落到兜底标签，界面不会出现空图标
  AppTag tagFor(String id) => tagById(id) ?? fallbackTag;

  AppTag? get defaultTag => tagById(defaultTagId);

  Future<void> addTag(AppTag tag) async {
    if (tags.length >= TagCatalog.maxTags) return;
    if (tags.any((t) => t.id == tag.id)) return;
    tags = [...tags, tag];
    notifyListeners();
    unawaited(_save('tags_json', TagCatalog.encode(tags)));
  }

  Future<void> updateTag(AppTag tag) async {
    final i = tags.indexWhere((t) => t.id == tag.id);
    if (i < 0) return;
    final list = [...tags];
    list[i] = tag;
    tags = list;
    notifyListeners();
    unawaited(_save('tags_json', TagCatalog.encode(tags)));
  }

  /// 调整标签顺序（设置 →「标签」长按拖拽）。
  ///
  /// [newIndex] 是 ReorderableListView 的语义：先取走旧项、再插到该位置上，
  /// 因此往后拖时目标位置要减一。日程页的标签过滤、长按菜单、详情页标签
  /// 都直接遍历 [tags]，改完顺序这三处自动一致。
  Future<void> reorderTags(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= tags.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    if (target < 0) target = 0;
    if (target >= tags.length) target = tags.length - 1;
    if (target == oldIndex) return;
    final list = [...tags];
    final moved = list.removeAt(oldIndex);
    list.insert(target, moved);
    tags = list;
    notifyListeners();
    unawaited(_save('tags_json', TagCatalog.encode(tags)));
  }

  Future<void> setDefaultFilter(String value) async {
    final filter = sanitizeFilter(value);
    if (defaultFilter == filter) return;
    defaultFilter = filter;
    notifyListeners();
    unawaited(_save('default_filter', filter));
  }

  Future<void> setDefaultTag(String id) async {
    if (tagById(id) == null || defaultTagId == id) return;
    defaultTagId = id;
    notifyListeners();
    unawaited(_save('default_tag_id', id));
  }

  /// 删除标签（至少保留一个）。返回被删的标签：调用方可据此清理图片文件、
  /// 把该标签下的日程改到默认标签。
  Future<AppTag?> removeTag(String id) async {
    if (tags.length <= 1) return null;
    final removed = tagById(id);
    if (removed == null) return null;
    tags = tags.where((t) => t.id != id).toList();
    if (defaultTagId == id) defaultTagId = tags.first.id;
    notifyListeners();
    unawaited(_save('tags_json', TagCatalog.encode(tags)));
    unawaited(_save('default_tag_id', defaultTagId));
    return removed;
  }

  /// 设置持久化：后台写、不阻塞调用链（测试环境没有 sqflite，失败也不影响内存状态）
  Future<void> _save(String key, String value) async {
    try {
      await AppDatabase.instance.setSetting(key, value);
    } catch (_) {
      // 忽略：内存状态已更新，真机上正常写库
    }
  }

  Future<void> setSkippedUpdateVersion(String? version) async {
    if (skippedUpdateVersion == version) return;
    skippedUpdateVersion = version;
    notifyListeners();
    await AppDatabase.instance
        .setSetting('skip_update_version', version ?? '');
  }

  /// 记录「已看过使用指引」；传 false 可让下次启动重新展示
  Future<void> setOnboardingDone(bool value) async {
    if (onboardingDone == value) return;
    onboardingDone = value;
    notifyListeners();
    await AppDatabase.instance
        .setSetting('onboarding_done', value ? '1' : '0');
  }

  /// 同意隐私政策：记录到本地并立即进入 App（之后启动不再弹）
  Future<void> acceptPrivacy() async {
    if (privacyAccepted) return;
    privacyAccepted = true;
    notifyListeners();
    unawaited(_save('privacy_accepted', '1'));
  }

  Future<void> setSwipeSwap(bool value) async {
    if (swipeSwap == value) return;
    swipeSwap = value;
    notifyListeners();
    await AppDatabase.instance.setSetting('swipe_swap', value ? '1' : '0');
  }

  Future<void> setThemeMode(String value) async {
    if (themeMode == value) return;
    themeMode = value;
    notifyListeners();
    await AppDatabase.instance.setSetting('theme_mode', value);
  }

  Future<void> setLongPressMenuPersist(bool value) async {
    if (longPressMenuPersist == value) return;
    longPressMenuPersist = value;
    notifyListeners();
    await AppDatabase.instance.setSetting(
        'long_press_menu_persist', value ? '1' : '0');
  }

  /// 测试用：恢复默认值（全局单例状态不跨用例泄漏）
  @visibleForTesting
  void resetForTest() {
    longPressMenuPersist = true;
    themeMode = 'system';
    swipeSwap = false;
    skippedUpdateVersion = null;
    onboardingDone = false;
    privacyAccepted = false;
    tags = TagCatalog.defaults;
    defaultTagId = TagCatalog.defaultTagId;
    defaultFilter = 'all';
    notifyListeners();
  }
}
