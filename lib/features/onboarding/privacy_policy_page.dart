import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';

/// 隐私政策页。
///
/// - 首次启动（[firstRun] = true）：在「使用指引」之前展示，必须点
///   「同意并继续」才进入 App；「不同意，退出」直接退出 App。
/// - 设置 → 关于 → 隐私政策（[firstRun] = false）：只读回看，顶部返回。
///
/// 同意状态由 [AppSettings.acceptPrivacy] 写入 SQLite（`privacy_accepted`），
/// 之后启动不再打断。
class PrivacyPolicyPage extends StatelessWidget {
  /// 是否首次启动（显示「同意并继续 / 不同意，退出」）
  final bool firstRun;

  /// 测试可注入：点「不同意」时的退出动作（默认真退出 App）
  final VoidCallback? onDecline;

  const PrivacyPolicyPage({
    super.key,
    this.firstRun = true,
    this.onDecline,
  });

  void _agree() {
    HapticFeedback.selectionClick();
    AppSettings.instance.acceptPrivacy();
  }

  void _decline() {
    HapticFeedback.selectionClick();
    final custom = onDecline;
    if (custom != null) {
      custom();
      return;
    }
    SystemNavigator.pop(); // 不同意就退出 App，不采集任何数据
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 2, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _intro(context),
                      for (final s in _sections) ...[
                        const SizedBox(height: 20),
                        _section(context, s),
                      ],
                      const SizedBox(height: 18),
                      Text('继续使用即表示你已阅读并同意本隐私政策。',
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: context.fg(0.45))),
                    ],
                  ),
                ),
              ),
              _bottomBar(context),
            ],
          ),
        ),
      ),
    );
  }

  // ── 顶部：返回（回看时）/ 居中标题 ──

  Widget _topBar(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
        child: Row(
          children: [
            if (firstRun)
              const SizedBox(width: 38)
            else
              GlassCard(
                radius: 18,
                blur: 14,
                padding: const EdgeInsets.all(9),
                onTap: () => Navigator.of(context).pop(),
                child: Icon(Icons.arrow_back_ios_new_rounded,
                    size: 16, color: context.fg(1)),
              ),
            const Spacer(),
            Text('隐私政策',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.fg(1))),
            const Spacer(),
            const SizedBox(width: 38),
          ],
        ),
      );

  // ── 开头：应用名 + 生效日期 + 一句话摘要 ──

  Widget _intro(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('时笺 TimeNote',
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: context.fg(1))),
          const SizedBox(height: 6),
          Text('生效日期：2026 年 11 月 29 日 · 适用版本：2.17.0 及之后',
              style: TextStyle(
                  fontSize: 12.5, height: 1.5, color: context.fg(0.5))),
          const SizedBox(height: 12),
          Text(
            '我们会尽量少地处理你的信息：一切判断都在手机本地完成；'
            '只有你配置了大模型渠道、且通知被判定为日程时，'
            '该条通知的文本才会发往你自己填写的服务。',
            style: TextStyle(
                fontSize: 13.5, height: 1.7, color: context.fg(0.78)),
          ),
        ],
      );

  Widget _section(BuildContext context, _Section s) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.title,
              style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: context.fg(0.92))),
          const SizedBox(height: 8),
          for (final p in s.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(p,
                  style: TextStyle(
                      fontSize: 13, height: 1.65, color: context.fg(0.72))),
            ),
        ],
      );

  // ── 底部按钮 ──

  Widget _bottomBar(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final accentAlt = Theme.of(context).colorScheme.secondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
      child: Column(
        children: [
          SizedBox(
            height: 52,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [accent, accentAlt]),
                boxShadow: [
                  BoxShadow(
                    color: accent.withOpacity(0.32),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: ValueKey(firstRun ? 'privacy-agree' : 'privacy-close'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: firstRun
                      ? _agree
                      : () {
                          HapticFeedback.selectionClick();
                          Navigator.of(context).pop();
                        },
                  child: Center(
                    child: Text(
                      firstRun ? '同意并继续' : '我已了解',
                      style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (firstRun)
            GestureDetector(
              key: const ValueKey('privacy-decline'),
              behavior: HitTestBehavior.opaque,
              onTap: _decline,
              child: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 2),
                child: Text('不同意，退出',
                    style: TextStyle(fontSize: 13, color: context.fg(0.55))),
              ),
            ),
        ],
      ),
    );
  }
}

class _Section {
  final String title;
  final List<String> paragraphs;
  const _Section(this.title, this.paragraphs);
}

/// 政策正文（改文案只动这里）
const List<_Section> _sections = [
  _Section('一、我们处理哪些信息', [
    '1. 通知内容：在你授权「通知使用权」后，App 读取手机收到的通知'
        '（应用名、标题、正文），用于判断它是不是日程。',
    '2. 日程数据：判断为日程后提取的标题、时间、地点、说明，'
        '以及你手动添加、编辑的内容和标签。',
    '3. 配置数据：大模型渠道（Base URL、API Key、自定义请求头、模型名）、'
        '主题 / 筛选 / 标签等设置、自定义标签图标图片。',
    '4. 运行日志：最近约 200 条处理记录（收到了什么通知、判定结果、'
        '提取失败原因），只保存在内存中，退出 App 后会清空。',
    '5. 不收集：精确位置、通讯录、短信、通话记录、相册内容'
        '（仅当你主动为标签选择图片时，读取你挑中的那一张）；'
        '不读取 IMEI / MAC / 广告标识；没有广告、统计分析、崩溃上报 SDK；'
        '没有自建服务器。',
  ]),
  _Section('二、数据怎么处理', [
    '1. 全部在手机本地处理：通知先经过本地关键词规则过滤，'
        '再由手机上的离线模型（ONNX）判断是否为日程，整个过程不联网。',
    '2. 唯一的外发场景：只有「判定为日程」且你已配置大模型渠道时，'
        'App 才会把该通知文本（来源、标题、正文）发送到'
        '你自己填写的第三方大模型服务或网关，用于提取结构化信息。'
        '不配置渠道就不会有任何外发。该第三方服务的处理行为受其自身'
        '隐私政策约束，请只使用你信任的服务；你可以随时在'
        '「设置 → 大模型渠道」删除渠道。',
    '3. 自动更新检查：每次启动向 GitHub（经 gh-proxy.org 镜像加速）'
        '查询最新版本号，只用于提示升级，不携带任何通知、日程或 Key；'
        '下载更新时只请求安装包文件本身。',
    '4. 意见反馈：点按后跳转到你的邮件 App，内容由你自己确认后发送。',
  ]),
  _Section('三、数据存在哪里', [
    '1. 日程、渠道配置（含 API Key）、设置：保存在本机 SQLite 数据库和'
        'App 私有目录中，卸载 App 或清除应用数据即删除。',
    '2. 自定义标签图标：保存在 App 私有目录，删除对应标签时一并删除。',
    '3. API Key 以明文保存在应用私有数据库中（Android 上其它应用无法'
        '直接读取）；请不要把含 Key 的数据库或备份文件分享给他人。',
    '4. App 没有账号系统，不会上传或备份到云端。',
  ]),
  _Section('四、权限用途', [
    '· 通知使用权：读取通知判断日程（核心功能，可随时在系统设置中关闭）',
    '· 发送通知：发送「成功添加日程 / 提取失败」提醒和后台常驻提醒',
    '· 忽略电池优化：保证后台通知监听不被系统休眠杀掉',
    '· 安装未知应用：App 内自动更新下载完成后拉起系统安装器',
    '· 前台服务 / 开机自启：后台常驻与监听自愈，保证不漏通知',
  ]),
  _Section('五、数据删除与保留', [
    '1. 日程删除后进入回收站，可恢复；在回收站长按可永久删除，'
        '删除后不可恢复。',
    '2. 运行日志可随时在设置中清空，退出 App 也会自动清空。',
    '3. 卸载 App 或在系统设置里「清除数据」会删除全部本地数据'
        '（含标签图片和渠道 Key）。',
    '4. 由于数据不经过服务器，App 无法远程删除你设备上的数据。',
  ]),
  _Section('六、儿童', [
    '本 App 不是面向儿童的产品，不会有意收集儿童个人信息。',
  ]),
  _Section('七、政策更新', [
    '政策变更会随 App 新版本发布并在首次启动页展示；'
        '如有重大变更，会再次征求你的同意。',
  ]),
  _Section('八、联系我们', [
    '对隐私有疑问，或想了解 / 删除本机数据：timenote@hjylock.top，'
        '或在 https://github.com/hjy2008/TimeNote/issues 提 issue。',
  ]),
];
