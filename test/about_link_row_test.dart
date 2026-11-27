import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/constants.dart';
import 'package:tasks_flutter/core/theme/app_theme.dart';
import 'package:tasks_flutter/features/settings/widgets/about_link_row.dart';

void main() {
  // 说明：widget 测试默认用 Ahem 字体，每个字符宽 = 字号（13.5dp），比真机字体宽得多。
  // 480dp 下旧写法（Row + Spacer + Flexible 各占一半）也只能给值约 180dp，
  // GitHub 地址（16 字 × 13.5 = 216dp）与邮箱（20 字 × 13.5 = 270dp）都会被截断；
  // 新写法 AboutLinkRow 用 Expanded 占满剩余宽度，能完整放下。
  Widget host(Widget child) => MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 480, child: child),
          ),
        ),
      );

  testWidgets('GitHub 链接只展示 owner/repo，点按触发回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(AboutLinkRow(
      label: 'GitHub 地址',
      value: AppConstants.githubRepo,
      icon: Icons.open_in_new_rounded,
      onTap: () => taps++,
    )));

    // 只展示 hjy2008/TimeNote，不带 github.com 前缀
    expect(find.text('hjy2008/TimeNote'), findsOneWidget);
    expect(find.textContaining('github.com'), findsNothing);

    final paragraph =
        tester.renderObject<RenderParagraph>(find.text('hjy2008/TimeNote'));
    expect(paragraph.didExceedMaxLines, isFalse,
        reason: 'GitHub 地址不应被省略号截断');

    await tester.tap(find.text('hjy2008/TimeNote'));
    expect(taps, 1);
  });

  testWidgets('反馈邮箱完整显示（不触发省略号）', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(AboutLinkRow(
      label: '意见反馈',
      value: AppConstants.feedbackEmail,
      icon: Icons.mail_outline_rounded,
      onTap: () => taps++,
    )));

    expect(find.text(AppConstants.feedbackEmail), findsOneWidget);
    final paragraph = tester
        .renderObject<RenderParagraph>(find.text(AppConstants.feedbackEmail));
    expect(paragraph.didExceedMaxLines, isFalse,
        reason: '完整邮箱不应被省略号截断');
    // 值拿到的是标签之后的全部剩余宽度，而不是被 Spacer 分走一半
    expect(paragraph.size.width, greaterThan(300));

    await tester.tap(find.text(AppConstants.feedbackEmail));
    expect(taps, 1);
  });

  testWidgets('标签与小图标齐全', (tester) async {
    await tester.pumpWidget(host(AboutLinkRow(
      label: '意见反馈',
      value: AppConstants.feedbackEmail,
      icon: Icons.mail_outline_rounded,
      onTap: () {},
    )));

    expect(find.text('意见反馈'), findsOneWidget);
    expect(find.byIcon(Icons.mail_outline_rounded), findsOneWidget);
  });
}
