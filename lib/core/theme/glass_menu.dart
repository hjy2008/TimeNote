import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';

/// 上下文菜单项
class GlassMenuItem {
  final IconData icon;
  final String label;
  final bool destructive;

  /// 「松手后保留」模式下点击菜单项时触发
  final VoidCallback? onTap;

  const GlassMenuItem({
    required this.icon,
    required this.label,
    this.destructive = false,
    this.onTap,
  });
}

/// 长按呼出的液态玻璃上下文菜单。
///
/// 长按被识别时（手指还没离开）就插入 Overlay：卡片抬升的同时菜单
/// 以弹簧曲线弹出；手指滑过选项会高亮并给出 selectionClick 触觉刻度；
/// 抬手时按当前指尖位置结算选中项。
class GlassMenu {
  GlassMenu._();

  static const double width = 194;
  static const double pad = 8;
  static const double itemHeight = 46;

  static OverlayEntry? _entry;
  static _GlassMenuState? _state;

  static bool get visible => _entry != null;

  static void show(BuildContext context, {
    required Rect anchor,
    required List<GlassMenuItem> items,
  }) {
    dismiss();
    if (items.isEmpty) return;

    final overlay = Overlay.of(context, rootOverlay: true);
    final media = MediaQuery.of(context);
    final totalH = pad * 2 + items.length * itemHeight;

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
      builder: (_) => _GlassMenu(
        rect: Rect.fromLTWH(x, y, width, totalH),
        items: items,
        below: below,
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

  const _GlassMenu({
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
  int _hover = -1;

  @override
  void initState() {
    super.initState();
    GlassMenu._state = this;
    _pop = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 240))
      ..forward();
  }

  @override
  void dispose() {
    if (GlassMenu._state == this) GlassMenu._state = null;
    _pop.dispose();
    super.dispose();
  }

  int _indexOf(Offset globalPos) {
    final dx = globalPos.dx - widget.rect.left;
    final dy = globalPos.dy - widget.rect.top;
    if (dx < 0 || dx > GlassMenu.width) return -1;
    final i = ((dy - GlassMenu.pad) / GlassMenu.itemHeight).floor();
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
            animation: _pop,
            builder: (context, _) {
              final t = _pop.value;
              final s = 0.86 + 0.14 * t;
              final dy = (widget.below ? -14.0 : 14.0) * (1 - t);
              return Transform(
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.10),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withOpacity(0.22)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.45),
                blurRadius: 36,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: GlassMenu.pad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.items.length; i++)
                  SizedBox(
                    height: GlassMenu.itemHeight,
                    child: _item(widget.items[i], i),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(GlassMenuItem item, int i) {
    final active = i == _hover;
    final color = item.destructive ? const Color(0xFFFF6B6B) : Colors.white;
    return GestureDetector(
      // 「松手后保留」模式下点击菜单项触发动作并收起
      onTap: () {
        if (!AppSettings.instance.longPressMenuPersist) return;
        HapticFeedback.lightImpact();
        GlassMenu.dismiss();
        item.onTap?.call();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GlassMenu.pad),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          decoration: BoxDecoration(
            color:
                active ? Colors.white.withOpacity(0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(item.icon, size: 18, color: color),
              const SizedBox(width: 12),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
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
