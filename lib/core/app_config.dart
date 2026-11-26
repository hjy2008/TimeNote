/// 运行时配置
///
/// API Key 通过编译期注入，避免硬编码：
///   flutter run --dart-define=LLM_API_KEY=sk-xxxx
/// 空字符串时，LLM 提取会失败（不影响本地识别与 UI）。
class AppConfig {
  static const String llmApiKey =
      String.fromEnvironment('LLM_API_KEY', defaultValue: '');
}
