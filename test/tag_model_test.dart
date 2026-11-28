import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';

/// 标签数据层纯函数：默认值、JSON 持久化、默认标签兜底、旧优先级兼容。
void main() {
  group('默认标签', () {
    test('默认三档：紧急（红）/ 中等（黄）/ 一般（蓝）', () {
      expect(TagCatalog.defaults.map((e) => e.name), ['紧急', '中等', '一般']);
      expect(TagCatalog.defaults.map((e) => e.color),
          [0xFFFF3B30, 0xFFFFB300, 0xFF0A84FF]);
      expect(TagCatalog.defaults.map((e) => e.id),
          [TagCatalog.urgentId, TagCatalog.mediumId, TagCatalog.normalId]);
      expect(TagCatalog.defaultTagId, TagCatalog.normalId);
    });

    test('默认标签都带内置图标 key（不是图片）', () {
      for (final tag in TagCatalog.defaults) {
        expect(tag.icon, isNotEmpty);
        expect(tag.hasImage, isFalse);
      }
    });
  });

  group('JSON 持久化', () {
    test('encode → parse 往返不丢字段（含自定义图片路径）', () {
      final tags = [
        const AppTag(
          id: 'tag-1',
          name: '工作',
          color: 0xFF34C759,
          icon: 'work',
        ),
        const AppTag(
          id: 'tag-2',
          name: '生日',
          color: 0xFFFF2D55,
          icon: 'cake',
          imagePath: '/data/user/0/app/files/tag_icons/tag_1.png',
        ),
      ];
      final back = TagCatalog.parse(TagCatalog.encode(tags));
      expect(back.length, 2);
      expect(back[0].id, 'tag-1');
      expect(back[0].name, '工作');
      expect(back[0].color, 0xFF34C759);
      expect(back[0].icon, 'work');
      expect(back[0].hasImage, isFalse);
      expect(back[1].imagePath, '/data/user/0/app/files/tag_icons/tag_1.png');
    });

    test('空 / 损坏 / 空列表都回落默认三档', () {
      expect(TagCatalog.parse(null).length, 3);
      expect(TagCatalog.parse('').length, 3);
      expect(TagCatalog.parse('不是 JSON').length, 3);
      expect(TagCatalog.parse('[]').length, 3);
      expect(TagCatalog.parse('[{"id":"","name":""}]').length, 3);
    });

    test('坏字段（缺颜色 / 缺图标 / 缺名字）逐条跳过或兜底', () {
      final tags = TagCatalog.parse(
          '[{"id":"a","name":"甲","color":"x"},{"id":"b"},{"id":"c","name":"丙"}]');
      expect(tags.map((e) => e.id), ['a', 'c']);
      expect(tags[0].color, TagCatalog.fallbackColor);
      expect(tags[0].icon, kDefaultTagIconKey);
    });
  });

  group('默认标签兜底与旧数据兼容', () {
    test('配置的默认标签被删 → 回落第一个标签', () {
      final tags = [
        const AppTag(id: 'a', name: '甲', color: 0xFF000000, icon: 'label'),
        const AppTag(id: 'b', name: '乙', color: 0xFF000000, icon: 'label'),
      ];
      expect(TagCatalog.sanitizeDefaultId(tags, 'gone'), 'a');
      expect(TagCatalog.sanitizeDefaultId(tags, 'b'), 'b');
      expect(TagCatalog.sanitizeDefaultId(tags, null), 'a');
    });

    test('2.14 及更早的 priority 数值映射到默认标签 id', () {
      expect(TagCatalog.legacyTagIdForPriority(2), TagCatalog.urgentId);
      expect(TagCatalog.legacyTagIdForPriority(1), TagCatalog.mediumId);
      expect(TagCatalog.legacyTagIdForPriority(0), TagCatalog.normalId);
      expect(TagCatalog.legacyTagIdForPriority(null), TagCatalog.normalId);
      expect(TagCatalog.legacyTagIdForPriority(99), TagCatalog.normalId);
    });

    test('标签名校验：1~10 个字，去空格后不能为空', () {
      expect(TagCatalog.isValidName('工作'), isTrue);
      expect(TagCatalog.isValidName('  工作  '), isTrue);
      expect(TagCatalog.isValidName('一二三四五六七八九十壹'), isFalse);
      expect(TagCatalog.isValidName('一二三四五六七八九十'), isTrue);
      expect(TagCatalog.isValidName('   '), isFalse);
      expect(TagCatalog.isValidName(''), isFalse);
    });

    test('copyWith 可以清除自定义图片、保留其它字段', () {
      const tag = AppTag(
        id: 't',
        name: '图',
        color: 0xFF000000,
        icon: 'label',
        imagePath: '/tmp/a.png',
      );
      final cleared = tag.copyWith(clearImage: true);
      expect(cleared.id, 't');
      expect(cleared.hasImage, isFalse);
      final renamed = tag.copyWith(name: '新图');
      expect(renamed.name, '新图');
      expect(renamed.imagePath, '/tmp/a.png');
    });
  });
}
