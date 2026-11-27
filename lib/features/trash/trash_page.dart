import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';
import 'widgets/trash_card.dart';

/// 回收站：主页左下角按钮进入。
///
/// 删掉的日程先进这里（软删除），列表卡片与主页同一套设计语言：
/// · 左滑 / 右滑 → 恢复回主页；
/// · 长按按住 → 红色进度条走满后永久删除（松开取消）。
class TrashPage extends StatefulWidget {
  final ScheduleRepository repository;

  const TrashPage({super.key, required this.repository});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  @override
  void initState() {
    super.initState();
    // 首帧后再读，避免 build 期间触发 notifyListeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.repository.loadTrash();
    });
  }

  Future<void> _restore(ScheduleItem item) async {
    HapticFeedback.mediumImpact();
    await widget.repository.restore(item.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('已恢复「${item.title}」'),
        duration: const Duration(milliseconds: 1500),
      ));
  }

  Future<void> _purge(ScheduleItem item) async {
    await widget.repository.purge(item.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('已永久删除「${item.title}」'),
        duration: const Duration(milliseconds: 1500),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  children: [
                    GlassCard(
                      radius: 18,
                      blur: 14,
                      padding: EdgeInsets.all(9),
                      onTap: () => Navigator.of(context).pop(),
                      child: Icon(Icons.arrow_back_ios_new_rounded,
                          size: 16, color: context.fg(1)),
                    ),
                    SizedBox(width: 14),
                    Text('回收站',
                        style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: context.fg(1))),
                    Spacer(),
                    ListenableBuilder(
                      listenable: widget.repository,
                      builder: (context, _) {
                        final count = widget.repository.trashed.length;
                        return Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: context.fg(0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('$count 项',
                              style: TextStyle(
                                  fontSize: 12.5, color: context.fg(0.75))),
                        );
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  '左右滑动恢复日程 · 长按按住可永久删除',
                  style: TextStyle(fontSize: 12.5, color: context.fg(0.55)),
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.repository,
                  builder: (context, _) {
                    final items = widget.repository.trashed;
                    if (items.isEmpty) return _empty(context);
                    return ListView.builder(
                      physics: BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 40),
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return TrashCard(
                          key: ValueKey('trash-card-${item.id}'),
                          item: item,
                          onRestore: () => _restore(item),
                          onPurge: () => _purge(item),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 32),
          child: GlassCard(
            radius: 26,
            padding: EdgeInsets.all(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delete_sweep_outlined,
                    size: 38, color: context.fg(0.70)),
                SizedBox(height: 14),
                Text('回收站是空的',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: context.fg(1))),
                SizedBox(height: 8),
                Text('在主页删掉的日程会先放到这里，左右滑动就能恢复。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: context.fg(0.65))),
              ],
            ),
          ),
        ),
      );
}
