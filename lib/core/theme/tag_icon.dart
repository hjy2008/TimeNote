import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tags/app_tag.dart';

/// 标签内置图标目录（key 存在标签数据里，升级后仍能对应）。
class TagIcons {
  TagIcons._();

  static const String defaultKey = kDefaultTagIconKey;

  /// 图标 grid 的展示顺序（key → IconData）
  static const List<String> builtinOrder = [
    'urgent',
    'flag',
    'label',
    'star',
    'favorite',
    'bolt',
    'event',
    'home',
    'school',
    'work',
    'shopping',
    'flight',
    'food',
    'call',
    'fitness',
    'money',
    'gift',
    'pets',
    'book',
    'music',
    'travel',
    'medicine',
    'coffee',
    'car',
    'clothes',
    'computer',
    'camera',
    'idea',
    'movie',
    'game',
    'run',
    'cake',
  ];

  static const Map<String, IconData> builtin = {
    'urgent': Icons.priority_high_rounded,
    'flag': Icons.flag_rounded,
    'label': Icons.label_rounded,
    'star': Icons.star_rounded,
    'favorite': Icons.favorite_rounded,
    'bolt': Icons.bolt_rounded,
    'event': Icons.event_rounded,
    'home': Icons.home_rounded,
    'school': Icons.school_rounded,
    'work': Icons.work_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'flight': Icons.flight_takeoff_rounded,
    'food': Icons.restaurant_rounded,
    'call': Icons.call_rounded,
    'fitness': Icons.fitness_center_rounded,
    'money': Icons.savings_rounded,
    'gift': Icons.card_giftcard_rounded,
    'pets': Icons.pets_rounded,
    'book': Icons.menu_book_rounded,
    'music': Icons.music_note_rounded,
    'travel': Icons.beach_access_rounded,
    'medicine': Icons.medication_rounded,
    'coffee': Icons.local_cafe_rounded,
    'car': Icons.directions_car_rounded,
    'clothes': Icons.checkroom_rounded,
    'computer': Icons.computer_rounded,
    'camera': Icons.photo_camera_rounded,
    'idea': Icons.lightbulb_outline_rounded,
    'movie': Icons.movie_rounded,
    'game': Icons.videogame_asset_rounded,
    'run': Icons.directions_run_rounded,
    'cake': Icons.cake_rounded,
  };

  /// 未知 key（旧版本 / 数据损坏）回落成标签图标
  static IconData dataOf(String? key) =>
      builtin[key] ?? Icons.label_rounded;

  /// 标签颜色候选（设置页色板）
  static const List<int> colorPresets = [
    0xFFFF3B30, // 红
    0xFFFF9500, // 橙
    0xFFFFB300, // 黄
    0xFF34C759, // 绿
    0xFF00C2A8, // 青
    0xFF32ADE6, // 天蓝
    0xFF0A84FF, // 蓝
    0xFF6E5BFF, // 靛
    0xFFBF5AF2, // 紫
    0xFFFF2D55, // 玫红
    0xFF8E8E93, // 灰
    0xFF5C6370, // 深灰
  ];
}

/// 按标签渲染图标：有自定义图片优先显示图片，否则显示内置图标（用标签颜色）。
///
/// 列表卡片、过滤器、详情页、设置页都复用这一个组件，保证四处视觉一致。
class TagIcon extends StatelessWidget {
  final AppTag? tag;
  final double size;

  /// 覆盖颜色（自定义图片不受影响）；不传则用标签自身颜色
  final Color? color;

  const TagIcon({super.key, this.tag, this.size = 20, this.color});

  @override
  Widget build(BuildContext context) {
    final path = tag?.imagePath;
    if (path != null && path.isNotEmpty) {
      final px = (size * 3).round();
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: px,
          // 图片被删 / 解码失败：退回内置图标，列表不会崩
          errorBuilder: (_, __, ___) => _builtinIcon(),
        ),
      );
    }
    return _builtinIcon();
  }

  Widget _builtinIcon() => Icon(
        TagIcons.dataOf(tag?.icon),
        size: size,
        color: color ?? Color(tag?.color ?? TagCatalog.fallbackColor),
      );
}

/// 从系统相册选一张图片当标签图标（原生侧拷到 App 私有目录后返回绝对路径）。
///
/// 失败 / 取消 / 非 Android 环境返回 null，调用方保持原图标不变即可。
class TagIconPicker {
  TagIconPicker._();

  static const MethodChannel _channel =
      MethodChannel('tasks_flutter/tag_icon_methods');

  static Future<String?> pickImage() async {
    try {
      return await _channel.invokeMethod<String>('pickTagIcon');
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
