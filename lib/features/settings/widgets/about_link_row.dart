import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// 关于页的可点链接行：左侧标签，右侧值 + 跳转图标。
///
/// 值用 [Expanded] 占满标签之后的剩余宽度并右对齐，窄屏上也能完整展示
/// （早期写法用 Spacer + Flexible，两者各分一半宽度，长邮箱会被省略号截断）。
class AboutLinkRow extends StatelessWidget {
  const AboutLinkRow({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  /// 左侧说明文字，如「意见反馈」
  final String label;

  /// 右侧展示内容（完整地址/邮箱）
  final String value;

  /// 右侧小图标
  final IconData icon;

  /// 点按整行时触发
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(fontSize: 13.5, color: context.fg(0.6))),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, color: AppTheme.accent),
              ),
            ),
            const SizedBox(width: 4),
            Icon(icon, size: 13, color: AppTheme.accent),
          ],
        ),
      ),
    );
  }
}
