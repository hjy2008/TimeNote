import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_settings.dart';
import '../../core/tags/app_tag.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/theme/tag_icon.dart';
import '../../data/repositories/schedule_repository.dart';

/// 标签设置：增删标签、改名、换颜色、换图标（内置图标 / 相册图片）、设默认标签。
///
/// 标签数据存在 [AppSettings]（SQLite settings 表 JSON），日程只存 tagId；
/// 删除标签时把该标签下的日程改到默认标签，并清理自定义图片文件。
class TagSettingsPage extends StatefulWidget {
  final ScheduleRepository? repository;

  /// 测试可注入：从相册选图，返回图片路径（null = 取消）
  final Future<String?> Function()? pickImage;

  TagSettingsPage({super.key, this.repository, this.pickImage});

  @override
  State<TagSettingsPage> createState() => _TagSettingsPageState();
}

/// 编辑面板的返回值：标签本身 + 是否要设为默认
class _TagEditResult {
  final AppTag tag;
  final bool makeDefault;
  const _TagEditResult(this.tag, this.makeDefault);
}

class _TagSettingsPageState extends State<TagSettingsPage> {
  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final settings = AppSettings.instance;
              // 长按整行可拖动排序；顺序即日程页标签过滤 / 长按菜单 / 详情页
              // 标签的展示顺序（都直接遍历 AppSettings.tags）。
              return ReorderableListView.builder(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 40),
                buildDefaultDragHandles: false,
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _topBar(context),
                    SizedBox(height: 16),
                    Text(
                      '长按标签可拖动调整顺序；日程页的标签过滤按同一顺序排列。'
                      '长按日程卡片可快速切换标签，新识别的日程默认使用「默认标签」。',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 16),
                  ],
                ),
                footer: Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _actionButton(
                        '新增标签', () => _openEditor(context, null)),
                  ),
                ),
                itemCount: settings.tags.length,
                onReorder: (oldIndex, newIndex) {
                  HapticFeedback.mediumImpact();
                  settings.reorderTags(oldIndex, newIndex);
                },
                itemBuilder: (context, i) {
                  final tag = settings.tags[i];
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey('tag-row-${tag.id}'),
                    index: i,
                    child: _tagRow(context, tag, settings),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) => Row(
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
          Text('标签', style: TextStyle(fontSize: 16, color: context.fg(0.8))),
        ],
      );

  Widget _tagRow(BuildContext context, AppTag tag, AppSettings settings) {
    final isDefault = tag.id == settings.defaultTagId;
    final color = Color(tag.color);
    final canDelete = settings.tags.length > 1;
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 18,
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => _openEditor(context, tag),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.45)),
              ),
              child: Center(child: TagIcon(tag: tag, size: 20)),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tag.name,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: context.fg(1))),
                  SizedBox(height: 2),
                  Text(isDefault ? '默认标签' : '点击编辑名称 / 颜色 / 图标',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: isDefault ? color : context.fg(0.45))),
                ],
              ),
            ),
            // 长按整行即可拖动；这个图标只是提示「可排序」，不单独响应手势
            Icon(Icons.drag_handle_rounded,
                size: 19, color: context.fg(0.3)),
            SizedBox(width: 2),
            GestureDetector(
              onTap: canDelete ? () => _confirmDelete(context, tag) : null,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.delete_outline_rounded,
                    size: 19,
                    color: context.fg(canDelete ? 0.55 : 0.22)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, AppTag? tag) async {
    final settings = AppSettings.instance;
    final result = await showModalBottomSheet<_TagEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TagEditorSheet(
        tag: tag,
        isDefault: tag != null && tag.id == settings.defaultTagId,
        pickImage: widget.pickImage ?? TagIconPicker.pickImage,
      ),
    );
    if (result == null || !mounted) return;
    final old = tag == null ? null : settings.tagById(tag.id);
    if (tag == null) {
      await settings.addTag(result.tag);
    } else {
      await settings.updateTag(result.tag);
    }
    if (result.makeDefault) {
      await settings.setDefaultTag(result.tag.id);
    }
    final oldPath = old?.imagePath;
    if (oldPath != null &&
        oldPath.isNotEmpty &&
        oldPath != result.tag.imagePath) {
      await _deleteQuietly(oldPath);
    }
  }

  Future<void> _confirmDelete(BuildContext context, AppTag tag) async {
    final settings = AppSettings.instance;
    if (settings.tags.length <= 1) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.palette.panelFill,
        title: Text('删除标签「${tag.name}」？'),
        content: const Text('该标签下的日程会改用默认标签，日程本身不会删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('删除',
                style: TextStyle(color: Color(0xFFFF3B30))),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    HapticFeedback.mediumImpact();
    final removed = await settings.removeTag(tag.id);
    if (removed == null) return;
    final repo = widget.repository;
    if (repo != null) {
      await repo.reassignTag(removed.id, settings.defaultTagId);
    }
    final path = removed.imagePath;
    if (path != null && path.isNotEmpty) await _deleteQuietly(path);
  }

  static Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 图片清理失败不影响标签操作
    }
  }

  Widget _actionButton(String label, VoidCallback onTap) => GlassCard(
        radius: 14,
        tint: 0.28,
        blur: 10,
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        onTap: onTap,
        child: Text(label,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: context.fg(1))),
      );
}

/// 新建 / 编辑标签的底部面板
class _TagEditorSheet extends StatefulWidget {
  final AppTag? tag;
  final bool isDefault;
  final Future<String?> Function() pickImage;

  const _TagEditorSheet({
    required this.tag,
    required this.isDefault,
    required this.pickImage,
  });

  @override
  State<_TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends State<_TagEditorSheet> {
  late final TextEditingController _name;
  late int _color;
  late String _icon;
  String? _imagePath;
  late bool _makeDefault;
  String? _error;

  bool get _isNew => widget.tag == null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.tag?.name ?? '');
    _color = widget.tag?.color ?? TagIcons.colorPresets[6];
    _icon = widget.tag?.icon ?? TagIcons.defaultKey;
    _imagePath = widget.tag?.imagePath;
    _makeDefault = widget.isDefault;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final path = await widget.pickImage();
    if (path == null || path.isEmpty || !mounted) return;
    setState(() => _imagePath = path);
  }

  void _selectIcon(String key) {
    setState(() {
      _icon = key;
      _imagePath = null; // 选内置图标 = 放弃自定义图片
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (!TagCatalog.isValidName(name)) {
      setState(() => _error = '请输入 1~10 个字的标签名');
      return;
    }
    Navigator.of(context).pop(_TagEditResult(
      AppTag(
        id: widget.tag?.id ??
            'tag_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        color: _color,
        icon: _icon,
        imagePath: _imagePath,
      ),
      _makeDefault,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = Color(_color);
    return Container(
      decoration: BoxDecoration(
        color: palette.panelFill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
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
              Text(_isNew ? '新建标签' : '编辑标签',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: context.fg(1))),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                maxLength: 10,
                autofocus: _isNew,
                style: TextStyle(color: context.fg(1), fontSize: 15),
                cursorColor: const Color(0xFF0A84FF),
                decoration: InputDecoration(
                  hintText: '标签名称（最多 10 个字）',
                  hintStyle:
                      TextStyle(color: context.fg(0.38), fontSize: 14),
                  counterText: '',
                  filled: true,
                  fillColor: context.fg(0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_error!,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFFFF6B6B))),
                ),
              const SizedBox(height: 16),
              _label('颜色'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final c in TagIcons.colorPresets) _colorDot(c),
                ],
              ),
              const SizedBox(height: 18),
              _label('图标'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  _imageTile(),
                  for (final key in TagIcons.builtinOrder) _iconTile(key),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.image_outlined,
                      size: 14, color: context.fg(0.45)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '点「图片」可从相册选一张图当图标；点内置图标会清除图片。',
                      style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: context.fg(0.45)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 整行可点：点文字或开关都能切换（测试 / 小屏也更好点）
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _makeDefault = !_makeDefault),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('设为默认标签',
                          style: TextStyle(
                              fontSize: 14, color: context.fg(0.9))),
                    ),
                    Switch(
                      value: _makeDefault,
                      onChanged: (v) => setState(() => _makeDefault = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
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
                    child: _sheetButton('保存', onTap: _save, color: color),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: context.fg(0.55)));

  Widget _colorDot(int c) {
    final selected = c == _color;
    return GestureDetector(
      onTap: () => setState(() => _color = c),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Color(c),
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? context.fg(1) : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
            : null,
      ),
    );
  }

  Widget _iconTile(String key) {
    final selected = _imagePath == null && _icon == key;
    final color = Color(_color);
    return GestureDetector(
      onTap: () => _selectIcon(key),
      child: Container(
        width: 45,
        height: 45,
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.18) : context.fg(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: selected ? color : context.fg(0.12),
              width: selected ? 1.6 : 1),
        ),
        child: Icon(TagIcons.dataOf(key),
            size: 20, color: selected ? color : context.fg(0.7)),
      ),
    );
  }

  /// 自定义图片：点击选图；有图时右上角小叉清除
  Widget _imageTile() {
    final selected = _imagePath != null && _imagePath!.isNotEmpty;
    final color = Color(_color);
    return GestureDetector(
      onTap: _pickImage,
      child: Container(
        width: 45,
        height: 45,
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.18) : context.fg(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: selected ? color : context.fg(0.12),
              width: selected ? 1.6 : 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: selected
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      File(_imagePath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                          Icons.broken_image_outlined,
                          size: 18,
                          color: context.fg(0.5)),
                    ),
                    Positioned(
                      right: 1,
                      top: 1,
                      child: GestureDetector(
                        onTap: () => setState(() => _imagePath = null),
                        child: Container(
                          padding: const EdgeInsets.all(1),
                          decoration: const BoxDecoration(
                              color: Colors.black54, shape: BoxShape.circle),
                          child: const Icon(Icons.close_rounded,
                              size: 11, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                )
              : Icon(Icons.add_photo_alternate_outlined,
                  size: 20, color: context.fg(0.6)),
        ),
      ),
    );
  }

  Widget _sheetButton(String label,
      {bool secondary = false,
      VoidCallback? onTap,
      Color? color}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: secondary ? context.fg(0.08) : (color ?? const Color(0xFF0A84FF)),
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
