import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// BERT 分词器（BasicTokenizer + WordPiece），纯 Dart 移植。
///
/// 复刻 transformers `BertTokenizer(do_lower_case=true)` 的行为：
/// 中文逐字切分、中文/英文标点独立成词、英文小写、WordPiece 最长匹配。
/// 该算法已用 Python 参考实现对齐，并提供了 test/fixtures/tokenizer_cases.json 供单元测试。
/// 分词结果正确性直接决定零样本分类与 sce.py 是否一致，改动时请跑 `flutter test`。
class BertTokenizer {
  final Map<String, int> _vocab;
  final int _cls;
  final int _sep;
  final int _unk;
  final int _pad;

  BertTokenizer._(this._vocab, this._cls, this._sep, this._unk, this._pad);

  static BertTokenizer? _instance;

  /// 从 assets 加载并缓存
  static Future<BertTokenizer> load({String asset = 'assets/models/vocab.txt'}) async {
    if (_instance != null) return _instance!;
    final raw = await rootBundle.loadString(asset);
    final vocab = <String, int>{};
    var idx = 0;
    for (final line in const LineSplitter().convert(raw)) {
      if (line.isEmpty && idx != 0) continue;
      vocab[line] = idx++;
    }
    _instance = BertTokenizer._(
      vocab,
      vocab['[CLS]']!,
      vocab['[SEP]']!,
      vocab['[UNK]']!,
      vocab['[PAD]'] ?? 0,
    );
    return _instance!;
  }

  /// 编码一对句子，返回 input_ids / token_type_ids / attention_mask
  BertInput encodePair(String textA, String textB, {int maxLength = 128}) {
    final a = _basic(textA);
    final b = _basic(textB);
    // 预留 [CLS] [SEP] ... [SEP]
    var tokensA = a;
    var tokensB = b;
    // 截断策略 only_first：优先截断 A，长度控制在 maxLength-2
    final budget = maxLength - 2;
    if (tokensA.length + tokensB.length > budget) {
      var remain = budget - tokensB.length;
      if (remain < 0) {
        tokensB = tokensB.sublist(0, budget);
        remain = 0;
      }
      tokensA = tokensA.length <= remain ? tokensA : tokensA.sublist(0, remain);
    }
    final ids = <int>[_cls];
    final tt = <int>[0];
    for (final t in tokensA) {
      ids.add(_vocab[t] ?? _unk);
      tt.add(0);
    }
    ids.add(_sep);
    tt.add(0);
    for (final t in tokensB) {
      ids.add(_vocab[t] ?? _unk);
      tt.add(1);
    }
    ids.add(_sep);
    tt.add(1);
    return BertInput(
      inputIds: ids,
      tokenTypeIds: tt,
      attentionMask: List<int>.filled(ids.length, 1),
    );
  }

  // ── 内部: BasicTokenizer ──
  List<String> _basic(String text) {
    final cleaned = _cleanText(text);
    final spaced = _tokenizeChineseChars(cleaned);
    final out = <String>[];
    for (final tok in spaced.split(RegExp(r'\s+'))) {
      if (tok.isEmpty) continue;
      final lower = tok.toLowerCase();
      for (final p in _splitOnPunc(lower)) {
        out.addAll(_wordPiece(p));
      }
    }
    return out;
  }

  String _cleanText(String t) {
    final buf = StringBuffer();
    for (final r in t.runes) {
      if (r == 0 || r == 0xFFFD) continue;
      if (r == 0x09 || r == 0x0A || r == 0x0D || r == 0x20) {
        buf.write(' ');
        continue;
      }
      // 控制字符 / 格式字符（近似处理）
      if ((r < 0x20) || (r >= 0x7F && r <= 0x9F)) continue;
      if (r == 0x200B || (r >= 0x200C && r <= 0x200F) || r == 0xFEFF) continue;
      buf.writeCharCode(r);
    }
    return buf.toString();
  }

  String _tokenizeChineseChars(String t) {
    final buf = StringBuffer();
    for (final r in t.runes) {
      if (_isCjk(r)) {
        buf.write(' ');
        buf.writeCharCode(r);
        buf.write(' ');
      } else {
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }

  List<String> _splitOnPunc(String tok) {
    final out = <String>[];
    final cur = StringBuffer();
    for (final r in tok.runes) {
      if (_isPunctuation(r)) {
        if (cur.isNotEmpty) {
          out.add(cur.toString());
          cur.clear();
        }
        out.add(String.fromCharCode(r));
      } else {
        cur.writeCharCode(r);
      }
    }
    if (cur.isNotEmpty) out.add(cur.toString());
    return out;
  }

  List<String> _wordPiece(String tok) {
    if (tok.runes.length > 100) return ['[UNK]'];
    final chars = tok.runes.toList();
    final out = <String>[];
    var start = 0;
    while (start < chars.length) {
      var end = chars.length;
      String? cur;
      while (start < end) {
        var sub = String.fromCharCodes(chars.sublist(start, end));
        if (start > 0) sub = '##$sub';
        if (_vocab.containsKey(sub)) {
          cur = sub;
          break;
        }
        end--;
      }
      if (cur == null) return ['[UNK]'];
      out.add(cur);
      start = end;
    }
    return out;
  }

  // ── Unicode 分类（Dart 无 unicodedata，用区间近似，已覆盖中日韩常用标点）──
  static bool _isCjk(int cp) =>
      (cp >= 0x4E00 && cp <= 0x9FFF) ||
      (cp >= 0x3400 && cp <= 0x4DBF) ||
      (cp >= 0x20000 && cp <= 0x2A6DF) ||
      (cp >= 0x2A700 && cp <= 0x2B73F) ||
      (cp >= 0x2B740 && cp <= 0x2B81F) ||
      (cp >= 0x2B820 && cp <= 0x2CEAF) ||
      (cp >= 0xF900 && cp <= 0xFAFF) ||
      (cp >= 0x2F800 && cp <= 0x2FA1F);

  static bool _isPunctuation(int cp) {
    if ((cp >= 33 && cp <= 47) ||
        (cp >= 58 && cp <= 64) ||
        (cp >= 91 && cp <= 96) ||
        (cp >= 123 && cp <= 126)) return true;
    if (cp >= 0xA1 && cp <= 0xBF) return true; // 含 · 等 Latin-1 标点
    if (cp >= 0x2000 && cp <= 0x206F) return true; // 通用标点
    if (cp >= 0x3000 && cp <= 0x303F) return true; // CJK 标点（。、等）
    if ((cp >= 0xFE10 && cp <= 0xFE1F) ||
        (cp >= 0xFE30 && cp <= 0xFE4F) ||
        (cp >= 0xFE50 && cp <= 0xFE6F)) return true;
    if ((cp >= 0xFF01 && cp <= 0xFF0F) ||
        (cp >= 0xFF1A && cp <= 0xFF20) ||
        (cp >= 0xFF3B && cp <= 0xFF40) ||
        (cp >= 0xFF5B && cp <= 0xFF65)) return true; // 全角标点
    return false;
  }
}

/// 分词结果
class BertInput {
  final List<int> inputIds;
  final List<int> tokenTypeIds;
  final List<int> attentionMask;
  const BertInput({
    required this.inputIds,
    required this.tokenTypeIds,
    required this.attentionMask,
  });
}
