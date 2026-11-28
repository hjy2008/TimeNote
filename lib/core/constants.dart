/// 全局常量配置
class AppConstants {
  AppConstants._();

  // ── 应用信息 ──
  static const String appName = '时笺';
  /// 发布版本（与 pubspec.yaml 的 version 同步更新；关于页展示用）
  static const String appVersion = '2.16.2';

  // ── 应用更新（GitHub Release + gh-proxy 镜像）──
  /// 应用包名（与 android build.gradle.kts 的 applicationId 一致，用于校验下载的 APK）
  static const String appPackageName = 'com.example.tasks_flutter';
  /// 发布仓库：owner/repo
  static const String githubRepo = 'hjy2008/TimeNote';
  /// GitHub 加速镜像前缀（下载 release 资产/接口时拼在前面）
  static const String updateProxyPrefix = 'https://gh-proxy.org/';
  /// 最新 Release 的 API 地址
  static const String latestReleaseApi =
      'https://api.github.com/repos/$githubRepo/releases/latest';
  /// 发布页（兜底：下载失败时手动打开）
  static const String releasesPage =
      'https://github.com/$githubRepo/releases/latest';
  /// 仓库主页（关于页「GitHub 地址」点按打开）
  static const String repoPage = 'https://github.com/$githubRepo';

  // ── 意见反馈 ──
  /// 反馈邮箱（关于页「意见反馈」点按自动跳到邮件 App 的写邮件界面）
  static const String feedbackEmail = 'timenote@hjylock.top';
  /// 反馈邮件默认标题
  static const String feedbackSubject = '时笺意见反馈';
  /// 安装包统一命名：tasks-shijian-<version>.apk
  static const String apkAssetPrefix = 'tasks-shijian-';

  // ── 模型资源 ──
  static const String onnxModelAsset = 'assets/models/structbert_zeroshot.onnx';
  static const String vocabAsset = 'assets/models/vocab.txt';

  // ── 分类参数（与 sce.py 保持一致）──
  /// 零样本候选标签，顺序与 sce.py 相同：index0=日程
  static const List<String> labels = ['日程', '非日程'];

  /// 判定阈值：labels[0]=='日程' 且 score >= 0.7 才算日程
  static const double scheduleThreshold = 0.7;

  /// hypothesis 模板，默认 '{}' 即 hypothesis 就是 label 本身（复刻 modelscope 默认）
  static const String hypothesisTemplate = '{}';

  /// 分词最大长度
  static const int maxSeqLen = 128;

  /// NLI 三分类中 entailment 的索引（0=entailment,1=neutral,2=contradiction）
  static const int entailmentIndex = 0;

  // ── Tier1 关键词预过滤 ──
  /// 命中即直接判为「非日程」，跳过模型（省电）
  static const List<String> blacklistKeywords = [
    '游戏', '体力', '签到奖励', '限时礼包', '首充', '抽卡', '皮肤',
    '拼多多', '淘宝', '优惠券', '秒杀', '直播', '加油', '话费',
  ];

  /// 白名单强信号，命中可提高优先级（但仍交由模型判定）
  static const List<String> scheduleKeywords = [
    '时间', '地点', '截止', '日期', '会议', '考试', '活动', '报名',
    '签到', '讲座', '面试', '开会', '提醒', '截止时间', '开展', '举行',
    '报到', '领取', '地点：', '截止日期',
  ];

  // ── LLM 提取 ──
  static const String llmApiEndpoint = 'https://api.deepseek.com/v1/chat/completions';
  static const String llmModel = 'deepseek-chat';
}
