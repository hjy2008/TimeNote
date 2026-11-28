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

  /// 用户点了「稍后」的版本号：同一版本不再自动弹更新框
  /// （自动检查更新是固定行为：每次启动都查，不受开关控制）
  String? skippedUpdateVersion;

  /// 是否已看过首次启动的「使用指引」（看过后不再自动弹出，
  /// 可随时在 设置 → 关于 → 使用指引 里重看）
  bool onboardingDone = false;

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
    notifyListeners();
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
