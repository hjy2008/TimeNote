import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import 'app_theme.dart';

/// 上下文菜单项
class GlassMenuItem {
  final IconData icon;
  final String label;
  final bool destructive;

  /// 自定义图标（如标签的自定义图片）；非空时优先于 [icon] 显示
  final Widget? iconWidget;

  /// 「松手后保留」模式下点击菜单项时触发
  final VoidCallback? onTap;

  GlassMenuItem({
    required this.icon,
    required this.label,
    this.destructive = false,
    this.iconWidget,
    this.onTap,
  });
}

/// 长按呼出的上下文菜单（卡片样式）。
///
/// 长按被识别时（手指还没离开）就插入 Overlay：菜单以 140ms 快弹动画出现，
/// 并伴随一次实体震动（mediumImpact）；
/// 手指滑过选项会高亮并给出 selectionClick 触觉刻度；
/// 抬手时按当前指尖位置结算选中项。
class GlassMenu {
  GlassMenu._();

  static const double width = 208;
  static const double pad = 6;
  static const double itemHeight = 44;

  /// 菜单项之间的分隔线高度（算进总高度，否则 6 项菜单会溢出 5px）
  static const double dividerHeight = 1;

  /// 弹出动画时长（原 240ms 偏慢，长按后要尽快到位）
  static const Duration openDuration = Duration(milliseconds: 140);

  /// 弹出动画曲线：前快后缓，收尾干净不拖尾
  static const Curve openCurve = Curves.easeOutCubic;

  static double heightFor(int count) =>
      pad * 2 + count * itemHeight + (count > 1 ? (count - 1) * dividerHeight : 0);

  static OverlayEntry? _entry;
  static _GlassMenuState? _state;

  static bool get visible => _entry != null;

  static void show(BuildContext context, {
    required Rect anchor,
    required List<GlassMenuItem> items,
  }) {
    dismiss();
    if (items.isEmpty) return;

    // 长按被识别、菜单即将出现：给一次实体震动回馈
    HapticFeedback.mediumImpact();

    final overlay = Overlay.of(context, rootOverlay: true);
    final media = MediaQuery.of(context);
    final totalH = heightFor(items.length);

    var x = anchor.center.dx - width / 2;
    x = math.max(10.0, math.min(x, media.size.width - width - 10));
    var y = anchor.top - totalH - 12;
    var below = false;
    if (y < media.padding.top + 10) {
      y = anchor.bottom + 12;
      below = true;
    }
    if (y + totalH > media.size.height - 10) {
      y = math.max(10.0, anchor.top - totalH - 12);
      below = false;
    }

    _entry = OverlayEntry(
      // Overlay 不在 Scaffold/Material 子树里，需补透明 Material 提供正常
      // DefaultTextStyle，否则菜单文字会带 MaterialApp 的黄色双下划线 fallback。
      builder: (_) => Material(
        type: MaterialType.transparency,
        child: _GlassMenu(
          rect: Rect.fromLTWH(x, y, width, totalH),
          items: items,
          below: below,
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  /// 手指移动 → 更新高亮项，返回命中的索引（-1 = 不在菜单上）
  static int hoverAt(Offset globalPos) => _state?.hoverAt(globalPos) ?? -1;

  /// 抬手结算：选中项（无高亮返回 null），并收起菜单
  static GlassMenuItem? finish(Offset globalPos) {
    // 「松手后保留」模式：松手不结算也不消失，由点击菜单项触发
    if (AppSettings.instance.longPressMenuPersist) return null;
    final item = _state?.pick(globalPos);
    dismiss();
    if (item != null) HapticFeedback.lightImpact();
    return item;
  }

  static void dismiss() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
  }
}

class _GlassMenu extends StatefulWidget {
  final Rect rect;
  final List<GlassMenuItem> items;
  final bool below;

  _GlassMenu({
    required this.rect,
    required this.items,
    required this.below,
  });

  @override
  State<_GlassMenu> createState() => _GlassMenuState();
}

class _GlassMenuState extends State<_GlassMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop;
  late final CurvedAnimation _popCurve;
  int _hover = -1;

  @override
  void initState() {
    super.initState();
    GlassMenu._state = this;
    _pop = AnimationController(
        vsync: this, duration: GlassMenu.openDuration);
    _popCurve = CurvedAnimation(parent: _pop, curve: GlassMenu.openCurve);
    _pop.forward();
  }

  @override
  void dispose() {
    if (GlassMenu._state == this) GlassMenu._state = null;
    _popCurve.dispose();
    _pop.dispose();
    super.dispose();
  }

  int _indexOf(Offset globalPos) {
    final dx = globalPos.dx - widget.rect.left;
    final dy = globalPos.dy - widget.rect.top;
    if (dx < 0 || dx > GlassMenu.width) return -1;
    final rel = dy - GlassMenu.pad;
    if (rel < 0) return -1;
    const stride = GlassMenu.itemHeight + GlassMenu.dividerHeight;
    final i = (rel / stride).floor();
    if (i < 0 || i >= widget.items.length) return -1;
    return i;
  }

  int hoverAt(Offset globalPos) {
    final i = _indexOf(globalPos);
    if (i != _hover) {
      setState(() => _hover = i);
      if (i >= 0) HapticFeedback.selectionClick(); // 划过选项的实体刻度感
    }
    return _hover;
  }

  GlassMenuItem? pick(Offset globalPos) {
    final i = _indexOf(globalPos);
    return i < 0 ? null : widget.items[i];
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 新按下菜单外区域即可关掉；长按中的指针仍由卡片处理
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => GlassMenu.dismiss(),
          ),
        ),
        Positioned(
          left: widget.rect.left,
          top: widget.rect.top,
          width: GlassMenu.width,
          height: widget.rect.height,
          child: AnimatedBuilder(
            animation: _popCurve,
            builder: (context, _) {
              final t = _popCurve.value;
              final s = 0.90 + 0.10 * t;
              final dy = (widget.below ? -10.0 : 10.0) * (1 - t);
              return Transform(
                key: const ValueKey('glass-menu-pop'),
                alignment: widget.below
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                transform: Matrix4.translationValues(0, dy, 0)..scale(s, s),
                child: Opacity(
                  opacity: (t * 2.2).clamp(0.0, 1.0),
                  child: _body(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _body() {
    // 调色板：深浅色切换时菜单颜色跟着主题动画一起渐变
    final palette = context.palette;
    final surface = palette.mix(
        Colors.white.withOpacity(0.96), const Color(0xF21C2440));
    final border = palette
        .mix(AppTheme.ink.withOpacity(0.10), Colors.white.withOpacity(0.12));
    final hoverFill = palette
        .mix(AppTheme.ink.withOpacity(0.06), Colors.white.withOpacity(0.10));
    final dividerColor = palette
        .mix(AppTheme.ink.withOpacity(0.08), Colors.white.withOpacity(0.10));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(palette.mixD(0.18, 0.42)),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: GlassMenu.pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.items.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Divider(
                      height: GlassMenu.dividerHeight,
                      thickness: 0.7,
                      color: dividerColor),
                ),
              SizedBox(
                height: GlassMenu.itemHeight,
                child: _item(widget.items[i], i, hoverFill),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _item(GlassMenuItem item, int i, Color hoverFill) {
    final active = i == _hover;
    final color = item.destructive
        ? const Color(0xFFFF6B6B)
        : context.fg(1);
    return GestureDetector(
      // 「松手后保留」模式下点击菜单项触发动作并收起
      onTap: () {
        if (!AppSettings.instance.longPressMenuPersist) return;
        HapticFeedback.lightImpact();
        GlassMenu.dismiss();
        item.onTap?.call();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: GlassMenu.pad),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 90),
          decoration: BoxDecoration(
            color: active ? hoverFill : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              SizedBox(width: 12),
              SizedBox(
                width: 17,
                height: 17,
                child: item.iconWidget ??
                    Icon(item.icon, size: 17, color: color),
              ),
              SizedBox(width: 12),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
