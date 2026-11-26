import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:onnxruntime/onnxruntime.dart';

import '../../core/constants.dart';
import 'bert_tokenizer.dart';

/// 零样本分类结果
class ZeroShotResult {
  /// 是否为日程（labels[0] 得分 ≥ 阈值）
  final bool isSchedule;

  /// 「日程」的置信度 0~1
  final double score;

  const ZeroShotResult({required this.isSchedule, required this.score});
}

/// Tier2 端侧零样本分类器
///
/// 用 structbert-tiny(ONNX) 做自然语言推理：
///   对每个候选 label 构造 (text, label) 句对 → 取 entailment logit → 在 label 维 softmax
/// 与 sce.py 的 modelscope ZeroShotClassificationPipeline 完全一致，仅把执行引擎换成 ONNX Runtime。
class ZeroShotClassifier {
  final BertTokenizer _tokenizer;
  final OrtSession _session;
  final OrtEnv _env;

  ZeroShotClassifier._(this._env, this._session, this._tokenizer);

  static ZeroShotClassifier? _instance;

  static Future<ZeroShotClassifier> load() async {
    if (_instance != null) return _instance!;
    final env = OrtEnv.instance;
    env.init();
    final modelBytes = await rootBundle.load(AppConstants.onnxModelAsset);
    final opts = OrtSessionOptions();
    final session = OrtSession.fromBuffer(
      (modelBytes).buffer.asUint8List(),
      opts,
    );
    final tokenizer = await BertTokenizer.load(asset: AppConstants.vocabAsset);
    _instance = ZeroShotClassifier._(env, session, tokenizer);
    return _instance!;
  }

  /// 对一条文本做零样本分类
  Future<ZeroShotResult> classify(String text) async {
    final labels = AppConstants.labels;
    // 对每个 label 构造句对并单独推理（也可 batch，这里保持简单清晰）
    final entailLogits = <double>[];
    for (final label in labels) {
      final enc = _tokenizer.encodePair(text, label, maxLength: AppConstants.maxSeqLen);
      entailLogits.add(await _runEntailment(enc));
    }
    // 在 label 维度做 softmax
    final scores = _softmax(entailLogits);
    final scheduleScore = scores[0]; // labels[0] == '日程'
    return ZeroShotResult(
      isSchedule: labels[0] == '日程' && scheduleScore >= AppConstants.scheduleThreshold,
      score: scheduleScore,
    );
  }

  Future<double> _runEntailment(BertInput enc) async {
    final len = enc.inputIds.length;
    final inputIds = OrtValueTensor.createTensorWithDataList(
      [Int64List.fromList(enc.inputIds)], [1, len]);
    final attn = OrtValueTensor.createTensorWithDataList(
      [Int64List.fromList(enc.attentionMask)], [1, len]);
    final tokenType = OrtValueTensor.createTensorWithDataList(
      [Int64List.fromList(enc.tokenTypeIds)], [1, len]);

    final inputs = {
      'input_ids': inputIds,
      'attention_mask': attn,
      'token_type_ids': tokenType,
    };
    final runOptions = OrtRunOptions();
    final outputs = await _session.runAsync(runOptions, inputs) ?? <OrtValue?>[];
    // outputs[0].value 形状为 [batch=1, 3] -> [[logit0, logit1, logit2]]
    final out = outputs[0]!.value as List;
    final row = out.first as List;
    final entail = (row[AppConstants.entailmentIndex] as num).toDouble();

    // 释放
    inputIds.release();
    attn.release();
    tokenType.release();
    runOptions.release();
    for (final o in outputs) {
      o?.release();
    }
    return entail;
  }

  static List<double> _softmax(List<double> xs) {
    final m = xs.reduce((a, b) => a > b ? a : b);
    final exps = xs.map((x) => _exp(x - m)).toList();
    final sum = exps.reduce((a, b) => a + b);
    return exps.map((e) => e / sum).toList();
  }

  static double _exp(double x) {
    // dart:math exp 的轻封装（避免额外 import 别名冲突）
    var term = 1.0, sum = 1.0;
    for (var i = 1; i < 30; i++) {
      term *= x / i;
      sum += term;
    }
    return sum;
  }

  void dispose() {
    _session.release();
  }
}
