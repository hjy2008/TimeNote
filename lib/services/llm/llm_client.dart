import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../data/models/llm_channel.dart';

class LlmException implements Exception {
  final String message;
  LlmException(this.message);
  @override
  String toString() => message;
}

/// 多协议大模型客户端：支持 OpenAI / Anthropic / OpenAI-Responses 三种兼容协议。
/// 由「添加渠道」表单配置，运行时按渠道协议选择对应请求格式。
class LlmClient {
  final LlmChannel channel;
  final http.Client _http;

  LlmClient(this.channel, {http.Client? client})
      : _http = client ?? http.Client();

  Map<String, String> _headers() {
    final h = <String, String>{
      'Content-Type': 'application/json',
      ...channel.headers,
    };
    switch (channel.protocol) {
      case LlmProtocol.openai:
      case LlmProtocol.responses:
        if (channel.apiKey.isNotEmpty) {
          h['Authorization'] = 'Bearer ${channel.apiKey}';
        }
        break;
      case LlmProtocol.anthropic:
        if (channel.apiKey.isNotEmpty) h['x-api-key'] = channel.apiKey;
        h['anthropic-version'] = '2023-06-01';
        break;
    }
    return h;
  }

  /// 拉取可用模型列表
  Future<List<String>> fetchModels() async {
    final uri = Uri.parse('${channel.normalizedBase}/models');
    final resp = await _http.get(uri, headers: _headers());
    if (resp.statusCode != 200) {
      throw LlmException('获取模型失败: HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    final list = (data['data'] ?? data['models'] ?? const []) as List;
    return list.map((e) {
      if (e is Map) return (e['id'] ?? e['name'] ?? e.toString()).toString();
      return e.toString();
    }).toList();
  }

  /// 文本补全，返回模型输出文本
  Future<String> complete({
    required String system,
    required String user,
    String? model,
  }) async {
    final m = model ??
        channel.selectedModel ??
        (channel.models.isNotEmpty ? channel.models.first : '');
    if (m.isEmpty) throw LlmException('未选择模型');
    switch (channel.protocol) {
      case LlmProtocol.openai:
        return _openai(system, user, m);
      case LlmProtocol.anthropic:
        return _anthropic(system, user, m);
      case LlmProtocol.responses:
        return _responses(system, user, m);
    }
  }

  Future<String> _openai(String system, String user, String model) async {
    final resp = await _http.post(
      Uri.parse('${channel.normalizedBase}/chat/completions'),
      headers: _headers(),
      body: jsonEncode({
        'model': model,
        'messages': [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': user},
        ],
        'temperature': 0.1,
      }),
    );
    _ensureOk(resp);
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    return (data['choices'][0]['message']['content'] as String).trim();
  }

  Future<String> _anthropic(String system, String user, String model) async {
    final resp = await _http.post(
      Uri.parse('${channel.normalizedBase}/messages'),
      headers: _headers(),
      body: jsonEncode({
        'model': model,
        'max_tokens': 1024,
        'system': system,
        'messages': [
          {'role': 'user', 'content': user},
        ],
      }),
    );
    _ensureOk(resp);
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    final content = (data['content'] as List).first as Map;
    return (content['text'] as String).trim();
  }

  Future<String> _responses(String system, String user, String model) async {
    final resp = await _http.post(
      Uri.parse('${channel.normalizedBase}/responses'),
      headers: _headers(),
      body: jsonEncode({
        'model': model,
        'instructions': system,
        'input': user,
      }),
    );
    _ensureOk(resp);
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    if (data['output_text'] is String) return (data['output_text'] as String).trim();
    // 兼容 output -> [ { content: [ { text } ] } ]
    final out = data['output'] as List?;
    if (out != null) {
      final buf = StringBuffer();
      for (final item in out) {
        final c = (item is Map) ? item['content'] : null;
        if (c is List) {
          for (final seg in c) {
            if (seg is Map && seg['text'] is String) buf.write(seg['text']);
          }
        }
      }
      return buf.toString().trim();
    }
    return '';
  }

  void _ensureOk(http.Response resp) {
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LlmException('请求失败: HTTP ${resp.statusCode} ${utf8.decode(resp.bodyBytes)}');
    }
  }
}
