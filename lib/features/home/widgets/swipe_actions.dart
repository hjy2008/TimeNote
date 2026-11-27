import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 列表行的左右滑动手势容器。
///
/// 交互约定（两侧动作可由 [swapSides] 对调，设置页「滑动操作」控制）：
/// · 默认：右滑 → 左缘绿色「标记完成 / 取消完成」，左滑 → 右缘红色「删除」
/// · 对调：左滑 → 左缘绿色「标记完成 / 取消完成」，右滑 → 右缘红色「删除」
/// · 完成侧松手过阈值切换完成状态；删除侧松手过阈值播放退场动画后删除
/// · 拖动跟手，超过条宽后带阻尼；未过阈值松手回弹；快速轻甩也可触发
/// · 点击：已展开时先归位，否则交给 [onTap]
/// · 删除退场：卡片向删除侧滑出并淡出，随后高度收缩到 0，下方行平滑补位
///
/// 细节：卡片是半透明卡片，操作条若整层铺在卡片背后会「透」出来，因此拖动
/// 过程中只在卡片让出的空隙里绘制操作条；退场阶段卡片已大幅淡出，才铺满整行。
class SwipeActions extends StatefulWidget {
  final Widget child;

  /// 当前是否已完成（决定右滑条的文案与图标）
  final bool completed;

  /// 右滑过阈值：切换完成状态
  final VoidCallback? onToggleDone;

  /// 左滑过阈值：删除（退场动画结束后回调）
  final VoidCallback? onDelete;

  /// 普通点击（未展开时）
  final VoidCallback? onTap;

  /// 操作条底边内缩量——行内含底部留白时，让操作条与卡片视觉等高
  final double barBottomInset;

  /// 操作条完全露出时的宽度，也是拖动主行程
  final double actionWidth;

  /// 是否对调两侧动作：
  ///   false（默认）= 右滑标记完成、左滑删除
  ///   true          = 左滑标记完成、右滑删除
  final bool swapSides;

  const SwipeActions({
    super.key,
    required this.child,
    this.completed = false,
    this.onToggleDone,
    this.onDelete,
    this.onTap,
    this.barBottomInset = 0,
    this.actionWidth = 108,
    this.swapSides = false,
  });

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions>
    with TickerProviderStateMixin {
  // 完成侧 / 删除侧的松手触发阈值（px）
  static const double _doneTrigger = 48;
  static const double _deleteTrigger = 64;

  static const Color _doneColor = Color(0xFF34C759); // 绿
  static const Color _deleteColor = Color(0xFFFF3B30); // 红
  static const double _cardRadius = 24;

  /// 正位移（右侧拉出 = 左缘条）是否是「标记完成」侧
  bool get _doneOnLeft => !widget.swapSides;

  /// 删除动作所在方向：-1 = 左侧（默认），+1 = 右侧（对调后）
  double get _deleteDir => widget.swapSides ? 1.0 : -1.0;

  /// 当前水平位移（正 = 左缘条露出，负 = 右缘条露出）
  final ValueNotifier<double> _dx = ValueNotifier<double>(0);

  late final AnimationController _settle;
  late final AnimationController _exit;
  late final Listenable _frame;

  double _width = 0; // 行宽
  double _rawDx = 0; // 阻尼前的原始累计位移
  bool _busy = false; // 删除退场进行中，忽略手势
  bool _exiting = false;

  double _settleFrom = 0;
  double _settleTarget = 0;
  Curve _settleCurve = Curves.easeOutCubic;

  double _exitFrom = 0; // 开始退场时的位移，保证衔接不跳变

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(_onSettleTick);
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..addStatusListener(_onExitStatus);
    _frame = Listenable.merge([_dx, _exit]);
  }

  @override
  void dispose() {
    _settle.dispose();
    _exit.dispose();
    _dx.dispose();
    super.dispose();
  }

  // ── 位移动画 ────────────────────────────────────────────────

  void _onSettleTick() {
    final v = _settleCurve.transform(_settle.value);
    final raw = _settleFrom + (_settleTarget - _settleFrom) * v;
    // 限制在起止区间内：弹性曲线的过冲不把行甩到反方向
    final lo = _settleFrom < _settleTarget ? _settleFrom : _settleTarget;
    final hi = _settleFrom < _settleTarget ? _settleTarget : _settleFrom;
    _dx.value = raw.clamp(lo, hi);
  }

  void _onExitStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (!mounted) return;
    widget.onDelete?.call();
  }

  void _animateBack({Curve curve = Curves.easeOutCubic}) {
    _settleCurve = curve;
    _settleFrom = _dx.value;
    _settleTarget = 0;
    _settle.forward(from: 0);
  }

  // ── 手势 ───────────────────────────────────────────────────

  void _onDragStart(DragStartDetails d) {
    if (_busy) return;
    _settle.stop();
    _rawDx = _dx.value;
    final size = context.size;
    _width = size?.width ?? MediaQuery.of(context).size.width;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_busy) return;
    _rawDx += d.delta.dx;
    _dx.value = _resist(_rawDx);
  }

  /// 拖动超过操作条宽度后加阻尼，只再多走一小段
  double _resist(double raw) {
    final max = widget.actionWidth;
    if (raw > max) return max + (raw - max) * 0.25;
    if (raw < -max) return -max + (raw + max) * 0.25;
    return raw;
  }

  void _onDragEnd(DragEndDetails d) {
    if (_busy) return;
    final dx = _dx.value;
    final vx = d.primaryVelocity ?? 0;
    final positive = dx > 0; // 正位移 = 左缘条露出
    final doneSide = positive == _doneOnLeft;
    final distance = dx.abs();
    final trigger = doneSide ? _doneTrigger : _deleteTrigger;

    // 过阈值，或同向快速轻甩（位移过半阈值）即触发
    final flickSameWay = positive ? vx > 900 : vx < -900;
    final triggered =
        distance >= trigger || (flickSameWay && distance > trigger * 0.5);

    if (!triggered) {
      _animateBack();
    } else if (doneSide) {
      _triggerDone();
    } else {
      _triggerDelete();
    }
  }

  void _onTap() {
    if (_busy) return;
    if (_dx.value.abs() > 2) {
      _animateBack();
      return;
    }
    widget.onTap?.call();
  }

  void _triggerDone() {
    if (widget.onToggleDone == null) {
      _animateBack();
      return;
    }
    HapticFeedback.mediumImpact();
    widget.onToggleDone!();
    _animateBack(curve: Curves.easeOutBack);
  }

  void _triggerDelete() {
    if (widget.onDelete == null || _busy) {
      _animateBack();
      return;
    }
    HapticFeedback.heavyImpact();
    _busy = true;
    _exiting = true;
    _exitFrom = _dx.value;
    _dx.value = 0; // 位移改由 _exit 驱动，避免与回弹叠加
    _exit.forward(from: 0);
  }

  // ── 构建 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _frame,
          child: widget.child,
          builder: (context, card) => _buildRow(card!),
        ),
      ),
    );
  }

  Widget _buildRow(Widget card) {
    final exitT = _exit.value;
    final slide = Curves.easeInCubic
        .transform((exitT / 0.55).clamp(0.0, 1.0));
    final collapse = Curves.easeOutCubic
        .transform(((exitT - 0.55) / 0.45).clamp(0.0, 1.0));

    final double cardDx = _exiting
        ? _exitFrom + (_deleteDir * _width * 1.05 - _exitFrom) * slide
        : _dx.value;
    final double cardOpacity =
        _exiting ? (1 - slide * 0.95).clamp(0.0, 1.0) : 1.0;
    final bar = _buildBar();

    return Align(
      alignment: Alignment.topCenter,
      heightFactor: (1 - collapse).clamp(0.0, 1.0),
      child: ClipRect(
        child: Stack(
          children: [
            if (bar != null) bar,
            Transform.translate(
              offset: Offset(cardDx, 0),
              child: Opacity(opacity: cardOpacity, child: card),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildBar() {
    final inset = widget.barBottomInset;
    if (_exiting) {
      // 退场：铺满整行，卡片淡出后下方就是一条红色删除底
      return Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: inset,
        child: _barLayer(
          color: _deleteColor,
          icon: Icons.delete_outline_rounded,
          label: '删除',
          leading: _deleteDir > 0,
          full: true,
          armed: true,
        ),
      );
    }

    final dx = _dx.value;
    final revealed = dx.abs();
    if (revealed < 0.5) return null;

    final positive = dx > 0; // 正位移 = 左缘条露出
    final leadingIsDone = positive == _doneOnLeft;
    final trigger = leadingIsDone ? _doneTrigger : _deleteTrigger;
    return Positioned(
      left: positive ? 0 : null,
      right: positive ? null : 0,
      top: 0,
      bottom: inset,
      width: revealed,
      child: _barLayer(
        color: leadingIsDone ? _doneColor : _deleteColor,
        icon: leadingIsDone
            ? (widget.completed ? Icons.undo_rounded : Icons.check_rounded)
            : Icons.delete_outline_rounded,
        label: leadingIsDone
            ? (widget.completed ? '取消完成' : '标记完成')
            : '删除',
        leading: positive,
        full: false,
        armed: revealed >= trigger,
      ),
    );
  }

  /// 操作条底层：纯色圆角块 + 定宽内容（超出部分被裁掉，随拖动逐渐露出）
  Widget _barLayer({
    required Color color,
    required IconData icon,
    required String label,
    required bool leading,
    required bool full,
    required bool armed,
  }) {
    final radius = full
        ? BorderRadius.circular(_cardRadius)
        : BorderRadius.horizontal(
            left: leading ? const Radius.circular(_cardRadius) : Radius.zero,
            right: leading ? Radius.zero : const Radius.circular(_cardRadius),
          );

    return ClipRRect(
      borderRadius: radius,
      child: ColoredBox(
        color: color,
        child: OverflowBox(
          alignment: leading ? Alignment.centerLeft : Alignment.centerRight,
          minWidth: 0,
          maxWidth: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: armed ? 1.18 : 1.0,
                  child: Icon(icon, size: 21, color: Colors.white),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
