#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
verify_onnx.py — 独立验证已导出的 ONNX 模型（不依赖 torch，只需 onnxruntime + transformers）。

用法:
  python verify_onnx.py \
      --model assets/models/structbert_zeroshot.onnx \
      --vocab assets/models/vocab.txt

会加载模型 + BERT 分词器，对内置样例文本给出「日程/非日程」判定与置信度，
用于在目标机器（含手机 Termux + onnxruntime）上确认端侧推理正确。
"""
import argparse
import numpy as np
import onnxruntime as ort
from transformers import BertTokenizer

LABELS = ["日程", "非日程"]
THRESHOLD = 0.7


def softmax(xs):
    m = max(xs)
    e = [np.exp(x - m) for x in xs]
    s = sum(e)
    return [v / s for v in e]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="assets/models/structbert_zeroshot.onnx")
    ap.add_argument("--vocab", default="assets/models/vocab.txt")
    args = ap.parse_args()

    sess = ort.InferenceSession(args.model, providers=["CPUExecutionProvider"])
    tok = BertTokenizer(vocab_file=args.vocab)

    texts = [
        "校规校纪考试通知：时间11月1日晚19:30，地点见下图，请携带学生手册到场。",
        "这个周末天气不错，适合去公园散步",
        "提醒我周五之前把周报发出去",
        "恭喜获奖小队，颁奖时间11月25日19:30，地点冶金楼616，请派代表到场领奖。",
        "新年快乐",
    ]

    print(f"{'score(日程)':>12}  {'判定':<6}  文本")
    for t in texts:
        logits = []
        for lb in LABELS:
            enc = tok(t, lb, truncation=True, max_length=128, return_tensors="np")
            feed = {
                "input_ids": enc["input_ids"].astype(np.int64),
                "attention_mask": enc["attention_mask"].astype(np.int64),
                "token_type_ids": enc["token_type_ids"].astype(np.int64),
            }
            out = sess.run(["logits"], feed)[0]  # [1,3]
            logits.append(float(out[0][0]))       # entailment index 0
        scores = softmax(logits)
        s0 = scores[0]
        verdict = "日程" if s0 >= THRESHOLD else "非日程"
        print(f"{s0:>12.4f}  {verdict:<6}  {t[:32]}")


if __name__ == "__main__":
    main()
