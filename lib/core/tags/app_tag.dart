import 'dart:convert';

/// 一条日程标签（2.15.0 起取代原来的「优先级」三档）。
///
/// 标签完全由用户自定义：名称、颜色、图标都可改，图标可以是内置图标
/// （见 `core/theme/tag_icon.dart` 的 [TagIcons]）或用户自己选的图片。
/// 默认三档与旧优先级一一对应：紧急（红）/ 中等（黄）/ 一般（蓝）。
class AppTag {
  /// 稳定 id：默认标签用固定 id，新建标签生成 `tag_<微秒时间戳>`
  final String id;

  /// 显示名称（最长 10 个字，设置页会校验）
  final String name;

  /// 颜色值（0xFFRRGGBB）
  final int color;

  /// 内置图标 key（见 TagIcons.builtin）
  final String icon;

  /// 自定义图片的绝对路径；非空时优先显示图片而不是内置图标
  final String? imagePath;

  const AppTag({
    required this.id,
    required this.name,
    required this.color,
    required this.icon,
    this.imagePath,
  });

  bool get hasImage => imagePath != null && imagePath!.isNotEmpty;

  AppTag copyWith({
    String? name,
    int? color,
    String? icon,
    String? imagePath,
    bool clearImage = false,
  }) =>
      AppTag(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        icon: icon ?? this.icon,
        imagePath: clearImage ? null : (imagePath ?? this.imagePath),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'icon': icon,
        if (hasImage) 'image_path': imagePath,
      };

  factory AppTag.fromJson(Map<String, dynamic> j) => AppTag(
        id: j['id']?.toString() ?? '',
        name: (j['name']?.toString() ?? '').trim(),
        color: _colorOf(j['color']),
        icon: j['icon']?.toString() ?? kDefaultTagIconKey,
        imagePath: (j['image_path']?.toString().isNotEmpty ?? false)
            ? j['image_path'].toString()
            : null,
      );

  /// 颜色兜底：JSON 里可能是数字、字符串或坏值，统一回落默认蓝
  static int _colorOf(Object? value) {
    if (value is num) return value.toInt();
    final text = value?.toString() ?? '';
    return int.tryParse(text) ?? TagCatalog.fallbackColor;
  }
}

/// 标签目录：默认标签、JSON 持久化、旧优先级兼容、增删后的兜底规则。
///
/// 纯数据 / 纯函数，不碰数据库，便于单测。
class TagCatalog {
  TagCatalog._();

  /// 内置默认标签 id（旧版 priority 的映射目标）
  static const String urgentId = 'urgent';
  static const String mediumId = 'medium';
  static const String normalId = 'normal';

  /// 新日程的默认标签 id（旧版「一般」）
  static const String defaultTagId = normalId;

  /// 删除标签时至少保留一个
  static const int maxTags = 30;

  static const int fallbackColor = 0xFF0A84FF;

  static const List<AppTag> defaults = [
    AppTag(id: urgentId, name: '紧急', color: 0xFFFF3B30, icon: 'urgent'),
    AppTag(id: mediumId, name: '中等', color: 0xFFFFB300, icon: 'flag'),
    AppTag(id: normalId, name: '一般', color: 0xFF0A84FF, icon: 'label'),
  ];

  /// 解析持久化 JSON；空 / 损坏 / 空列表时回落默认三档
  static List<AppTag> parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return defaults;
      final tags = <AppTag>[];
      for (final e in decoded) {
        if (e is! Map) continue;
        final tag = AppTag.fromJson(Map<String, dynamic>.from(e));
        if (tag.id.isEmpty || tag.name.isEmpty) continue;
        tags.add(tag);
      }
      return tags.isEmpty ? defaults : tags;
    } catch (_) {
      return defaults;
    }
  }

  static String encode(List<AppTag> tags) =>
      jsonEncode([for (final t in tags) t.toJson()]);

  /// 默认标签 id 兜底：配置的 id 不在列表里（被删 / 数据损坏）时回落第一个
  static String sanitizeDefaultId(List<AppTag> tags, String? id) {
    if (id != null && tags.any((t) => t.id == id)) return id;
    return tags.isEmpty ? defaultTagId : tags.first.id;
  }

  /// 旧版 priority 数值 → 标签 id（0=一般 / 1=中等 / 2=紧急）
  static String legacyTagIdForPriority(Object? value) {
    final i = (value as num?)?.toInt();
    return switch (i) {
      2 => urgentId,
      1 => mediumId,
      _ => normalId,
    };
  }

  /// 标签名是否合法（非空、去空格后不超过 10 个字）
  static bool isValidName(String name) {
    final t = name.trim();
    return t.isNotEmpty && t.runes.length <= 10;
  }
}

/// 纯 Dart 侧的默认图标 key（避免 model 依赖 Flutter，具体 IconData 在
/// `core/theme/tag_icon.dart` 里映射）
const String kDefaultTagIconKey = 'label';
