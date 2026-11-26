#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
export_onnx.py — 把 structbert-tiny 零样本分类模型导出为 ONNX，并做数值验证。

运行环境: 需要 torch>=2.2 (legacy onnx exporter 正常) + transformers + onnxruntime
  python export_onnx.py --model-dir <模型目录> --out <输出.onnx>

零样本打分逻辑（100% 复刻 modelscope ZeroShotClassificationPipeline）:
  hypothesis 模板默认 '{}'，即 hypothesis = label 本身
  for label in labels: pair = [text, label]
  logits[batch,3] (0=entailment,1=neutral,2=contradiction)
  score_i = softmax(logits[:, 0])[i]           # 在 label 维度做 softmax
  判定: labels[0]=='日程' and score>=0.7 → 是日程
"""
import os, sys, argparse, numpy as np
import torch
from transformers import BertForSequenceClassification, BertTokenizer


def encode(tok, texts, labels, max_len=256):
    """构造 text×label 的 premise/hypothesis 对并 tokenize（text-major 顺序）。"""
    pairs = [(t, lb) for t in texts for lb in labels]
    return tok([p[0] for p in pairs], [p[1] for p in pairs],
               padding=True, truncation=True, max_length=max_len, return_tensors="pt")


def torch_logits(model, enc):
    with torch.no_grad():
        return model(**enc).logits.numpy()


def softmax_over_labels(logits, n_texts, n_labels):
    """logits: (n_texts*n_labels, 3) -> scores: (n_texts, n_labels)"""
    lg = logits.reshape(n_texts, n_labels, 3)
    entail = lg[:, :, 0]                       # entailment logit
    m = entail.max(axis=1, keepdims=True)
    e = np.exp(entail - m)
    return lg, e / e.sum(axis=1, keepdims=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model-dir", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--opset", type=int, default=14)
    args = ap.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    print(f"[1/5] load model: {args.model_dir}")
    model = BertForSequenceClassification.from_pretrained(
        args.model_dir, attn_implementation="eager").eval()
    tok = BertTokenizer.from_pretrained(args.model_dir)

    B, L = 2, 32
    ii = torch.randint(1, 21128, (B, L), dtype=torch.long)
    am = torch.ones((B, L), dtype=torch.long)
    tt = torch.zeros((B, L), dtype=torch.long); tt[:, L // 2:] = 1

    class Wrap(torch.nn.Module):
        def __init__(s, m): super().__init__(); s.m = m
        def forward(s, ii, am, tt): return s.m(input_ids=ii, attention_mask=am, token_type_ids=tt).logits

    print(f"[2/5] export ONNX (opset {args.opset})")
    torch.onnx.export(
        Wrap(model), (ii, am, tt), args.out,
        input_names=["input_ids", "attention_mask", "token_type_ids"],
        output_names=["logits"],
        dynamic_axes={"input_ids": {0: "batch", 1: "sequence"},
                      "attention_mask": {0: "batch", 1: "sequence"},
                      "token_type_ids": {0: "batch", 1: "sequence"},
                      "logits": {0: "batch"}},
        opset_version=args.opset, do_constant_folding=True, dynamo=False,
    )
    size = os.path.getsize(args.out) / 1024 / 1024
    print(f"      exported: {args.out}  ({size:.2f} MB)")

    # ── 验证 1: ONNX vs Torch 数值一致性（同一份 tokenize，严格对齐）──
    model.eval()  # torch.onnx.export 可能将模型切到 train，验证前务必复位 eval（关闭 dropout）
    print("[3/5] verify onnxruntime == torch")
    import onnxruntime as ort
    sess = ort.InferenceSession(args.out, providers=["CPUExecutionProvider"])
    texts = [
        "校规校纪考试通知：时间11月1日晚19:30，地点见下图，请携带学生手册到场。",
        "这个周末天气不错，适合去公园散步",
        "提醒我周五之前把周报发出去",
        "恭喜获奖小队，颁奖时间11月25日19:30，地点冶金楼616，请派代表到场领奖。",
        "新年快乐",
    ]
    labels = ["日程", "非日程"]
    enc = encode(tok, texts, labels)
    tl_logits = torch_logits(model, enc)
    ort_logits = sess.run(["logits"], {
        "input_ids": enc["input_ids"].numpy().astype(np.int64),
        "attention_mask": enc["attention_mask"].numpy().astype(np.int64),
        "token_type_ids": enc["token_type_ids"].numpy().astype(np.int64),
    })[0]
    max_diff = float(np.abs(ort_logits - tl_logits).max())
    print(f"      max |onnx - torch| logits diff = {max_diff:.7f}  (应 < 1e-4)")
    ok = max_diff < 1e-4

    # ── 验证 2: sce.py 判定结果 ──
    print("[4/5] zero-shot decisions on samples:")
    print(f"      {'score(日程)':>12}  {'判定':<6}  文本")
    _, scores = softmax_over_labels(tl_logits, len(texts), len(labels))
    for i, t in enumerate(texts):
        s0 = scores[i][0]
        verdict = "日程" if (labels[0] == "日程" and s0 >= 0.7) else "非日程"
        print(f"      {s0:>12.4f}  {verdict:<6}  {t[:34]}")
    print("[5/5] DONE  ok=" + str(ok))
    sys.exit(0 if ok else 2)


if __name__ == "__main__":
    main()
