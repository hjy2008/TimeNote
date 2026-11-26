import 'dart:convert';

/// 兼容协议
enum LlmProtocol { openai, anthropic, responses }

extension LlmProtocolX on LlmProtocol {
  String get label => switch (this) {
        LlmProtocol.openai => 'OpenAI',
        LlmProtocol.anthropic => 'Anthropic',
        LlmProtocol.responses => 'Responses',
      };
  String get id => name;
  static LlmProtocol parse(String? s) => LlmProtocol.values.firstWhere(
        (e) => e.name == s,
        orElse: () => LlmProtocol.openai,
      );
}

/// 一个自定义大模型渠道（对齐「添加渠道」表单）
class LlmChannel {
  final String id;
  final String name;
  final LlmProtocol protocol;
  final String baseUrl;
  final String apiKey;

  /// 自定义请求头（可选）
  final Map<String, String> headers;

  /// 可用模型列表
  final List<String> models;

  /// 当前选用的模型
  final String? selectedModel;

  const LlmChannel({
    required this.id,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    required this.apiKey,
    this.headers = const {},
    this.models = const [],
    this.selectedModel,
  });

  LlmChannel copyWith({
    String? name,
    LlmProtocol? protocol,
    String? baseUrl,
    String? apiKey,
    Map<String, String>? headers,
    List<String>? models,
    String? selectedModel,
  }) =>
      LlmChannel(
        id: id,
        name: name ?? this.name,
        protocol: protocol ?? this.protocol,
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        headers: headers ?? this.headers,
        models: models ?? this.models,
        selectedModel: selectedModel ?? this.selectedModel,
      );

  /// 归一化后的基址（去掉末尾斜杠）
  String get normalizedBase {
    var u = baseUrl.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'base_url': baseUrl,
        'api_key': apiKey,
        'headers': jsonEncode(headers),
        'models': jsonEncode(models),
        'selected_model': selectedModel,
      };

  factory LlmChannel.fromMap(Map<String, dynamic> m) => LlmChannel(
        id: m['id'] as String,
        name: (m['name'] ?? '') as String,
        protocol: LlmProtocolX.parse(m['protocol'] as String?),
        baseUrl: (m['base_url'] ?? '') as String,
        apiKey: (m['api_key'] ?? '') as String,
        headers: (jsonDecode((m['headers'] as String?) ?? '{}') as Map)
            .cast<String, String>(),
        models: ((jsonDecode((m['models'] as String?) ?? '[]') as List))
            .map((e) => e.toString())
            .toList(),
        selectedModel: m['selected_model'] as String?,
      );
}
