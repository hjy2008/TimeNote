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

  Future<void> load() async {
    final v = await AppDatabase.instance.getSetting('long_press_menu_persist');
    longPressMenuPersist = v != '0';
    final t =
        await AppDatabase.instance.getSetting('theme_mode');
    themeMode =
        (t != null && (t == 'light' || t == 'dark')) ? t : 'system';
    notifyListeners();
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
