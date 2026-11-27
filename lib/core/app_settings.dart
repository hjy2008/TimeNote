import 'package:flutter/foundation.dart';

import '../data/local/app_database.dart';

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

  /// 启动时自动检查 GitHub 新版本（默认开）
  bool autoUpdateCheck = true;

  /// 用户点了「稍后」的版本号：同一版本不再自动弹更新框
  String? skippedUpdateVersion;

  Future<void> load() async {
    final v = await AppDatabase.instance.getSetting('long_press_menu_persist');
    longPressMenuPersist = v != '0';
    final t =
        await AppDatabase.instance.getSetting('theme_mode');
    themeMode =
        (t != null && (t == 'light' || t == 'dark')) ? t : 'system';
    final s = await AppDatabase.instance.getSetting('swipe_swap');
    swipeSwap = s == '1';
    final a = await AppDatabase.instance.getSetting('auto_update_check');
    autoUpdateCheck = a != '0';
    final skip = await AppDatabase.instance.getSetting('skip_update_version');
    skippedUpdateVersion = (skip == null || skip.isEmpty) ? null : skip;
    notifyListeners();
  }

  Future<void> setAutoUpdateCheck(bool value) async {
    if (autoUpdateCheck == value) return;
    autoUpdateCheck = value;
    notifyListeners();
    await AppDatabase.instance
        .setSetting('auto_update_check', value ? '1' : '0');
  }

  Future<void> setSkippedUpdateVersion(String? version) async {
    if (skippedUpdateVersion == version) return;
    skippedUpdateVersion = version;
    notifyListeners();
    await AppDatabase.instance
        .setSetting('skip_update_version', version ?? '');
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
}
