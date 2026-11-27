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

  Future<void> load() async {
    final v = await AppDatabase.instance.getSetting('long_press_menu_persist');
    longPressMenuPersist = v != '0';
    notifyListeners();
  }

  Future<void> setLongPressMenuPersist(bool value) async {
    if (longPressMenuPersist == value) return;
    longPressMenuPersist = value;
    notifyListeners();
    await AppDatabase.instance.setSetting(
        'long_press_menu_persist', value ? '1' : '0');
  }
}
