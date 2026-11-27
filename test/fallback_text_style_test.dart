import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/glass_menu.dart';

/// 回归：没有 Material 祖先的自定义浮层（Overlay / showGeneralDialog）会继承
/// MaterialApp 的 fallback 文本样式 `_errorTextStyle`——黄色双下划线。
/// 修复方式：浮层内容外包一层 `Material(type: MaterialType.transparency)`。
void main() {
  testWidgets('长按菜单浮层文字不再继承黄色双下划线 fallback', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        }),
      ),
    ));

    GlassMenu.show(
      ctx,
      anchor: const Rect.fromLTWH(40, 40, 120, 40),
      items: [
        GlassMenuItem(icon: Icons.open_in_new_rounded, label: '查看详情'),
        GlassMenuItem(icon: Icons.delete_outline_rounded, label: '删除'),
      ],
    );
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['查看详情', '删除']) {
      final context = tester.element(find.text(label));
      final style = DefaultTextStyle.of(context).style;
      expect(style.decoration, isNot(TextDecoration.underline),
          reason: '$label 仍带下划线 fallback');
      expect(style.debugLabel, isNot(contains('fallback')),
          reason: '$label 仍使用 fallback 样式');
    }

    GlassMenu.dismiss();
    await tester.pump();
  });
}
