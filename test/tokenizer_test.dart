import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/services/classification/bert_tokenizer.dart';

/// 用 Python 参考实现生成的 fixtures 校验 Dart 分词器，确保零样本分类与 sce.py 一致。
/// 运行：flutter test test/tokenizer_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BERT 分词器输出与 Python 基准逐位一致', () async {
    final tokenizer = await BertTokenizer.load(asset: 'assets/models/vocab.txt');
    final raw =
        await File('test/fixtures/tokenizer_cases.json').readAsString();
    final cases = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);

    for (final c in cases) {
      final enc = tokenizer.encodePair(
        c['text'] as String,
        c['label'] as String,
        maxLength: 128,
      );
      final expectedIds = (c['input_ids'] as List).cast<int>();
      final expectedTypes = (c['token_type_ids'] as List).cast<int>();
      expect(enc.inputIds, equals(expectedIds),
          reason: 'input_ids 不一致: ${c['text']} / ${c['label']}');
      expect(enc.tokenTypeIds, equals(expectedTypes),
          reason: 'token_type_ids 不一致: ${c['text']} / ${c['label']}');
    }
  });
}
