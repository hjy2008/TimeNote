# -*- coding: utf-8 -*-
from modelscope.pipelines import pipeline
from modelscope.utils.constant import Tasks
clf = pipeline(task=Tasks.zero_shot_classification,
    model='damo/nlp_structbert_zero-shot-classification_chinese-tiny',
    device='cpu', trust_remote_code=True)
labels=["日程","非日程"]
texts=[
 "校规校纪考试通知：时间11月1日晚19:30，地点见下图，请携带学生手册到场。",
 "这个周末天气不错，适合去公园散步",
 "提醒我周五之前把周报发出去",
 "恭喜获奖小队，颁奖时间11月25日19:30，地点冶金楼616，请派代表到场领奖。",
 "新年快乐",
 "关于2026级本科新生学籍卡信息登记工作的通知：登记时间2026年11月23日13:30至2026年11月30日16:00，请务必在截止时间前完成填报。",
]
for t in texts:
    r = clf(t, candidate_labels=labels)
    s0 = dict(zip(r['labels'], r['scores']))['日程']
    verdict = "日程" if s0>=0.7 else "非日程"
    print(f"{s0:8.4f} {verdict:<5} {t[:30]}")
