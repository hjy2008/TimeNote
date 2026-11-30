import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_settings.dart';
import '../../core/tags/app_tag.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/theme/tag_icon.dart';
import '../../data/models/schedule_item.dart';
import '../../core/theme/app_theme.dart';

/// 统一的日期时间格式：详情页展示与编辑面板共用
final DateFormat _dateFmt = DateFormat('yyyy年M月d日 HH:mm');

/// 日程详情页（含标签设置；可编辑标题 / 时间 / 地点）
class DetailPage extends StatefulWidget {
  final ScheduleItem item;

  /// 标签变更回调（null = 只读展示）
  final Future<void> Function(String tagId)? onTagChanged;

  /// 编辑（标题 / 时间 / 地点）后保存回调；null = 不显示「编辑」入口
  final Future<void> Function(ScheduleItem updated)? onSave;

  DetailPage({
    super.key,
    required this.item,
    this.onTagChanged,
    this.onSave,
  });

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late String _tagId = widget.item.tagId;
  late String _title = widget.item.title;
  late DateTime? _startTime = widget.item.startTime;
  late DateTime? _endTime = widget.item.endTime;
  late String? _location = widget.item.location;

  Future<void> _setTag(String tagId) async {
    if (tagId == _tagId) return;
    HapticFeedback.selectionClick();
    setState(() => _tagId = tagId);
    final cb = widget.onTagChanged;
    if (cb != null) await cb(tagId);
  }

  /// 打开编辑面板：改完先更新本页展示，再通过 [DetailPage.onSave] 落库
  Future<void> _openEditor() async {
    final result = await showModalBottomSheet<_DetailEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _DetailEditorSheet(
        title: _title,
        startTime: _startTime,
        endTime: _endTime,
        location: _location ?? '',
      ),
    );
    if (result == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _title = result.title;
      _startTime = result.startTime;
      _endTime = result.endTime;
      _location = result.location;
    });
    final cb = widget.onSave;
    if (cb != null) {
      await cb(widget.item.withDetails(
        title: _title,
        startTime: _startTime,
        endTime: _endTime,
        location: _location,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              Row(
                children: [
                  GlassCard(
                    radius: 18,
                    blur: 14,
                    padding: EdgeInsets.all(9),
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(Icons.arrow_back_ios_new_rounded,
                        size: 16, color: context.fg(1)),
                  ),
                  SizedBox(width: 12),
                  Text('日程详情',
                      style: TextStyle(fontSize: 16, color: context.fg(0.8))),
                  Spacer(),
                  if (widget.onSave != null)
                    GlassCard(
                      key: const ValueKey('detail-edit-btn'),
                      radius: 16,
                      blur: 14,
                      padding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      onTap: _openEditor,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_rounded,
                              size: 14, color: context.fg(0.9)),
                          SizedBox(width: 5),
                          Text('编辑',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: context.fg(0.9))),
                        ],
                      ),
                    ),
                ],
              ),
              SizedBox(height: 20),
              GlassCard(
                radius: 26,
                padding: EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_title,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: context.fg(1),
                            height: 1.3)),
                    SizedBox(height: 18),
                    _row(
                        context,
                        Icons.schedule_rounded,
                        _startTime == null
                            ? '时间待定'
                            : _dateFmt.format(_startTime!)),
                    if (_endTime != null)
                      _row(context, Icons.event_available_rounded,
                          '结束 ${_dateFmt.format(_endTime!)}'),
                    if (_location != null && _location!.isNotEmpty)
                      _row(context, Icons.place_outlined, _location!),
                  ],
                ),
              ),
              SizedBox(height: 14),
              _tagCard(context),
              SizedBox(height: 14),
              if (widget.item.description != null &&
                  widget.item.description!.isNotEmpty) ...[
                GlassCard(
                  radius: 22,
                  padding: EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('说明',
                          style:
                              TextStyle(fontSize: 13, color: context.fg(0.55))),
                      SizedBox(height: 8),
                      Text(widget.item.description!,
                          style: TextStyle(
                              fontSize: 15, height: 1.6, color: context.fg(1))),
                    ],
                  ),
                ),
                SizedBox(height: 14),
              ],
              GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('来源',
                            style: TextStyle(
                                fontSize: 13, color: context.fg(0.54))),
                        SizedBox(width: 8),
                        Text(widget.item.sourceApp,
                            style:
                                TextStyle(fontSize: 13, color: context.fg(1))),
                        Spacer(),
                        Text(
                            '置信度 ${(widget.item.confidence * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                                fontSize: 12, color: context.fg(0.6))),
                      ],
                    ),
                    Divider(color: context.fg(0.24), height: 24),
                    Text('原始通知',
                        style: TextStyle(fontSize: 13, color: context.fg(0.5))),
                    SizedBox(height: 6),
                    Text(widget.item.rawText,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: context.fg(0.75))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 标签选择：用户自定义标签（数量多时自动换行）
  Widget _tagCard(BuildContext context) {
    final settings = AppSettings.instance;
    final defaultTag = settings.tagFor(settings.defaultTagId);
    return GlassCard(
      radius: 22,
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('标签',
                  style: TextStyle(fontSize: 13, color: context.fg(0.55))),
              Spacer(),
              Text('识别为日程时默认「${defaultTag.name}」',
                  style: TextStyle(fontSize: 11, color: context.fg(0.4))),
            ],
          ),
          SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final tag in settings.tags) _tagChip(context, tag),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tagChip(BuildContext context, AppTag tag) {
    final color = Color(tag.color);
    final selected = _tagId == tag.id;
    return GestureDetector(
      onTap: () => _setTag(tag.id),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.18) : context.fg(0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? color : context.fg(0.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TagIcon(tag: tag, size: 15),
            SizedBox(width: 6),
            Text(tag.name,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? color : context.fg(0.7))),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.fg(0.7)),
          SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style:
                    TextStyle(fontSize: 15, color: context.fg(1), height: 1.4)),
          ),
        ],
      ),
    );
  }
}

/// 编辑面板的返回值：标题 / 开始时间 / 结束时间 / 地点
class _DetailEditResult {
  final String title;
  final DateTime? startTime;
  final DateTime? endTime;
  final String? location;

  const _DetailEditResult({
    required this.title,
    required this.startTime,
    required this.endTime,
    required this.location,
  });
}

/// 编辑日程：标题 / 地点纯文本输入，时间用「日历日期 + 具体时间」选择
class _DetailEditorSheet extends StatefulWidget {
  final String title;
  final DateTime? startTime;
  final DateTime? endTime;
  final String location;

  const _DetailEditorSheet({
    required this.title,
    required this.startTime,
    required this.endTime,
    required this.location,
  });

  @override
  State<_DetailEditorSheet> createState() => _DetailEditorSheetState();
}

class _DetailEditorSheetState extends State<_DetailEditorSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.title);
  late final TextEditingController _location =
      TextEditingController(text: widget.location);
  late DateTime? _start = widget.startTime;
  late DateTime? _end = widget.endTime;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    super.dispose();
  }

  /// 先选日历日期、再选具体时间；返回 null 表示取消
  Future<DateTime?> _pickDateTime(DateTime? initial) async {
    final now = DateTime.now();
    final base = initial ?? now;
    var initialDate = DateTime(base.year, base.month, base.day);
    final firstDate = DateTime(2000);
    final lastDate = DateTime(2100);
    if (initialDate.isBefore(firstDate)) initialDate = firstDate;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;
    final date = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: '选择日期',
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      helpText: '选择时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _pickStart() async {
    final v = await _pickDateTime(_start);
    if (v == null || !mounted) return;
    setState(() {
      _start = v;
      // 原来有结束时间时，保持「结束 >= 开始」：把早于新开始时间的结束时间清掉
      if (_end != null && _end!.isBefore(v)) _end = null;
      _error = null;
    });
  }

  Future<void> _pickEnd() async {
    final v = await _pickDateTime(_end ?? _start);
    if (v == null || !mounted) return;
    setState(() {
      _end = v;
      _error = null;
    });
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入日程标题');
      return;
    }
    if (_end != null && _start == null) {
      setState(() => _error = '请先设置开始时间');
      return;
    }
    if (_end != null && _start != null && _end!.isBefore(_start!)) {
      setState(() => _error = '结束时间不能早于开始时间');
      return;
    }
    final location = _location.text.trim();
    Navigator.of(context).pop(_DetailEditResult(
      title: title,
      startTime: _start,
      endTime: _end,
      location: location.isEmpty ? null : location,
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              Text('编辑日程',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: context.fg(1))),
              const SizedBox(height: 14),
              _field(
                key: const ValueKey('detail-edit-title'),
                controller: _title,
                hint: '日程标题',
              ),
              const SizedBox(height: 18),
              _sectionLabel('开始时间'),
              const SizedBox(height: 8),
              _timeRow(
                key: const ValueKey('detail-edit-start'),
                value: _start,
                emptyText: '时间待定',
                onPick: _pickStart,
                onClear: _start == null
                    ? null
                    : () => setState(() {
                          _start = null;
                          _end = null;
                          _error = null;
                        }),
              ),
              const SizedBox(height: 12),
              _sectionLabel('结束时间（可留空）'),
              const SizedBox(height: 8),
              _timeRow(
                key: const ValueKey('detail-edit-end'),
                value: _end,
                emptyText: '不设结束时间',
                onPick: _pickEnd,
                onClear:
                    _end == null ? null : () => setState(() => _end = null),
              ),
              const SizedBox(height: 18),
              _sectionLabel('地点'),
              const SizedBox(height: 8),
              _field(
                key: const ValueKey('detail-edit-location'),
                controller: _location,
                hint: '地点（可留空）',
              ),
              const SizedBox(height: 10),
              Text(
                '标题和地点是纯文本；时间先选日历日期，再选具体到分钟的时间。',
                style: TextStyle(
                    fontSize: 11.5, height: 1.5, color: context.fg(0.45)),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFFFF6B6B))),
                ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _sheetButton(
                      '取消',
                      secondary: true,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _sheetButton(
                      '保存',
                      key: const ValueKey('detail-edit-save'),
                      onTap: _save,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(text,
      style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: context.fg(0.55)));

  Widget _field({
    Key? key,
    required TextEditingController controller,
    required String hint,
  }) {
    return TextField(
      key: key,
      controller: controller,
      style: TextStyle(color: context.fg(1), fontSize: 15),
      cursorColor: const Color(0xFF0A84FF),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: context.fg(0.38), fontSize: 14),
        filled: true,
        fillColor: context.fg(0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }

  /// 一行时间：点「选择」走日历 + 时间选择器；已设置时右侧有「清除」
  Widget _timeRow({
    Key? key,
    required DateTime? value,
    required String emptyText,
    required Future<void> Function() onPick,
    required VoidCallback? onClear,
  }) {
    // 整行可点（点「选择」或日期文字都能打开选择器）
    return GestureDetector(
      key: key,
      onTap: onPick,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: context.fg(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.fg(0.1)),
        ),
        child: Row(
          children: [
            Icon(Icons.event_rounded, size: 17, color: context.fg(0.6)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value == null ? emptyText : _dateFmt.format(value),
                style: TextStyle(
                  fontSize: 14,
                  color: value == null ? context.fg(0.4) : context.fg(1),
                ),
              ),
            ),
            if (onClear != null)
              GestureDetector(
                onTap: onClear,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text('清除',
                      style: TextStyle(fontSize: 12.5, color: context.fg(0.5))),
                ),
              ),
            GestureDetector(
              onTap: onPick,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withOpacity(0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text('选择',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0A84FF))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetButton(String label,
      {Key? key, bool secondary = false, VoidCallback? onTap}) {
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
