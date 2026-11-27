import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 左滑删除行（Swipe to Delete）
///
/// · 跟手拖动：行随手指向左移动，右侧露出红色「删除」按钮
/// · 拖动 ≥ 80px 松手：吸附停在展开位置（300ms easeOut）
/// · 拖动 < 80px 松手：弹回原位（300ms easeOut）
/// · 拖动 ≥ 行宽一半松手：直接删除——行向左滑出并淡出，高度收缩到 0，
///   下方行平滑上移补位
/// · 反方向（默认向右）轻滑：标记 / 取消完成，随后自动回位
/// · 展开状态下点「删除」按钮同样执行删除动画
class SwipeRow extends StatefulWidget {
  final Widget child;
  final VoidCallback onDelete;
  final VoidCallback? onToggleDone;
  final bool completed;
  final VoidCallback? onTap;

  /// true（默认）：左滑露出删除按钮；false：右滑露出删除按钮
  final bool deleteOnLeft;

  /// 露出的操作区宽度
  final double actionWidth;

  const SwipeRow({
    super.key,
    required this.child,
    required this.onDelete,
    this.onToggleDone,
    this.completed = false,
    this.onTap,
    this.deleteOnLeft = true,
    this.actionWidth = 88,
  });

  @override
  State<SwipeRow> createState() => _SwipeRowState();
}

class _SwipeRowState extends State<SwipeRow> with TickerProviderStateMixin {
  double _dx = 0; // 当前位移（负 = 向左）
  double _width = 0; // 行宽
  bool _open = false; // 是否吸附展开
  bool _deleting = false;

  static const double _snapThreshold = 80;

  late final AnimationController _settle;
  late final AnimationController _exit;

  double _settleFrom = 0;
  double _settleTo = 0;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
    _exit = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void dispose() {
    _settle.dispose();
    _exit.dispose();
    super.dispose();
  }

  double get _deleteDir => widget.deleteOnLeft ? -1.0 : 1.0;

  void _animateTo(double target) {
    _settleFrom = _dx;
    _settleTo = target;
    _settle.forward(from: 0);
  }

  /// 当前实际位移：拖拽值或吸附动画插值（300ms easeOut）
  double get _currentDx {
    if (_settle.isAnimating) {
      return _settleFrom +
          (_settleTo - _settleFrom) * Curves.easeOut.transform(_settle.value);
    }
    return _dx;
  }

  void _onDragStart(DragStartDetails d) {
    if (_deleting) return;
    _settle.stop();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_deleting) return;
    setState(() {
      _open = false;
      _dx += d.delta.dx;
      // 删除侧最多拖到整行宽（超过一半即可松手删除）；反方向最多露出一个操作位宽
      if (widget.deleteOnLeft) {
        _dx = _dx.clamp(-_width - 1, widget.actionWidth);
      } else {
        _dx = _dx.clamp(-widget.actionWidth, _width + 1);
      }
    });
  }

  void _onDragEnd(DragEndDetails d) {
    if (_deleting) return;
    final dist = _dx * _deleteDir; // >0 表示朝删除方向
    final velocity = d.velocity.pixelsPerSecond.dx * _deleteDir;

    // 朝删除方向
    if (dist >= _width / 2 || velocity > 900) {
      _startDelete();
      return;
    }
    if (dist >= _snapThreshold) {
      setState(() => _open = true);
      HapticFeedback.selectionClick();
      _animateTo(_deleteDir * widget.actionWidth);
      return;
    }
    // 反方向：完成 / 取消完成
    final doneDist = -dist;
    if (doneDist >= 60 && widget.onToggleDone != null) {
      HapticFeedback.mediumImpact();
      widget.onToggleDone!();
      _animateTo(0);
      return;
    }
    // 不足阈值：弹回原位
    setState(() => _open = false);
    _animateTo(0);
  }

  Future<void> _startDelete() async {
    if (_deleting) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _deleting = true;
      _open = false;
    });
    _settle.stop();
    await _exit.forward();
    if (!mounted) return;
    widget.onDelete();
  }

  void _handleTap() {
    if (_open) {
      // 展开时点卡片只收起，不进入详情
      setState(() => _open = false);
      _animateTo(0);
      return;
    }
    widget.onTap?.call();
  }

  Widget _deleteAction() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _startDelete,
      child: Container(
        width: widget.actionWidth,
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, size: 19, color: Colors.white),
            SizedBox(width: 6),
            Text('删除',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _doneAction() {
    return Container(
      width: widget.actionWidth,
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
              widget.completed
                  ? Icons.undo_rounded
                  : Icons.check_circle_outline_rounded,
              size: 19,
              color: Color(0xFF00C2A8)),
          SizedBox(width: 6),
          Text(widget.completed ? '取消完成' : '标记完成',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF00C2A8))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _width = constraints.maxWidth;
      return AnimatedBuilder(
        animation: Listenable.merge([_settle, _exit]),
        builder: (context, _) {
          final dx = _currentDx;

          // 删除动画：0~0.55 滑出 + 淡出；0.55~1 高度收缩到 0（下方行补位）
          double slideP = 0;
          double collapseP = 0;
          if (_deleting) {
            final p = _exit.value;
            slideP = (p / 0.55).clamp(0.0, 1.0);
            collapseP = ((p - 0.55) / 0.45).clamp(0.0, 1.0);
          }
          final finalDx = dx + _deleteDir * slideP * (_width + 60);
          final opacity = (1 - slideP * 0.95).clamp(0.0, 1.0);
          final heightFactor = (1 - collapseP).clamp(0.0, 1.0);

          // 露出条宽度：只画在卡片让出来的区域上。
          // 卡片是半透明玻璃卡，操作层画满整行会透过卡片常显（未滑动也发红）。
          // 删除动画期间整行铺满（卡片滑出后仍保持完整红色背景）。
          final deleteDist = _deleting
              ? _width
              : (dx * _deleteDir).clamp(0.0, _width);
          final doneDist =
              _deleting ? 0.0 : (-dx * _deleteDir).clamp(0.0, _width);

          Widget actionStrip({
            required double width,
            required Color color,
            required Widget action,
            required bool onRight,
          }) {
            return Positioned(
              top: 0,
              bottom: 14,
              left: onRight ? null : 0,
              right: onRight ? 0 : null,
              width: width,
              child: ClipRect(
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  alignment: Alignment.center,
                  child: action,
                ),
              ),
            );
          }

          return ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: heightFactor,
              child: Opacity(
                opacity: opacity,
                child: Stack(
                  children: [
                    // 背景操作区：删除（红） + 完成（绿），各占一条露出条
                    // 完成侧沿用旧版样式：红色底 + 绿色「标记完成」图标文字
                    if (doneDist > 0)
                      actionStrip(
                        width: doneDist,
                        color: const Color(0xFFFF3B30),
                        action: _doneAction(),
                        onRight: _deleteDir > 0,
                      ),
                    if (deleteDist > 0)
                      actionStrip(
                        width: deleteDist,
                        color: const Color(0xFFFF3B30),
                        action: _deleteAction(),
                        onRight: _deleteDir < 0,
                      ),
                    // 前景卡片：跟手平移
                    Transform.translate(
                      offset: Offset(finalDx, 0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: _onDragStart,
                        onHorizontalDragUpdate: _onDragUpdate,
                        onHorizontalDragEnd: _onDragEnd,
                        onTap: _handleTap,
                        child: widget.child,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    });
  }
}
