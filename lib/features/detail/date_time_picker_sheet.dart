import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// 自绘的「日历 + 具体时间」选择面板（不调用系统 / Material 的
/// DatePickerDialog、TimePickerDialog）。
///
/// 布局：年月标题 + 左右翻月 → 星期表头 → 当月日期网格（点日期选中）→
/// 时 / 分两列滚轮 → 取消 / 确定。返回选中的 [DateTime]（秒为 0），
/// 取消返回 null。
Future<DateTime?> showDateTimePickerSheet({
  required BuildContext context,
  required DateTime? initial,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _DateTimePickerSheet(initial: initial),
  );
}

class _DateTimePickerSheet extends StatefulWidget {
  final DateTime? initial;

  const _DateTimePickerSheet({required this.initial});

  @override
  State<_DateTimePickerSheet> createState() => _DateTimePickerSheetState();
}

class _DateTimePickerSheetState extends State<_DateTimePickerSheet> {
  /// 星期表头（周一起，与日历网格的起始偏移一致）
  static const List<String> _weekNames = ['一', '二', '三', '四', '五', '六', '日'];

  /// 可选范围（与旧实现一致：2000 ~ 2100 年）
  static final DateTime _minMonth = DateTime(2000, 1);
  static final DateTime _maxMonth = DateTime(2100, 12);

  /// 当前展示的月份（当月 1 号）
  late DateTime _visibleMonth;

  /// 选中的日期（只取年月日）
  late DateTime _selectedDay;

  late int _hour;
  late int _minute;

  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  @override
  void initState() {
    super.initState();
    final base = widget.initial ?? DateTime.now();
    _visibleMonth = DateTime(base.year, base.month, 1);
    _selectedDay = DateTime(base.year, base.month, base.day);
    _hour = base.hour;
    _minute = base.minute;
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  bool get _canGoPrev =>
      _visibleMonth.isAfter(DateTime(_minMonth.year, _minMonth.month));
  bool get _canGoNext =>
      _visibleMonth.isBefore(DateTime(_maxMonth.year, _maxMonth.month));

  void _shiftMonth(int delta) {
    final next = DateTime(_visibleMonth.year, _visibleMonth.month + delta, 1);
    if (next.isBefore(DateTime(2000, 1)) || next.isAfter(DateTime(2100, 12))) {
      return;
    }
    setState(() => _visibleMonth = next);
  }

  void _confirm() {
    Navigator.of(context).pop(DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      _hour,
      _minute,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.panelFill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.fg(0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('选择日期',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: context.fg(1))),
                    const Spacer(),
                    Text(
                      '${_hour.toString().padLeft(2, '0')}'
                      ':${_minute.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 14, color: context.fg(0.55)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _monthHeader(context),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final w in _weekNames)
                      Expanded(
                        child: Center(
                          child: Text(w,
                              style: TextStyle(
                                  fontSize: 11.5, color: context.fg(0.45))),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                ..._buildDayRows(context),
                const SizedBox(height: 10),
                Divider(color: context.fg(0.1), height: 1),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: _wheel(
                        key: const ValueKey('dt-hour-wheel'),
                        label: '时',
                        controller: _hourController,
                        count: 24,
                        onChanged: (i) => setState(() => _hour = i),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(':',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: context.fg(0.6))),
                    ),
                    Expanded(
                      child: _wheel(
                        key: const ValueKey('dt-minute-wheel'),
                        label: '分',
                        controller: _minuteController,
                        count: 60,
                        onChanged: (i) => setState(() => _minute = i),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _sheetButton(
                        '取消',
                        key: const ValueKey('dt-cancel'),
                        secondary: true,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _sheetButton(
                        '确定',
                        key: const ValueKey('dt-confirm'),
                        onTap: _confirm,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _monthHeader(BuildContext context) {
    return Row(
      children: [
        _navButton(
          key: const ValueKey('cal-prev-month'),
          icon: Icons.chevron_left_rounded,
          enabled: _canGoPrev,
          onTap: () => _shiftMonth(-1),
        ),
        Expanded(
          child: Center(
            child: Text('${_visibleMonth.year}年${_visibleMonth.month}月',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: context.fg(1))),
          ),
        ),
        _navButton(
          key: const ValueKey('cal-next-month'),
          icon: Icons.chevron_right_rounded,
          enabled: _canGoNext,
          onTap: () => _shiftMonth(1),
        ),
      ],
    );
  }

  Widget _navButton({
    required Key key,
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Icon(icon, size: 22, color: context.fg(enabled ? 0.7 : 0.2)),
      ),
    );
  }

  /// 当月日期网格：每天一个圆形按钮，选中填充蓝底白字，今天描边
  List<Widget> _buildDayRows(BuildContext context) {
    final first = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final lead = first.weekday - 1; // DateTime.weekday：周一 = 1
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const Expanded(child: SizedBox.shrink()),
      for (var d = 1; d <= daysInMonth; d++)
        Expanded(child: _dayCell(context, d)),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const Expanded(child: SizedBox.shrink()));
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(Row(children: cells.sublist(i, i + 7)));
    }
    return rows;
  }

  Widget _dayCell(BuildContext context, int day) {
    final date = DateTime(_visibleMonth.year, _visibleMonth.month, day);
    final selected = date.year == _selectedDay.year &&
        date.month == _selectedDay.month &&
        date.day == _selectedDay.day;
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    return GestureDetector(
      key: ValueKey('cal-day-$day'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _selectedDay = date),
      child: Container(
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0A84FF) : Colors.transparent,
          shape: BoxShape.circle,
          border: (!selected && isToday)
              ? Border.all(color: const Color(0xFF0A84FF), width: 1.2)
              : null,
        ),
        child: Text(
          '$day',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? Colors.white
                : (isToday ? const Color(0xFF0A84FF) : context.fg(0.85)),
          ),
        ),
      ),
    );
  }

  /// 时 / 分滚轮（Flutter 自绘滚动列表，不是系统选择器）
  Widget _wheel({
    required Key key,
    required String label,
    required FixedExtentScrollController controller,
    required int count,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: context.fg(0.45))),
        const SizedBox(height: 4),
        SizedBox(
          height: 104,
          child: Stack(
            children: [
              ListWheelScrollView.useDelegate(
                key: key,
                controller: controller,
                itemExtent: 34,
                diameterRatio: 1.4,
                perspective: 0.004,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: onChanged,
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: count,
                  builder: (ctx, i) => Center(
                    child: Text(
                      i.toString().padLeft(2, '0'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        color: context.fg(0.9),
                      ),
                    ),
                  ),
                ),
              ),
              // 中间高亮线：提示当前选中那一行
              IgnorePointer(
                child: Center(
                  child: Container(
                    height: 34,
                    decoration: BoxDecoration(
                      color: context.fg(0.05),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: context.fg(0.1)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sheetButton(String label,
      {required Key key, bool secondary = false, required VoidCallback onTap}) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: secondary ? context.fg(0.08) : const Color(0xFF0A84FF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: secondary ? context.fg(0.9) : Colors.white)),
      ),
    );
  }
}
