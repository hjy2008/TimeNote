import '../../core/constants.dart';

/// Tier1 关键词预过滤结果
class KeywordFilterResult {
  /// true 表示直接判为非日程，跳过 Tier2 模型（省电）
  final bool reject;

  /// 命中日程关键词，可作为优先级/置信度的辅助信号
  final bool boost;

  const KeywordFilterResult({required this.reject, required this.boost});
}

/// Tier1 关键词预过滤（≈0 成本，先拦掉大量无关通知）
class KeywordFilter {
  const KeywordFilter();

  KeywordFilterResult evaluate(String text) {
    for (final k in AppConstants.blacklistKeywords) {
      if (text.contains(k)) {
        return const KeywordFilterResult(reject: true, boost: false);
      }
    }
    final boost = AppConstants.scheduleKeywords.any(text.contains);
    return KeywordFilterResult(reject: false, boost: boost);
  }
}
