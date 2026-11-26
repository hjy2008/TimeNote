# 日程（Tasks）· 通知驱动的智能日程 App

> 读取手机通知 → 本地零样本模型判断「是不是日程」→ **判定即用大模型提取结构化信息** → 液态玻璃界面呈现。
> 全流程低功耗：最耗电的大模型只在「确实是日程」时被调用，本地判定单条仅约 6ms。

<p align="center">
  <b>Flutter · 端侧 ONNX 推理 · 多协议自定义大模型渠道 · iOS 26 液态玻璃 UI</b>
</p>

---

## 1. 它做了什么

1. **通知监听**：通过 Android `NotificationListenerService` 被动接收通知（事件驱动，不轮询）。
2. **Tier1 关键词预过滤**：黑白名单规则，≈0 成本拦掉大部分无关通知（游戏、广告、购物等）。
3. **Tier2 端侧零样本分类**：`structbert-tiny`（4 层 BERT，33.5MB，导出为 ONNX）判断是否为「日程」。
   - 逻辑 **100% 复刻 `sce.py`**：对 `[日程, 非日程]` 两个候选做 NLI 零样本分类，取 entailment logit 在 label 维 softmax，阈值 0.7。
   - 单条推理约 **6ms**（aarch64 手机 CPU）。
4. **Tier3 立即提取**：**一旦判定为日程，立刻**调用大模型抽取「标题 / 时间 / 地点 / 说明 / 优先级」并落库（不是延迟批处理）。
5. **液态玻璃界面**：iOS 26 Liquid Glass 风格卡片、动态光晕背景、大量平滑过渡动画。

---

## 2. 架构与数据流

```
         ┌─────────────────────────────── Android ───────────────────────────────┐
通知到达 → NotificationListenerService ──(EventChannel)──▶ NotificationBridge(Dart)
         └────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
                      NotificationPipeline.handle(notif)
                                   │
              ┌────────────────────┼─────────────────────────────┐
              ▼                    ▼                              ▼
      Tier1 关键词过滤        Tier2 端侧 ONNX 零样本         Tier3 大模型提取
      (≈0ms, 规则)          (~6ms, structbert-tiny)      (判定为日程后【立即】执行)
              │                    │                              │
        命中黑名单 → 丢弃     非日程 → 丢弃            结构化 JSON → SQLite → 液态玻璃 UI
```

| 层级 | 手段 | 成本 | 作用 |
|------|------|------|------|
| Tier1 | 关键词规则 | ≈0ms | 拦掉 ~80% 无关通知 |
| Tier2 | structbert-tiny (ONNX, 端侧) | ~6ms/条 | 精准判定是否日程 |
| Tier3 | 自定义大模型渠道 | 网络请求 | 仅对确认日程，**立即**提取 |

> **低功耗核心**：Tier2 在本地完成，把「最耗电的 LLM 调用」次数降到最低（只处理确认的日程）；通知监听是事件驱动，无轮询、无常驻唤醒。

---

## 3. 目录结构

```
tasks-flutter/
├── README.md
├── pubspec.yaml
├── lib/
│   ├── main.dart / app.dart                 # 入口 / MaterialApp
│   ├── core/
│   │   ├── constants.dart                   # 阈值、labels、关键词、模型资源
│   │   ├── app_config.dart                  # dart-define 注入
│   │   ├── bootstrap.dart                    # 启动装配：模型+管线+通知订阅
│   │   └── theme/
│   │       ├── app_theme.dart               # 深色渐变主题
│   │       ├── liquid_glass.dart            # ★液态玻璃组件 + 动态光晕背景
│   │       └── animations.dart              # ★页面转场/入场/按压回弹动画
│   ├── data/
│   │   ├── models/
│   │   │   ├── schedule_item.dart           # 日程模型
│   │   │   ├── raw_notification.dart        # 原始通知模型
│   │   │   └── llm_channel.dart             # ★自定义大模型渠道模型
│   │   ├── local/app_database.dart          # SQLite（sqflite）
│   │   └── repositories/
│   │       ├── schedule_repository.dart
│   │       └── channel_repository.dart      # 渠道仓库（含激活渠道）
│   ├── services/
│   │   ├── classification/
│   │   │   ├── bert_tokenizer.dart          # ★BERT 分词器 Dart 移植
│   │   │   ├── keyword_filter.dart          # Tier1
│   │   │   └── zero_shot_classifier.dart    # Tier2（ONNX 推理 + softmax）
│   │   ├── llm/
│   │   │   ├── llm_client.dart              # ★多协议客户端(OpenAI/Anthropic/Responses)
│   │   │   └── schedule_extractor.dart      # Tier3 抽取
│   │   └── background/
│   │       ├── notification_bridge.dart     # 原生↔Dart 通道
│   │       └── notification_pipeline.dart   # ★编排：判定即提取
│   └── features/
│       ├── home/home_page.dart              # 时间线主页（错峰入场动画）
│       ├── home/widgets/schedule_card.dart  # 日程卡片
│       ├── detail/detail_page.dart          # 详情
│       └── settings/
│           ├── settings_page.dart           # 设置（阈值/权限/渠道入口）
│           ├── llm_channels_page.dart       # 渠道列表
│           └── llm_channel_page.dart        # ★「添加渠道」表单（复刻参考图）
├── android/app/src/main/
│   ├── AndroidManifest.xml                  # 通知服务声明
│   └── kotlin/com/example/tasks_flutter/
│       ├── MainActivity.kt                  # 通道注册
│       └── ScheduleNotificationListener.kt  # 通知监听服务
├── assets/models/
│   ├── structbert_zeroshot.onnx             # 33.5MB 端侧模型
│   └── vocab.txt                            # 词表
├── test/
│   ├── fixtures/tokenizer_cases.json        # Python 生成的分词基准
│   └── tokenizer_test.dart                  # 分词器对齐测试
└── tools/
    ├── export_onnx.py                       # 模型导出 + 数值验证
    └── verify_onnx.py                       # 独立验证已导出模型
```

---

## 4. 技术栈

| 领域 | 选型 |
|------|------|
| UI | Flutter 3.x + 自定义液态玻璃组件 + 纯 Flutter 动画 |
| 通知监听 | Kotlin `NotificationListenerService`（EventChannel → Dart） |
| 端侧分类 | structbert-tiny → ONNX → `onnxruntime` Dart 插件 |
| 大模型 | 自定义渠道，支持 **OpenAI / Anthropic / Responses** 三种协议 |
| 存储 | SQLite（sqflite） |
| 状态 | ChangeNotifier + ListenableBuilder |

---

## 5. 自定义大模型渠道

设置 →「大模型渠道」→「添加渠道」，表单字段对齐参考设计：

- **名称**：如「我的网关」
- **兼容协议**：`OpenAI` / `Anthropic` / `Responses`（三选一）
- **Base URL**：如 `https://api.example.com/v1`
- **API Key**：支持一键「粘贴」与「显示/隐藏」
- **请求头（可选）**：任意 Key/Value，折叠面板
- **模型**：「获取模型」从 `/models` 拉取列表，或「手动添加」模型名

保存后成为「当前渠道」。判定为日程时，提取器会用当前渠道的协议和模型发起请求。

> 请求端点在 `lib/services/llm/llm_client.dart`：
> - OpenAI → `POST {base}/chat/completions`
> - Anthropic → `POST {base}/messages`（`x-api-key` + `anthropic-version`）
> - Responses → `POST {base}/responses`

---

## 6. 液态玻璃 UI 与动画

- **玻璃质感**：`BackdropFilter` 背景模糊 + 半透明渐变着色 + 高光描边（线性渐变 shader）+ 柔和投影。
- **自定义着色器（FragmentProgram）**：
  - `shaders/liquid_glass.frag`：程序化高光（边缘一圈高光 + 左上镜面反射 + 双层焦散流光 + 扫光带 + 波纹 + 颗粒）。
  - `shaders/glass_refraction.frag`：**真实背景纹理折射**——采样离屏捕获的背景纹理（`sampler2D`），按圆角玻璃 SDF 法线偏移 UV，在边缘产生放大/扭曲的折射，并叠加高光。启用位：`LiquidGlass(refract: true)`（首页卡片/空状态已开启）。
- **背景离屏采样**：`GlassBackground` 用 `RepaintBoundary` 只捕获「背景层」（渐变+光晕+暗角，不含页面内容），每 350ms 调用 `toImage()` 生成纹理，经 `RefractionScope` 提供给玻璃卡片，`setImageSampler` 传入着色器。
- **动态背景**：3 团缓慢漂移的模糊光晕 + 暗角，为玻璃提供可折射的色彩。
- **平滑过渡**：`GlassPageRoute` 页面转场（淡入+上滑+微缩放+纵深）、`FadeSlideIn` 卡片错峰入场、`PressableScale` 按压回弹。

---

## 7. 快速开始

### 7.1 补齐 Flutter 工程外壳

本仓库提供的是**业务骨架**（lib/ + 原生关键文件 + 资源）。在装有 Flutter SDK 的机器上：

```bash
cd tasks-flutter
flutter create . --org com.example --project-name tasks_flutter   # 生成 android/ios 等外壳，不会覆盖 lib/
flutter pub get
```

将本仓库自带的原生文件放回 `flutter create` 生成的工程对应路径：
- `android/app/src/main/kotlin/com/example/tasks_flutter/MainActivity.kt`
- `android/app/src/main/kotlin/com/example/tasks_flutter/ScheduleNotificationListener.kt`
- `android/app/src/main/AndroidManifest.xml`（合并 `<service ...NotificationListenerService>` 声明）

### 7.2 运行

```bash
flutter run --dart-define=LLM_API_KEY=            # 不注入也行，先在 App 内「添加渠道」配置
```

首次启动后：进入系统「设置 → 通知 → 通知使用权」为本 App 授权（或点设置页「去授权」），
再在 App 设置里添加一个大模型渠道，即可开始识别通知。

### 7.3 模型（已随仓库提供）

`assets/models/structbert_zeroshot.onnx`（33.5MB）已导出。如需从模型重新生成：

```bash
pip install torch==2.5.1 transformers==4.48.3 onnx onnxruntime
python tools/export_onnx.py \
  --model-dir <damo/nlp_structbert_zero-shot-classification_chinese-tiny 目录> \
  --out assets/models/structbert_zeroshot.onnx
python tools/verify_onnx.py        # 独立验证
```

---

## 8. 已知限制 / 后续

- [ ] `onnxruntime` Dart 插件的张量 API 可能随版本略有差异，首次接入需按版本微调 `zero_shot_classifier.dart` 的 `OrtValueTensor` 调用。
- [x] 液态玻璃 `FragmentProgram` 着色器（边缘高光 / 镜面 / 流动光带 / 波纹），见 `shaders/liquid_glass.frag` 与 `lib/core/theme/glass_shader.dart`。
- [x] **真实背景纹理折射**：离屏采样背景（`RepaintBoundary.toImage`）+ `glass_refraction.frag`（法线偏移 UV + `setImageSampler`），见 `lib/core/theme/refraction.dart`。
- [ ] Dart BERT 分词器覆盖常用中英文与标点；如需 100% 覆盖罕见 Unicode，可对照 `test/fixtures` 扩展用例。
- [ ] 可增加：日程提醒通知、周视图、按 App 配置监听开关、渠道连通性测试按钮。
- [ ] iOS 端需替换通知监听实现（Notification Service Extension / 通知中心不可通用）。

---

## 9. 许可

骨架代码可自由用于个人项目。
