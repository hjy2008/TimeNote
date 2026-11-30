# 时笺（TimeNote）· 通知驱动的智能日程 App

> 读取手机通知 → 本地零样本模型判断「是不是日程」→ **判定即用大模型提取结构化信息** → 卡片式界面呈现。
> 全流程低功耗：最耗电的大模型只在「确实是日程」时被调用，本地判定单条仅约 6ms。

> **当前版本：2.18.0**（`2.18.0+31`）。
> **版本规则**：每新增一个功能，次版本号（第二位）+1（如 2.1.0 → 2.2.0）；每修复一个 bug，修订号（第三位）+1（如 2.1.0 → 2.1.1）；同时有功能与修复时按功能走次版本号；`+` 后的构建号每次发版 +1。

<p align="center">
  <img src="assets/branding/app_icon.svg" width="112" alt="时笺 App 图标">
</p>

<p align="center">
  <b>Flutter · 端侧 ONNX 推理 · 多协议自定义大模型渠道 · 卡片式 UI</b>
</p>

---

## 1. 它做了什么

1. **通知监听**：通过 Android `NotificationListenerService` 被动接收通知（事件驱动，不轮询）。
2. **Tier1 关键词预过滤**：黑白名单规则，≈0 成本拦掉大部分无关通知（游戏、广告、购物等）。
3. **Tier2 端侧零样本分类**：`structbert-tiny`（4 层 BERT，33.5MB，导出为 ONNX）判断是否为「日程」。
   - 逻辑 **100% 复刻 `sce.py`**：对 `[日程, 非日程]` 两个候选做 NLI 零样本分类，取 entailment logit 在 label 维 softmax，阈值 0.7。
   - 单条推理约 **6ms**（aarch64 手机 CPU）。
4. **Tier3 立即提取**：**一旦判定为日程，立刻**调用大模型抽取「标题 / 时间 / 地点 / 说明」并落库（不是延迟批处理）。标签不由模型判断：识别出的日程默认使用设置里的「默认标签」（初始为「一般」），可随时手动调整。
5. **卡片式界面**：半透明卡片 + 细描边 + 轻投影，深浅色自适应，平滑过渡动画。
6. **应用内自动更新**：**每次启动**都静默检查 GitHub Release（经 `gh-proxy.org` 镜像加速、无开关、不限次数），发现新版本弹窗提示；下载完校验签名 → 引导「安装未知应用」授权 → 直接拉起系统安装器，不用再去网页手动下 APK。
7. **通知反馈**：日程添加成功、大模型提取失败都会发系统通知——成功的那条可直接在通知上设标签（按钮 = 设置 → 标签里的标签，按用户排序取前 3 个，改名 / 增删 / 排序即时同步），或点「删除」把错识别的日程移进回收站；失败的那条写明来源 / 内容 / 原因，点按回 App 看日志或手动补录。通知的状态栏小图标与 App 图标同一视觉家族（便签 + 表盘），通知内还会显示新版彩色 App 图标。
8. **回收站**：在主页删掉的日程先进回收站（软删除，不丢数据）——主页左下角按钮进入，**左右滑动都能恢复**，**长按按住**（红色进度条走满）才永久删除。恢复 / 永久删除后列表与计数即时刷新，**不弹底部提示条**。
9. **意见反馈**：设置 → 关于里的「意见反馈」点按直接跳到邮件 App 的写邮件界面（收件人 / 标题已填好）。
10. **隐私政策 + 首次使用指引（2.17.0 隐私政策先行）**：第一次打开 App 先展示**隐私政策**——完整说明处理哪些信息、哪里存、权限用途、怎么删除，全部在手机本地判断，唯一外发是你自己配置的大模型渠道（只有判定为日程时发送该条通知文本）；点「同意并继续」才进入 4 页使用指引，「不同意，退出」直接退出且不采集任何数据。同意状态存 SQLite（`privacy_accepted`），之后启动不再打断；设置 → 关于可随时重看。同意后仍是 4 页使用指引：时笺怎么把通知变成日程 → 打开通知使用权 → 后台保活（常驻 / 白名单 / 自启动）→ 日常手势。可随时跳过；看过后记录到 SQLite 不再打扰，设置 → 关于 → 使用指引可重看。
11. **通知监听保活（2.14.0 独立进程 + 2.14.1 通知自愈）**：2.13.0 的「后台常驻」服务跟主界面同进程，用户从最近任务**划掉时笺**时会被连坐——常驻通知消失、监听断掉。2.14.0 把常驻服务搬进**独立进程 `:keepalive`**：划掉最近任务只杀主界面进程，常驻通知和监听巡检都还在；主进程的监听掉了，常驻服务的 watchdog 在 1 分钟内 `requestRebind` 把主进程重新叫起来。再叠加 15 秒快速复活、15 分钟巡检闹钟、JobScheduler 持久任务、开机 / 更新自愈，后台不再「用着用着就收不到通知」。消息保障页可开关，默认开启。**2.14.1** 修复「常驻通知有时不显示」：进入 App、从最近任务划掉、以及常驻服务每 20s 巡检时都会检查常驻通知是否还在，丢了立即重贴（进 App 时不再因为「服务在跑」就跳过）。**2.14.2** 重连不再只有 `requestRebind` 一招：新增 `ListenerRepair` 状态机按失败时长逐级升级——`requestRebind` → **解绑再重绑**（`requestUnbind`）→ **开关监听组件**（`setComponentEnabledSetting`，强制系统重新绑定）；`:keepalive` 进程发现监听心跳过期会发**显式广播唤醒主进程**继续升级（主进程被杀也能自愈）；消息保障页显示「重连中（第 N 次）/ 需手动处理」，并可一键复制「监听诊断」。
12. **标签 + 默认筛选 + 时间排序（2.15.0）**：① 原「优先级」三档升级为**完全可自定义的标签**——默认仍是紧急（红）/ 中等（黄）/ 一般（蓝），可增删、改名、换颜色、换图标（32 个内置图标 + 从相册选自定义图片），并可指定**默认标签**（新识别日程、被删标签下的日程都用它）；卡片左侧、过滤器、详情页、长按菜单全部跟着标签走。② 设置 →「默认筛选」可指定日程页默认看「全部 / 未完成 / 已完成」，日程页把这一项排在最前面并默认选中。③ **修复列表排序**：严格按日程里提取出的开始时间升序（今天 → 明天 → 以后 → 过去的日期（最近的过去优先）→ 时间待定），不再按接收时间「新→旧」。④ 当前筛选下这条要离开列表时（未完成里标记完成 / 已完成里取消完成），卡片都**先显示切换后的状态**（完成→划线 + 灰勾 + 弹簧回弹；取消完成→恢复正常），再向中间收缩淡出、高度收起，最后才消失。
13. **切换过滤器的生长动画（2.16.0，2.16.1 补齐标签过滤与置顶卡）**：在「全部 / 未完成 / 已完成」或标签过滤器之间切换时，列表里重新出现的日程卡片会从 0.86 倍**生长**到原大小（`easeOutBack` 轻微过冲）并淡入上滑，按 40ms 一档错峰——不再是一瞬间整体替换；**2.16.1** 起「最近」置顶卡也一起生长，标签过滤切换同样生效。

14. **标签拖拽排序（2.18.0）**：设置 → 标签页改成可排序列表——**长按标签行**即可拖动调整顺序（拖动中有浮起效果），松手立即保存到 SQLite（`tags_json`）。日程页的标签过滤条、卡片长按菜单、详情页标签都直接遍历同一份 `AppSettings.tags`，顺序自动一一对应，不用第二处配置。
15. **通知标签按钮与设置同步（2.18.0 修 bug）**：之前「成功添加日程」通知上的标签按钮写死为默认三档（紧急 / 中等 / 一般）的固定顺序和名字，用户在设置里改名、加自定义标签、拖动排序后通知里都不变（只剩「一般 紧急 中等」）。现在 Dart 侧按设置里的标签顺序把 `[{id, name}]`（最多 3 个，Android 通知按钮上限）传给原生，按钮点按回传标签 id 进动作队列，Dart 按 id 应用——改名 / 自定义标签 / 删除 / 排序立即同步；标签被删掉时回落默认标签；旧版原生 `priority` 数值队列仍兼容。
16. **日程详情可编辑（2.18.0）**：详情页右上角新增「编辑」——标题、地点为纯文本输入；时间用 **App 内自绘的选择面板**（`date_time_picker_sheet.dart`）：年月标题可左右翻月、星期表头 + 当月日期网格点选，下面「时 / 分」两列滚轮选到分钟，确定后回填——**不调用系统 / Material 的日期、时间弹窗**（玻璃面板自己画）。开始 / 结束时间都能改，也可「清除」恢复「时间待定」；新的开始时间晚于结束时间时会自动清空结束时间。保存后写 SQLite（`updateScheduleDetail`）并刷新主页的排序与日期分组，详情页立即显示新值。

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
        命中黑名单 → 丢弃     非日程 → 丢弃            结构化 JSON → SQLite → 卡片式 UI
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
│   │   ├── app_settings.dart                 # 应用设置（SQLite 持久化：长按菜单 / 主题 / 标签 / 默认筛选）
│   │   ├── tags/app_tag.dart                 # ★标签模型：默认三档 / JSON 持久化 / 旧优先级兼容
│   │   └── theme/
│   │       ├── app_theme.dart               # 深浅色自适应主题（晨雾浅色 / 深空深色）
│   │       ├── liquid_glass.dart            # ★GlassCard 卡片组件 + 静态渐变背景
│   │       ├── glass_menu.dart              # ★长按上下文菜单（卡片样式）
│   │       ├── tag_icon.dart                # ★标签图标：32 个内置图标 / 相册自定义图片渲染
│   │       ├── animations.dart              # ★页面转场/入场动画
│   │       ├── press_scale.dart             # ★按住弹性放大包装（清空胶囊 / 回收站卡片）
│   │       └── hold_to_clear_pill.dart      # ★按住进度环走满才清空（日志页 / 回收站共用）
│   ├── data/
│   │   ├── models/
│   │   │   ├── schedule_item.dart           # 日程模型
│   │   │   ├── raw_notification.dart        # 原始通知模型
│   │   │   └── llm_channel.dart             # ★自定义大模型渠道模型
│   │   ├── local/app_database.dart          # SQLite（sqflite）
│   │   └── repositories/
│   │       ├── schedule_repository.dart
│   │       └── channel_repository.dart      # 渠道仓库（激活渠道持久化到 SQLite settings）
│   ├── services/
│   │   ├── classification/
│   │   │   ├── bert_tokenizer.dart          # ★BERT 分词器 Dart 移植
│   │   │   ├── keyword_filter.dart          # Tier1
│   │   │   └── zero_shot_classifier.dart    # Tier2（ONNX 推理 + softmax）
│   │   ├── llm/
│   │   │   ├── llm_client.dart              # ★多协议客户端(OpenAI/Anthropic/Responses)
│   │   │   └── schedule_extractor.dart      # Tier3 抽取
│   │   ├── background/
│   │   │   ├── notification_bridge.dart     # 原生↔Dart 通道
│   │   │   ├── message_guard.dart           # ★自启动/关联启动/后台白名单状态与跳转
│   │   │   └── notification_pipeline.dart   # ★编排：判定即提取
│   │   └── notifications/
│   │       └── schedule_notifier.dart       # ★成功添加日程通知（含用户标签快捷按钮，最多 3 个）
│   └── features/
│       ├── onboarding/privacy_policy_page.dart # ★首次启动隐私政策（同意后才进 App）
│       ├── onboarding/guide_page.dart       # ★首次使用指引（4 页引导）
│       ├── home/home_page.dart              # 时间线主页（错峰入场动画）
│       ├── home/schedule_order.dart         # ★置顶选择 + 完成/优先级过滤（纯函数）
│       ├── home/widgets/schedule_card.dart  # 日程卡片
│       ├── home/widgets/swipe_actions.dart  # ★右滑完成 / 左滑删除 手势层
│       ├── home/widgets/pinned_section.dart # ★「最近」置顶切换动画
│       ├── home/widgets/notification_status_chip.dart # ★日程页通知服务状态条（点按刷新 / 自动重连）
│       ├── detail/detail_page.dart          # 详情 + 编辑标题 / 时间 / 地点
│       ├── detail/date_time_picker_sheet.dart # ★自绘日历 + 时/分滚轮（不用系统弹窗）
│       └── settings/
│           ├── settings_page.dart           # 设置（默认筛选/标签/外观/阈值/权限/消息保障/渠道/日志）
│           ├── tag_settings_page.dart       # ★标签设置：增删 / 改名 / 换色 / 图标 / 默认标签 / 长按拖拽排序
│           ├── message_guard_page.dart      # ★消息保障中心（5 项系统开关 + 保活说明）
│           ├── log_page.dart                # 日志页（处理记录 + 清空）
│           ├── llm_channels_page.dart       # 渠道列表
│           └── llm_channel_page.dart        # ★「添加渠道」表单（复刻参考图）
├── android/app/src/main/
│   ├── AndroidManifest.xml                  # 通知服务 / 独立进程常驻服务 / 保活巡检 / 开机自愈声明
│   └── kotlin/com/example/tasks_flutter/
│       ├── MainActivity.kt                  # 通道注册 / 启动守护 / 前台恢复时重绑 + 拉起常驻服务
│       ├── MessageGuard.kt                  # ★自启动/关联启动/电池优化跳转 + 监听连接状态 + 后台常驻开关
│       ├── ListenerRebinder.kt              # ★重绑入口 + 授权状态查询 + 授权丢失提醒
│       ├── ListenerRepair.kt                # ★自动重连状态机：重绑→解绑→组件开关逐级升级 + 诊断日志
│       ├── ListenerRepairReceiver.kt        # ★:keepalive 显式广播唤醒主进程做完整修复
│       ├── ListenerWatchdog.kt              # ★运行期守护入口（转交 ListenerRepair 状态机）
│       ├── KeepAlive.kt                     # ★保活总控：跨进程开关/心跳文件 / 快速复活 / 15 分钟闹钟 / JobScheduler
│       ├── KeepAliveService.kt              # ★后台常驻前台服务（独立进程 :keepalive，含心跳巡检 + 通知丢失自愈）
│       ├── KeepAliveJobService.kt           # ★保活周期任务（JobScheduler，persisted，重启自动恢复）
│       ├── KeepAliveAlarmReceiver.kt        # ★15 分钟巡检 / 15 秒快速复活（进程被杀后的自愈入口）
│       ├── BootReceiver.kt                  # ★开机后拉起常驻服务 + 恢复巡检 + 请求重绑
│       ├── PackageReplacedReceiver.kt       # ★App 更新后自动重绑通知监听 + 恢复常驻
│       ├── ScheduleActionReceiver.kt        # ★通知按钮（改标签 / 删除）回调
│       ├── PendingScheduleActionStore.kt    # ★通知按钮动作队列（App 没运行也能补上）
│       └── ScheduleNotificationListener.kt  # 通知监听服务（上报连接状态 / 写监听心跳 / 断开自动重绑）
├── assets/models/
│   ├── structbert_zeroshot.onnx             # 33.5MB 端侧模型
│   └── vocab.txt                            # 词表
├── test/
│   ├── fixtures/tokenizer_cases.json        # Python 生成的分词基准
│   ├── tokenizer_test.dart                  # 分词器对齐测试
│   ├── swipe_actions_test.dart              # ★右滑完成 / 左滑删除 手势回归测试
│   ├── fallback_text_style_test.dart        # ★浮层缺 Material 祖先 → 双下划线回归
│   ├── glass_menu_test.dart                 # ★长按菜单震动 / 弹出动画提速
│   ├── manual_input_flow_test.dart          # ★右下角按钮 加载/成功/失败 状态机
│   ├── schedule_order_test.dart             # ★置顶选择 / 过滤 / 按日程时间排序 纯函数单测
│   ├── home_time_sort_test.dart             # ★主页按日程时间升序分组回归
│   ├── home_done_exit_test.dart             # ★完成状态切换退场动画（未完成→完成 / 已完成→未完成）
│   ├── home_default_filter_test.dart        # ★默认筛选：默认选中 / 排最前 / 切换过滤器生长动画
│   ├── tag_model_test.dart                  # ★标签模型：默认值 / JSON / 兜底 / 旧优先级兼容
│   ├── tag_ui_test.dart                     # ★标签颜色 / 过滤器 / 详情页 / 长按菜单 / 置顶联动
│   ├── tag_settings_test.dart               # ★标签设置：增删 / 改色改图标 / 默认 / 自定义图片
│   ├── tag_reorder_test.dart                # ★标签拖拽排序 + 过滤条顺序同步
│   ├── detail_edit_test.dart                # ★详情页编辑标题 / 日历+时间选择 / 地点
│   ├── about_link_row_test.dart            # ★关于页链接行：地址完整展示 / 点按
│   ├── press_scale_test.dart               # ★按压回弹：常态 1.0 / 按住 1.3 / 松手回 1.0
│   ├── hold_to_clear_pill_test.dart        # ★长按清空胶囊：走满才执行 / 中途松手取消
│   ├── pinned_animation_test.dart           # ★置顶切换动画回归
│   ├── privacy_policy_test.dart             # ★隐私政策：首次启动 / 同意进入 / 拒绝退出 / 设置回看
│   ├── onboarding_guide_test.dart           # ★首次使用指引：4 页翻页 / 跳过 / 重看
│   ├── schedule_notifier_test.dart          # ★成功添加日程通知 / 标签按钮 / 删除动作
│   ├── message_guard_test.dart              # ★消息保障状态 / 系统跳转 / 后台常驻开关
│   ├── home_notification_status_test.dart   # ★日程页通知状态条 三态 / 点按刷新 / 自动重连
│   └── support/test_fakes.dart              # 测试假仓库 / 测试窗口工具
└── tools/
    ├── export_onnx.py                       # 模型导出 + 数值验证
    └── verify_onnx.py                       # 独立验证已导出模型
```

---

## 4. 技术栈

| 领域 | 选型 |
|------|------|
| UI | Flutter 3.x + 卡片式组件（GlassCard）+ 纯 Flutter 动画 |
| 通知监听 | Kotlin `NotificationListenerService`（EventChannel → Dart） |
| 系统开关 | MethodChannel 原生桥（电池优化状态查询 / 厂商自启动页跳转 / 通知监听重绑） |
| 端侧分类 | structbert-tiny → ONNX → `onnxruntime` Dart 插件 |
| 大模型 | 自定义渠道，支持 **OpenAI / Anthropic / Responses** 三种协议；当前渠道选择持久化（重启后保持） |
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

保存后成为「当前渠道」，选择会存进 SQLite（settings 表的 `active_channel_id`）——**重启 App 后仍是上次选中的渠道**，不会回落成列表第一个；删除当前渠道时自动回落到第一个。

兼容协议用 `Wrap` 自动换行（窄屏下第三个协议不会被挤出卡片、点不到），点按区域覆盖整个胶囊；选中后在下方显示该协议的请求端点提示（OpenAI → `/chat/completions`、Anthropic → `/messages`、Responses → `/responses`，也顺便解释第三个选项是什么）。

> 请求端点在 `lib/services/llm/llm_client.dart`：
> - OpenAI → `POST {base}/chat/completions`
> - Anthropic → `POST {base}/messages`（`x-api-key` + `anthropic-version`）
> - Responses → `POST {base}/responses`

---

## 6. UI 与动画

- **卡片质感（GlassCard）**：半透明填充（深浅色自适应）+ 细描边 + 轻投影；无模糊、无折射、无着色器，渲染开销极低。
- **首次使用指引（2.13.0）**：第一次打开 App 先进入 4 页引导——① 时笺怎么把通知变成日程；② 必做：打开通知使用权（带「去打开」按钮，直达系统页）；③ 建议：后台常驻 / 后台白名单 / 自启动；④ 日常手势（右滑完成、左滑删除、长按菜单、左下回收站、右下手动输入）。可「跳过」；看过后写入 SQLite（`onboarding_done`），之后启动直接进主页；设置 → 关于 → 使用指引可随时重看（从设置打开时按钮变「关闭 / 完成」）。
- **通知监听保活（2.13.0 → 2.14.0 独立进程）**：Android 的 `NotificationListenerService` 只是「被系统绑定」，进程一旦被 ROM 省电策略 / 内存回收 / 用户「划掉最近任务」杀掉，监听就断。2.13.0 加了三层（前台常驻服务 / 断开即时重绑 / 15 分钟闹钟巡检），但常驻服务与主界面同进程，**划掉时笺时会被一起移除**。2.14.0 把它搬进独立进程 `:keepalive` 并补成五层：① **独立进程前台常驻服务**（`KeepAliveService`，`specialUse` + IMPORTANCE_MIN 静音通知，`stopWithTask=false`，`START_STICKY`）——划掉最近任务只杀主界面进程，常驻通知和巡检继续；② **断开即时重连**（`onListenerDisconnected` → 交给 `ListenerRepair` 状态机，2s 起快速重试，不再「8 次后放弃」）；③ **跨进程心跳巡检**——主进程监听每 15s 写一次心跳文件、`:keepalive` 服务每 20s 写服务心跳，监听心跳超过 60s 没更新（主进程被杀/监听断了）就由常驻服务发**显式广播唤醒主进程**继续修复，把恢复时间从 15 分钟压到 1 分钟内；④ **15 秒快速复活 + 15 分钟巡检闹钟**（`setAndAllowWhileIdle` + `InexactRepeating`，进程被杀后由广播拉起 `:keepalive` 进程再重试）；⑤ **JobScheduler persisted 周期任务 + 开机 / 更新自愈**（重启后系统自动恢复任务；`ACTION_BOOT_COMPLETED` / `ACTION_MY_PACKAGE_REPLACED` 属于 Android 12+ 允许后台启动前台服务的官方豁免，开机和覆盖安装后直接拉起常驻服务）。任何一步被 ROM 拦截都静默降级，不崩溃。**2.14.1** 修正常驻通知丢失：`KeepAlive.start()` 不再因「服务在跑」跳过（服务可能还活着、通知已被清掉），进前台 / 巡检每次都发 `startForegroundService` 让服务重贴；`onTaskRemoved` 划掉任务时立即重贴；服务 watchdog 每 20s 用 `getActiveNotifications()` 检查，通知丢了 60s 内自动补回（渠道关闭 / 无通知权限时跳过），通知加 `setOnlyAlertOnce(true)`。**2.14.2** 修「重连很多次也连不上」：原来 4 处调用点只会重复 `requestRebind`，系统底层拒绝时永远连不上；现在统一由 `ListenerRepair` 状态机升级修复手段——失败 45s 先 `requestUnbind` 解掉旧绑定再重绑，失败 90s 开关监听组件强制系统重绑（`DONT_KILL_APP`，8 分钟最多一次），持续失败 5 分钟标记「需手动处理」；`:keepalive` 心跳巡检改为发显式广播唤醒主进程做上述升级，进程被杀也能继续。
- **背景**：纯静态——深浅色渐变 + 极淡点阵 + 暗角，零动画、零离屏捕获，空闲时 GPU 负载为 0。
- **长按菜单（GlassMenu）**：干净卡片菜单，图标 + 文案 + 分隔线；长按弹出瞬间给一次实体震动（`HapticFeedback.mediumImpact`），弹出动画 140ms `easeOutCubic` 快弹（前快后缓，起始 0.90 缩放 + 10px 位移）；支持「松手保留 / 松手消失」两种模式（设置页可切换）。
- **消息保障（后台保活）**：设置 →「消息保障」集中管理 5 个开关——通知使用权（实时查）、后台常驻（2.13.0 起 App 自己的前台服务，默认开，关闭后立即停止并撤掉静音通知；**2.14.0 起运行在独立进程 `:keepalive`，划掉最近任务不再影响常驻通知**）、后台白名单（实时查，没加入时一键弹「忽略电池优化」系统确认框；加入后 Android 12+ 允许后台重新拉起常驻服务）、自启动 / 关联启动（Android 没有查询接口，按厂商拉起安全中心 / 手机管家对应页面，跳转失败回退应用详情，返回后点「我已开启」记录确认）。顶部显示「消息保障 x/5」进度，进页面 / 从系统设置返回自动刷新；通知监听断开时，**进 App、进本页、App 运行期间、以及常驻服务的心跳巡检**都会自动请求系统重连（2.7.0 起运行期每 15s 巡检；2.13.0 增加常驻服务 + 15 分钟定时巡检；2.14.0 增加独立进程心跳巡检，主进程被杀后 1 分钟内自动恢复）。全部开启后划掉后台、重启手机也不容易漏通知。vivo / iQOO 额外提示「设置 → 电池 → 后台耗电管理 → 允许后台高耗电」。2.14.1：常驻通知被系统清掉后，进 App、划掉任务、或 20s 内的巡检都会自动补回。2.14.2：监听重连逐级升级（重绑 → 解绑 → 组件开关），页面会显示「重连中（第 N 次）」或「需手动处理」，并能一键复制「监听诊断」。
- **首页通知状态条**：日程主页标题下方常驻一个小条，实时显示通知服务状态——「通知使用权未开启」（红）/「通知监听未连接」（黄：权限开着但系统没把监听服务绑上）/「通知监听已连接」（绿）。**点按小条即刷新**：重新查询系统状态；已授权但未连接时还会自动请求系统重绑，等待约 1.2s 后再查一次，连上变绿、失败保留「未连接」可再点重试。刷新中显示「正在刷新通知状态…」、刷新图标持续旋转并防连点；从系统设置返回（App 恢复前台）也会自动重查。首帧还没拿到系统状态时显示「正在检查通知状态…」，不会先闪一下「未授权」。
- **最近置顶**：「最近」只从**未完成且有开始时间**的日程里选距今天最近的一条（同距离未来优先于过去；仍相同则按**接收到消息的时间先后**，先收到的优先；「时间待定」不参与置顶）。把置顶那条标记完成后自动顺延给下一条最近的，取消完成又会回到置顶；完成 / 取消完成即时生效。
- **置顶切换动画**：置顶换人时新旧卡片交叉过渡——新卡片从上方轻落 + 淡入放大，旧卡片淡出收缩（`AnimatedSwitcher` 360ms）；卡片高度不同用 `AnimatedSize` 平滑过渡；「最近」图标做一次放大脉冲、文字闪一下蓝色微光，提醒「置顶换人了」。动画只在置顶真的变化时触发（标记非置顶日程不会触发），封装在 `home/widgets/pinned_section.dart`，新增 `pinned_animation_test.dart` 回归测试。
- **标签（2.15.0，取代原「优先级」三档）**：默认三档仍是紧急（红）/ 中等（黄）/ 一般（蓝），但完全可自定义——**设置 → 标签** 里可增删标签，点标签编辑名称（≤10 字）、颜色（12 色板）、图标（32 个内置图标或从相册选一张图片，原生缩到 256px 存 App 私有目录）；可把任一标签设为**默认标签**，新识别日程与「被删除标签下的日程」都会回落到它。日程只存 `tag_id`（SQLite `schedules.tag_id`，DB v6，旧 `priority` 0/1/2 自动映射为 normal/medium/urgent）；卡片左侧显示标签图标 + 标签色，过滤器第二行按标签筛选（与完成状态可叠加，点已选中的再点一次取消筛选），详情页标签选择器、卡片长按菜单「设为「紧急」/「中等」/ …」（标签超过 5 个时菜单出现「更多标签…」底部面板）都同步跟随；删除标签时该标签下的日程自动改到默认标签、自定义图片文件一并清理，至少保留一个标签。「成功添加日程」通知上的三个快捷按钮文案也会跟随用户改过的默认标签名。
- **默认筛选（2.15.0）**：设置 →「默认筛选」可选日程页默认看「全部 / 未完成 / 已完成」。日程页进入时默认选中该项，并把它排在筛选条最前面（其余仍是全部 / 未完成 / 已完成）；在设置里改动后回到日程页立即切换。
- **按日程时间排序（2.15.0 修复）**：列表不再按接收时间「新→旧」或按日期倒序，而是**严格按日程里提取出的开始时间升序**——置顶「最近」之后依次是：今天 → 明天 → 以后（日期升序）→ 过去的日期（最近的过去优先）→「时间待定」；同一天内也从早到晚，开始时间相同再按接收时间。纯函数在 `features/home/schedule_order.dart`（`compareByScheduleTime` / `scheduledDayOf`），「时间待定」不参与「最近」置顶。
- **完成退场动画（2.15.0 起，2.15.1 补齐反向）**：当前筛选下这条要离开列表时（「未完成」里标记完成、「已完成」里取消完成），卡片不会立刻消失——先原地切成切换后的状态（完成→划线 + 灰勾 + 弹簧回弹约 0.3s；取消完成→恢复普通样式），随后向卡片中心收缩淡出（scale 1→0.25）并把高度收到 0，下方卡片平滑补位，动画结束才从列表移除；「全部」筛选里切换完成状态则保留卡片、不播退场。实现在 `home/widgets/schedule_card.dart`（`exitOnToggle` / `onExitFinished`，控制器 820ms；主页 `_ExitingToggle` 记录切换前后快照）。
- **过滤器切换的生长动画（2.16.0，2.16.1 补齐「最近」置顶卡与标签过滤）**：切换「全部 / 未完成 / 已完成」或标签过滤时，`_buildGroups` 给每张分组卡片用的 `FadeSlideIn` key 里带上过滤条件签名（`enter-<filter>|<tag>-<id>`），因此过滤条件一变卡片就重新挂载、重播入场动画：从 0.86 倍生长到原大小（`Curves.easeOutBack`，会有轻微过冲）+ 淡入 + 上滑 12px，按 40ms 一档错峰（最多 360ms 延迟）；`FadeSlideIn` 新增可选 `fromScale` 参数，默认 1.0 时行为与以前完全一致（设置页等其它地方不受影响）。**2.16.1**：「最近」置顶卡外层也包一层同款生长入场（key `enter-<filter>|<tag>-pinned`，只带过滤签名、不带 item id，这样置顶换人时仍走 `PinnedSection` 自己的交叉切换动画，只有过滤条件变化才重播生长）；切换标签过滤时同时清掉进行中的退场状态（`_exiting.clear()`），与切换完成状态筛选一致。
- **列表滑动操作（SwipeActions）**：右滑露出绿色「标记完成 / 取消完成」条、过阈值松手切换（触觉反馈 + 卡片弹性回弹）；左滑露出红色「删除」条、过阈值松手滑出淡出 + 高度收缩补位后删除。拖动 1:1 跟手、超过条宽带阻尼、未过阈值回弹、快速轻甩可触发；点击已展开的行先归位；操作条只画在卡片让出的空隙里，避免半透明卡片透出底色。两侧动作可在 **设置 → 滑动操作** 整体对调（右滑完成 / 左滑完成），SQLite 持久化、即时生效。
- **AI 输入面板生长动画**：点击右下角新建按钮，输入面板从按钮的矩形**长出**——裁剪区域从按钮矩形插值生长到整个面板（圆角同步放大），内容淡入 + 轻微放大，关闭时反向收回按钮。
- **分析按钮状态动画**：面板「分析并添加」提交后，右下角按钮原地转圈（加载）；分析成功变绿色对勾（弹性放大落定），失败变红色叹号（放大 + 左右轻抖），1.6s 后恢复新建图标。结果只通过按钮 + 震动反馈，不弹底部提示条。
- **成功添加日程通知**：日程成功落库后发一条系统通知——标题固定「成功添加日程」，正文列出该日程的**标题 / 时间 / 地点**（展开可见完整三行），下面带三个默认标签快捷按钮（文案跟随标签名，默认「紧急 / 中等 / 一般」）+ **「删除」按钮（2.13.0）**——点删除就把这条错识别 / 不想要的日程移进回收站（可恢复，和 App 内左滑删除同语义）。点按钮**不会拉起 App**：动作先写进原生队列，App 运行中立即生效、没运行则下次启动补上；Android 13+ 首次发送会自动申请通知权限，授予后把刚才那条补发出去。
- **日程提取失败通知（2.10.0）**：通知被本地模型判定为日程、但大模型没提取出结构化信息（未配置渠道 / 请求失败 / 模型认为不是日程）时，发一条「日程提取失败」通知——正文是「来源：内容」，展开能看到**来源 / 内容 / 原因**，点按回到 App 查看日志或把内容手动粘贴重新分析。原因文案来自 `ScheduleExtractor.lastError`，不再只记一句「渠道未配置或请求失败」。
- **通知图标与权限（2.10.0）**：状态栏小图标从旧日历图形换成与 App 图标同族的品牌剪影（便签卡 + 表盘指针，`assets/branding/notification_icon.svg` → `drawable-*/ic_stat_schedule.png`），通知内大图标直接用新版彩色 App 图标；**设置 → 通知权限** 新增「发送通知」卡片，显示是否已授权并可一键申请（Android 13+ 的 `POST_NOTIFICATIONS`，授权结果会实时刷新）。
- **通知提示音 + 图标修复 + 测试通知（2.10.1）**：通知渠道改用 `schedule_added_v2` / `schedule_extract_failed_v2`（`IMPORTANCE_HIGH` + 显式默认提示音 + 震动 + 呼吸灯），旧的 `schedule_added` 渠道在启动时删除——Android 渠道创建后声音/级别不可改，只能换新渠道，保证升级后**能听到提示音**；通知大图标改为从应用信息取 Drawable 再画 Bitmap（原来 `BitmapFactory.decodeResource(R.mipmap.ic_launcher)` 在 Android 8+ 解不出自适应图标位图），通知里能看到蓝紫渐变新图标；**设置 → 通知权限** 新增「发送测试通知」按钮，一点即可核对图标 / 提示音 / 权限。
- **每次启动自动检查更新（2.11.0）**：去掉「自动检查更新」开关和「24 小时最多一次」限流——**每次启动固定检查一次 GitHub Release**（`UpdatePromptHost` 不再读写 `update_last_check`，`AppSettings.autoUpdateCheck` 已移除）；点过「稍后」的版本仍不自动打扰，手动检查随时可用。
- **更新弹窗生长动画（2.11.0）**：打开时从 0.84 倍大小带一点回弹地长到原大小 + 淡入（`showGeneralDialog` + `ScaleTransition`）；检查中 → 发现新版本 → 下载 → 安装各阶段之间用 `AnimatedSwitcher` 淡入淡出，高度用 `AnimatedSize` 平滑变化。
- **深浅色切换过渡（2.11.0）**：新增 `AppPalette`（ThemeExtension，只存 0→1 进度），背景渐变 / 文字 / 卡片填充 / 描边 / 投影按进度插值；`MaterialApp.themeAnimationDuration` 设为 450ms `easeInOutCubic`，切换主题时整页颜色渐变过去而不是瞬间跳变。
- **首页状态条（2.11.0）**：通知状态条的刷新图标在刷新期间**持续旋转**（900ms / 圈），结束缓停归位；新增「大模型未配置」小条——没有任何可用渠道（Base URL / Key 没填全）时显示，点按直达「添加渠道」页，渠道正常后自动消失。
- **回收站（2.11.0，2.11.1 去底部提示条，2.12.0 按压放大 + 一键清空）**：`schedules` 增加 `deleted_at`（DB v5 迁移），删除变软删除；主页左下角与右下角 AI 按钮同款玻璃按钮（带条数角标）进入回收站；回收站卡片沿用主页设计，**左右滑都是「恢复」**，**长按按住 0.9s（红色进度条走满）永久删除**，中途松手取消；空回收站有独立空状态。2.11.1 起恢复 / 永久删除都**不再弹底部 SnackBar**——卡片消失 + 右上角「x 项」实时更新就是反馈，不再用提示条挡住列表。2.12.0 起：**长按卡片时整张卡片轻微放大 4%**（180ms `easeOutBack` 过冲后落定，松手弹回原大小，`Transform.scale` 不影响布局），按住的手感更明确；右上角新增与日志页同一套的 **长按「清空」胶囊**（1.5s 进度环走满 → 回收站全部永久删除，中途松手取消，走满后显示「已清空」；共用 `HoldToClearPill` 组件，不弹 SnackBar）。
- **关于页入口（2.11.0，2.11.1 修复）**：新增可点的「GitHub 地址」（**只显示 `hjy2008/TimeNote`**，浏览器打开 `https://github.com/hjy2008/TimeNote`）与「意见反馈」（`timenote@hjylock.top`，点按拉起邮件 App 写邮件，收件人 / 标题已填好；没有邮件 App 时提示手动发送）。2.11.1 修复：链接行的值改用 `Expanded` 占满剩余宽度，邮箱与仓库地址在窄屏上**完整展示**（原来 Spacer + Flexible 各分一半宽度会截断）；原生 `sendEmail` 不再用 `Uri.Builder().path()` 拼 mailto（会给收件人前面补一个 `/`），改为直接拼 `mailto:`，收件人不再变成 `/timenote@hjylock.top`。
- **日志页清空按钮按压动效（2.11.0，2.11.2 修复）**：日志页右上角「清空」按住时用 `PressScale` 弹性放大到 **1.3 倍**（`easeOutBack` 轻微过冲后落定），松手弹性弹回 1.0；`Transform.scale` 只做绘制级缩放，不改变 Row 布局。长按进度环走满 1.5s 才真正清空。**2.11.2 修复**：`AnimationController` 初值误写成 `1.0`（= 按到底），导致一进日志页按钮就是 1.3 倍大小，要按一次 / 松手后才恢复，退出再进又变大——初值改为 `0.0`（常态 1.0 倍）。
- **平滑过渡**：`GlassPageRoute` 页面转场（淡入+上滑+微缩放+纵深）、`FadeSlideIn` 卡片错峰入场。
- **主题切换**：设置 → 外观 → 浅色 / 深色 / 跟随系统，SQLite 持久化、即时生效；切换时颜色 450ms 渐变过渡（`AppPalette` 插值）。
- **应用内自动更新（2.11.0 起每次启动固定检查）**：启动后 3 秒静默检查 GitHub 最新 Release（**每次启动检查一次，不设开关、不设次数限制**）；有新版时弹窗列出更新说明与安装包大小，点「立即更新」经 `gh-proxy.org` 镜像下载（直连 GitHub 作兜底），进度条实时显示 MB；下载完先做**签名校验**——包名、版本、签名证书必须与当前应用一致，防止镜像劫持；然后弹出安装提示框：没有「安装未知应用」权限时先跳系统授权页，返回 App 自动继续，有权限就直接拉起系统安装器。点「稍后」的版本不再自动打扰。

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
- `android/app/src/main/kotlin/com/example/tasks_flutter/MessageGuard.kt`
- `android/app/src/main/kotlin/com/example/tasks_flutter/ListenerRebinder.kt`（重绑入口 / 授权状态查询 / 授权丢失提醒）
- `android/app/src/main/kotlin/com/example/tasks_flutter/ListenerRepair.kt`（自动重连状态机：requestRebind → 解绑重绑 → 组件开关升级 + 诊断）
- `android/app/src/main/kotlin/com/example/tasks_flutter/ListenerRepairReceiver.kt`（:keepalive 显式广播唤醒主进程做完整修复）
- `android/app/src/main/kotlin/com/example/tasks_flutter/ListenerWatchdog.kt`（运行期守护入口，转交 ListenerRepair）
- `android/app/src/main/kotlin/com/example/tasks_flutter/PackageReplacedReceiver.kt`
- `android/app/src/main/kotlin/com/example/tasks_flutter/ScheduleNotificationListener.kt`
- `android/app/src/main/kotlin/com/example/tasks_flutter/ScheduleActionReceiver.kt`（通知按钮：改优先级 / 删除）
- `android/app/src/main/kotlin/com/example/tasks_flutter/PendingScheduleActionStore.kt`（通知按钮动作队列）
- `android/app/src/main/kotlin/com/example/tasks_flutter/KeepAlive.kt`（保活总控：跨进程开关/心跳文件 / 快速复活 / 15 分钟闹钟 / JobScheduler / 唤醒主进程修复监听）
- `android/app/src/main/kotlin/com/example/tasks_flutter/KeepAliveService.kt`（后台常驻前台服务，独立进程 `:keepalive`，含心跳巡检）
- `android/app/src/main/kotlin/com/example/tasks_flutter/KeepAliveJobService.kt`（JobScheduler 保活周期任务，persisted）
- `android/app/src/main/kotlin/com/example/tasks_flutter/KeepAliveAlarmReceiver.kt`（15 分钟巡检 / 15 秒快速复活）
- `android/app/src/main/kotlin/com/example/tasks_flutter/BootReceiver.kt`（开机拉起常驻服务 + 恢复巡检）
- `android/app/src/main/kotlin/com/example/tasks_flutter/ApkInstaller.kt`（自动更新：安装权限查询 / 去授权 / APK 签名校验 / 拉起系统安装器）
- `android/app/src/main/AndroidManifest.xml`（合并 `<service ...NotificationListenerService>`、`<service ...KeepAliveService android:process=":keepalive">`、`<service ...KeepAliveJobService>`、`FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SPECIAL_USE` / `RECEIVE_BOOT_COMPLETED` / `REQUEST_INSTALL_PACKAGES` 权限、`MY_PACKAGE_REPLACED` / `BOOT_COMPLETED` receiver、保活巡检 alarm receiver（`:keepalive` 进程）与 FileProvider 声明）
- `android/app/src/main/res/drawable/ic_action_delete.xml`（通知「删除」按钮图标）
- `android/app/src/main/res/xml/file_paths.xml`（FileProvider 路径：`cache-path update/`，系统安装器据此读取缓存里的 APK）
- `android/app/src/main/res/`：`mipmap-*` 各密度图标、`mipmap-anydpi-v26/ic_launcher.xml`（自适应图标）、
  `drawable/ic_launcher_background.xml`（渐变底）；`drawable-*dpi/ic_stat_schedule.png`（通知状态栏小图标剪影）
  ——均由 `tools/generate_icons.py` 从 `assets/branding/` 下的 SVG 重新生成

### 7.2 运行

```bash
flutter run --dart-define=LLM_API_KEY=            # 不注入也行，先在 App 内「添加渠道」配置
```

首次启动会先看到 4 页「使用指引」（可跳过），跟着第 2 页的「去打开通知使用权」授权即可。
授权路径：系统「设置 → 通知 → 通知使用权」为本 App 打开（或点设置页「去授权」），
再在 App 设置里添加一个大模型渠道，即可开始识别通知。
首次成功添加日程时会请求「通知」权限（Android 13+），用于「成功添加日程」提醒与标签快捷按钮。
建议再到 **设置 → 消息保障** 把「自启动 / 关联启动 / 后台白名单」打开（尤其小米、华为等会清理后台的机型）：
否则关掉 App 或重启手机后，通知监听可能被系统冻结，时笺会漏消息。

### 7.3 模型（已随仓库提供）

`assets/models/structbert_zeroshot.onnx`（33.5MB）已导出。如需从模型重新生成：

```bash
pip install torch==2.5.1 transformers==4.48.3 onnx onnxruntime
python tools/export_onnx.py \
  --model-dir <damo/nlp_structbert_zero-shot-classification_chinese-tiny 目录> \
  --out assets/models/structbert_zeroshot.onnx
python tools/verify_onnx.py        # 独立验证
```

### 7.4 测试

```bash
flutter analyze          # 要求 error 数为 0（info/warning 不阻塞）
flutter test             # 分词器 / 手势 / 浮层 / 长按菜单 / 手动输入 / 置顶 / 标签 / 标签设置 / 默认筛选 / 标签过滤生长 / 渠道持久化 / 兼容协议选择 / 隐私政策 / 标签拖拽排序 / 详情页编辑（自绘日历） / 通知标签同步 / 通知 (含标签按钮+删除) / 消息保障 (含后台常驻独立进程) / 通知状态条 / 自动更新 / 提取失败原因 / 更新弹窗 / 弹窗动画 / 主题过渡 / 大模型状态条 / 回收站 / 关于页链接行 / 按压回弹 / 长按清空 / 首次使用指引 / 监听重连状态与诊断 共 185 例
```

> Termux 上 Flutter 引擎缓存缺 `libvk_swiftshader.so` 时 `flutter test` 起不来（headless 测试专用，不影响 APK 打包），
> 需给 `$FLUTTER/bin/cache/artifacts/engine/linux-arm64/` 补一个空实现的 `libvk_swiftshader.so`，
> 并以 `LD_LIBRARY_PATH=<该目录> flutter test` 运行。具体步骤见本地 `sop.md` §7（SOP 不随仓库发布）。

### 7.5 GitHub 远程仓库与推送

仓库：<https://github.com/hjy2008/TimeNote>（公开，默认分支 `main`）。
本地分支叫 `master`，推送时映射到远端 `main`：

```bash
# 首次（任意一台机器配一次）
git remote add github git@github.com:hjy2008/TimeNote.git
git push -u github master:main

# 之后每完成一次提交
git push github master:main
```

- **认证**：用 SSH key。把 `~/.ssh/id_ed25519.pub` 加到 GitHub → Settings → SSH and GPG keys
  （已在账号里就跳过）；Termux 里放同一把私钥 `~/.ssh/id_ed25519` 并 `chmod 600`，
  用 `ssh -T git@github.com` 确认（应回 `Hi hjy2008!`）。
- **拉取**：`git fetch github && git reset --hard github/main`（本地无改动时）
  或 `git pull github main`（需要合并）。
- **克隆**：`git clone git@github.com:hjy2008/TimeNote.git`。
- **体积**：首次推送 / 克隆约 64MB（含 `assets/models/structbert_zeroshot.onnx` 34MB），
  慢属正常；GitHub 单文件上限 100MB，该模型没问题。
- **别提交**：`~/hanjingyun.jks`（签名材料）、`.env`、APK；`.gitignore` 已排除 `build/`、`.dart_tool/`、
  `*.jks`、`*.keystore` 与 `android/key.properties`。

> ⚠️ **历史说明（2026-11-28）**：本仓库历史已用 `git filter-repo` 清洗，移除了曾随早期提交公开的本地文档
> `sop.md`（含本机路径/口令）以及旧版 README 中关于模型导出与验证的章节，全部 commit 哈希已重写。**旧的 clone / 本地副本需要重新 clone**，
> 或执行 `git fetch --force github && git reset --hard github/main`。GitHub 仍可能缓存旧 commit（按 SHA 可短期访问），
> 需要绝对清除可向 GitHub Support 提交请求。

### 7.6 安装包与发布（2.9.0 起）

2.9.0 起安装包做了体积优化，并换用新的签名密钥：

| 项 | 值 |
|---|---|
| 架构 | 仅 `arm64-v8a`（构建带 `--target-platform android-arm64`，并过滤 onnxruntime 插件自带的其他 ABI） |
| 体积 | 106.9 MB → **63.4 MB**（arm64 单架构 + `--obfuscate --split-debug-info`；其中约 34 MB 是端侧 ONNX 模型，已接近下限） |
| 签名 | `hanjingyun.jks`，证书 SHA-256 `3452C09D…D767A20E`（2.8.0 及更早用的是旧密钥） |
| 升级 | **签名变了，2.8.0 及更早版本不能覆盖安装**：先卸载旧版再装 2.9.0（会清空本地日程数据）；2.9.0 起同签名可覆盖升级 |
| 更新 | 2.10.0 起可在 App 内自动更新（见 §7.7）；Release 资产名固定 `tasks-shijian-<版本>.apk` |
| 发布 | 每次发版打 tag 并上传 GitHub Release：<https://github.com/hjy2008/TimeNote/releases> |

### 7.7 应用内自动更新（2.10.0 起）

更新链路（`lib/services/update/` + `ApkInstaller.kt`）：

1. **检查**：每次启动 3 秒后静默请求
   `https://gh-proxy.org/https://api.github.com/repos/hjy2008/TimeNote/releases/latest`
   （镜像失败自动回退直连 GitHub API），与 `AppConstants.appVersion` 比较版本号；
   **每次启动都查一次，没有开关也不限次数**；用户点「稍后」的版本不再自动打扰。
2. **下载**：安装包地址经 `gh-proxy.org` 镜像加速（`https://gh-proxy.org/<原始下载地址>`），
   失败回退直连；边下边显示进度与 MB，文件落在 App 缓存目录 `update/` 下。
3. **校验**：下载完成后由原生解析 APK，校验 **包名 + versionName + 签名证书** 与当前应用完全一致，
   不一致直接删除并拦截（防镜像劫持替换安装包）。
4. **安装**：弹出安装提示框 → 若没有「安装未知应用」权限，先跳系统授权页，返回 App 自动继续；
   有权限则通过 FileProvider 交给系统安装器（`REQUEST_INSTALL_PACKAGES` 权限已在 manifest 声明）。

入口：**设置 → 软件更新**（状态展示 + 手动检查；自动检查是固定行为，不设开关）；发版时 Release 资产请保持
`tasks-shijian-<版本>.apk` 命名，否则自动更新会按约定文件名拼地址（仍可用，但建议统一）。

> 注意：自动更新走第三方镜像 `gh-proxy.org` 加速，所以下载后必须过签名校验；校验失败时可在弹窗里
> 打开 GitHub 发布页手动下载。

---

## 8. 已知限制 / 后续

- [ ] `onnxruntime` Dart 插件的张量 API 可能随版本略有差异，首次接入需按版本微调 `zero_shot_classifier.dart` 的 `OrtValueTensor` 调用。
- [x] 卡片式 UI（GlassCard）替代液态玻璃：移除 `BackdropFilter`、离屏折射采样与 FragmentProgram 着色器，渲染更轻。
- [ ] Dart BERT 分词器覆盖常用中英文与标点；如需 100% 覆盖罕见 Unicode，可对照 `test/fixtures` 扩展用例。
- [ ] 可增加：日程提醒通知、周视图、按 App 配置监听开关、标签排序 / 归档。
- [ ] 标签自定义图片存在 App 私有目录（`files/tag_icons/`，最长边 256px）：清除应用数据 / 卸载会一并丢失（标签本身在 SQLite 设置表里）。
- [ ] 自动重连若把「解绑重绑 / 组件开关」都用过仍不恢复，说明系统把监听软禁用了：需要用户手动把「通知使用权」关掉再打开一次（页面会提示「需手动处理」，并可复制诊断反馈）。
- [ ] 国产 ROM 的「强行停止」/ 自启动策略无法在 App 内绕过：被强行停止后要等用户打开 App；「开机自启」依赖系统把 `BOOT_COMPLETED` 送进来（需在厂商设置里允许「自启动」）；Android 12+ 后台启动前台服务受限，打开「后台白名单」后后台复活成功率最高。
- [ ] iOS 端需替换通知监听实现（Notification Service Extension / 通知中心不可通用）。

---

## 8.5 更新日志（近期 git 变更）

- **标签拖拽排序 + 通知标签同步 + 详情页编辑（2.18.0）**：
  - **标签排序**：设置 → 标签页改为 `ReorderableListView`，长按标签行即可拖动调整顺序（松手立即持久化到 `tags_json`）；日程页标签过滤条、卡片长按菜单、详情页标签都按 `AppSettings.tags` 顺序渲染，改完顺序自动一一对应。测试新增 `tag_reorder_test.dart` 5 例（往后 / 往前拖、越界不动、设置页拖拽回调重排、日程页过滤条顺序跟随）。
  - **修 bug**：之前「成功添加日程」通知上的标签按钮写死为默认三档的固定顺序和名字，用户在设置里改名 / 加自定义标签 / 排序都不生效（只剩「一般 紧急 中等」）。现在 Dart 按设置顺序传 `tagButtons: [{id, name}]`（最多 3 个），原生按钮回传标签 id，Dart 按 id 应用；标签被删除时回落默认标签，旧版 `priority` 数值队列仍兼容。测试新增 3 例（按钮顺序 / 名称 / id 同步、标签多于 3 个时取前 3、tag_id 应用与删除回落）。
  - **详情页编辑**：详情页右上角「编辑」可改标题、地点（纯文本）与时间：时间选择是**自绘面板**（`date_time_picker_sheet.dart`，年月翻页 + 星期表头 + 日期网格 + 时/分滚轮），不调用系统 / Material 的 DatePicker / TimePicker；可清除回「时间待定」，新开始时间晚于结束时间时自动清空结束时间；保存写 SQLite 并刷新主页排序 / 分组。测试 `detail_edit_test.dart` 8 例（只读无入口、标题地点、自绘日历选日期并保留时分、时间待定默认当月、取消不改时间、清除时间、空标题提示、主页打开详情编辑后仓库同步）。
  - 测试 169 → **185 例**；analyze 0 error；版本 `2.18.0+31`；已发布 GitHub Release **v2.18.0**（资产 `tasks-shijian-2.18.0.apk`，63,986,248 B，sha256 `c07eb7c6…b38642`）。升级：2.17.0 → 2.18.0 同签名覆盖安装，数据保留。

- **首次启动隐私政策（2.17.0）**：- **首次启动隐私政策（2.17.0）**：
  - 首次打开 App（含从旧版本升级上来的用户）先展示隐私政策页：完整说明处理哪些信息、数据怎么处理、存在哪里、权限用途、删除与保留；点「同意并继续」后进入原有 4 页使用指引 / 主页，点「不同意，退出」直接退出 App、不采集任何数据。
  - 同意状态存 SQLite `privacy_accepted`（`AppSettings.privacyAccepted`），之后启动不再打断；设置 → 关于新增「隐私政策」入口可随时回看（只读模式，按钮为「我已了解」）。
  - 文案明确 App 真实行为：全部本地判断、无自建服务器、无广告/统计/崩溃 SDK、唯一外发是用户自己配置的大模型渠道；应用英文名统一为 **TimeNote**。
  - 测试新增 `privacy_policy_test.dart` 5 例（首次展示 / 同意进入指引 / 已同意直接进 App / 拒绝退出且不记录 / 设置只读回看），164 → **169 例**；analyze 0 error。
  - 升级：2.16.2 → 2.17.0 同签名可覆盖安装；升级后首次打开会看到一次隐私政策。

- **渠道选择持久化 + 兼容协议选择修复（2.16.2）**：
  - **当前渠道持久化**：`ChannelRepository` 之前只在内存里记 `_activeId`，重启后 `load()` 直接回落到列表第一个——切完渠道再打开 App 又变回旧的。现在「当前渠道 id」存进 SQLite settings（`active_channel_id`）：冷启动先读它并校验渠道还在，删除当前渠道 / 数据损坏时回落第一个并写回，`setActive` 即时持久化。测试新增 5 例（`channel_active_persistence_test.dart`：首次默认第一个并写回 / 重启恢复 / 删除后回落 / 无效 id / 脏数据回落）。
  - **兼容协议选择**：三个协议胶囊原来放在 `Row` 里，窄屏会把第三个「Responses」挤出卡片外导致点不到；改成 `Wrap` 自动换行 + `HitTestBehavior.opaque` 放大点按区域 + 最小高度 42，未选中文字对比度 0.60 → 0.72；选中后下方显示该协议请求端点提示（也解释「Responses」是 OpenAI 新版 Responses API）。测试新增 3 例（`llm_protocol_ui_test.dart`：三协议点选并保存 / 320dp 窄屏不溢出且第三个可点 / 提示跟随切换）。
  - 升级：2.16.1 → 2.16.2 同签名可覆盖安装。

- **标签过滤切换也生长 + 置顶卡补动画（2.16.1）**：2.16.0 只让分组卡片在过滤条件变化时重新生长，而按标签过滤后往往只剩一两条日程——最显眼的「最近」置顶卡不在 `FadeSlideIn` 里，看起来像「标签过滤没有动画」。这版给置顶区外层也包一层同款生长入场（`fromScale: 0.86` + 淡入 + 上滑 12px，520ms）；key 只带过滤签名 `enter-<filter>|<tag>-pinned`，置顶换人时 key 不变，`PinnedSection` 内部的交叉切换动画照常工作。切标签过滤时也清掉进行中的退场状态（与切换完成状态筛选一致）。测试新增「切换标签过滤时，置顶卡也播生长 + 淡入动画」1 例，155 → **156 例**。
  - 升级：2.16.0 → 2.16.1 同签名可覆盖安装。

- **切换过滤器时列表重新生长（2.16.0）**：在「全部 / 未完成 / 已完成」或标签过滤器之间切换时，重新出现的日程卡片会播「从 0.86 倍生长到原大小（easeOutBack 轻微过冲）+ 淡入 + 上滑 12px」的入场动画，按 40ms 错峰（最多 360ms），不再瞬间整体替换。实现：`FadeSlideIn` 新增可选 `fromScale`（默认 1.0，行为不变）；主页 `_buildGroups` 的卡片 key 带上过滤条件签名（`_listSignature`），过滤条件变化时卡片重新挂载即重播动画。测试新增「切换过滤器时，新出现的卡片播生长 + 淡入动画」1 例，154 → 155 例；2.16.1 再补「切换标签过滤时置顶卡也生长」1 例 → **156 例**。
  - 升级：2.15.1 → 2.16.0 同签名可覆盖安装。

- **完成退场动画补齐反向（2.15.1）**：2.15.0 只做了「未完成里标记完成后收缩消失」；这版把「已完成里取消完成」也做成同样效果——卡片先恢复成未完成的样子（去掉划线、正常图标 + 弹簧回弹），再向中间收缩淡出、高度收起后消失。主页退场状态改为记录切换前后的两份快照（`_ExitingToggle`），置顶选择用切换前状态，避免动画中途置顶换人；`ScheduleCard` 参数改名 `exitOnToggle` / `onExitFinished`（语义从「完成后退场」泛化为「状态切换后退场」）。测试新增「已完成里取消完成」1 例，153 → **154 例**。
  - 升级：2.15.0 → 2.15.1 同签名可覆盖安装。

- **标签体系 + 默认筛选 + 时间排序 + 完成退场动画（2.15.0）**：
  - **标签**：把「优先级」升级为可自定义标签（默认仍为紧急 / 中等 / 一般）。设置 →「标签」可增删标签、改名（≤10 字）、换颜色（12 色板）、换图标（32 个内置图标或从相册选一张图片，原生侧缩到 256px 存 `files/tag_icons/`），并可指定默认标签。日程落库改存 `tag_id`（DB v6：新增列 + 旧 `priority` 0/1/2 自动映射 normal/medium/urgent）；卡片左侧、过滤器、详情页、长按菜单全部跟随标签，「成功添加日程」通知三个快捷按钮的文案也跟随标签名。
  - **默认筛选**：设置页新增「默认筛选」（全部 / 未完成 / 已完成，在标签设置之前）。日程页进入时默认选中该项，并把它排在筛选条最前面；设置改动后回到日程页立即切换。
  - **列表排序修复**：严格按日程里提取出的开始时间升序——今天 → 明天 → 以后 → 过去的日期（最近的过去优先）→「时间待定」；同一天内从早到晚，开始时间相同再按接收时间。「时间待定」不参与「最近」置顶。纯函数 `compareByScheduleTime` / `scheduledDayOf` 落在 `features/home/schedule_order.dart`。
  - **完成退场动画**：在「未完成」筛选里标记完成后，卡片先原地变完成态（划线 + 灰勾 + 弹簧回弹），再向中间收缩淡出、高度收到 0，下方卡片平滑补位后才移除；「全部」筛选里标记完成则保留卡片。
  - **设置页顺序**：默认筛选 → 标签 → 外观 → 识别阈值 → 通知权限 → 消息保障 → 大模型渠道 → 长按菜单 → 滑动操作 → 日志 → 软件更新 → 关于。
  - 测试：新增 `tag_model_test.dart`（9）/ `tag_ui_test.dart`（10）/ `tag_settings_test.dart`（7）/ `home_time_sort_test.dart`（2）/ `home_default_filter_test.dart`（4）/ `home_done_exit_test.dart`（2），`schedule_order_test.dart` 补 6 例排序用例，121 → **153 例**，全部通过；`flutter analyze` 0 error。
  - 升级：2.14.2 → 2.15.0 同签名可覆盖安装；旧数据自动迁移（`priority` 0/1/2 → 一般 / 中等 / 紧急）。

- **通知监听重连状态机：多次尝试连不上（2.14.2）**：
  - **现象**：通知使用权明明开着，但监听服务断开后，App 里「重新连接」点很多次、也等过自动重连，还是显示「未连接」；部分机器要手动去系统设置把「通知使用权」关掉再打开才恢复。
  - **根因**：之前所有重连都只有 `NotificationListenerService.requestRebind()` 一招。系统在底层拒绝重绑（绑定状态卡死 / 监听被系统软掉线 / 监听组件被优化器禁用）时，重复调用同一个 API 永远不会成功；而且主进程被杀后，能执行重连的代码就不在了。
  - **修复**：① 新增 `ListenerRepair` 状态机，按失败时长逐级升级：`requestRebind`（2s→4s→8s）→ 失败 45s 用 `requestUnbind` 解掉旧绑定再重绑 → 失败 90s **开关监听组件**（`setComponentEnabledSetting` 禁用 600ms 后恢复，`DONT_KILL_APP` 不杀进程，8 分钟最多一次）；持续失败 5 分钟标记「需手动处理」。② 组件被系统 / 优化器直接禁用时，先直接启用再重绑。③ 失败状态与计数持久化，进程被杀重新拉起后接着升级，不会每次从 0 开始。④ `:keepalive` 常驻服务发现监听心跳过期，改为发**显式广播**唤醒主进程（`ListenerRepairReceiver`，显式广播不受 Android 8+ 后台广播限制），在主进程执行完整升级修复。⑤ 收到通知时也刷新监听心跳（真实活性，10s 节流）。
  - **UI**：消息保障页「通知使用权」卡片显示「重连中（第 N 次）」/「需手动处理（建议手动关开一次通知使用权）」；新增「复制诊断」（状态 / 失败次数 / 组件状态 / 最近 40 条修复事件，不含通知内容）。
  - 测试：新增 3 例（监听状态与尝试次数解析 / 诊断文本 / 需手动处理时的复制诊断入口），118 → **121 例**，全部通过；`flutter analyze` 0 error。
  - 升级：2.14.1 → 2.14.2 同签名可覆盖安装。

- **常驻通知丢失自愈（2.14.1）**：
  - **现象**：后台常驻开着，有时候进入 App 后，通知栏里那条「时笺正在后台监听通知」不见了，要重新开关一次后台常驻才回来。
  - **根因**：`KeepAlive.start()` 里用 `isRunning()` 判断「服务在跑」就直接 return——`Service` 还活着，但通知已经被 ROM / 系统清掉了（划掉最近任务、清理通知栏等），于是进 App 时不会重新贴通知；另外部分 ROM 在划掉最近任务时会顺手清掉该 App 的常驻通知。
  - **修复**：① `KeepAlive.start()` 不再因服务在跑就跳过，每次进前台 / 巡检都发一次 `startForegroundService`，服务收到 intent 会重新 `startForeground` 把通知贴回来；② `KeepAliveService.onTaskRemoved` 立即重贴一次；③ 服务 watchdog 每 20s 用 `getActiveNotifications()` 检查常驻通知是否还在，丢了 60s 内自动补回（渠道被设为关闭 / 没有通知权限时跳过，避免无效重贴）；④ 通知加 `setOnlyAlertOnce(true)`，重贴不会重复提醒。
  - 测试：Dart 无行为变更，仍 **118 例**；真机验收：常驻开启时反复进入 App / 从最近任务划掉再进，通知栏的常驻通知应始终在。
  - 升级：2.14.0 → 2.14.1 同签名可覆盖安装。

- **独立进程保活：划掉后台不再断通知 + 开机自启（2.14.0）**：
  - **根因**：2.13.0 的 `KeepAliveService` 与主界面同进程，用户从最近任务「划掉时笺」时整个任务被移除，常驻服务被连坐——常驻通知跟着消失、通知监听也断掉；进程被杀后的自愈入口只有 15 分钟闹钟，最长 15 分钟才恢复。
  - **独立进程**：`KeepAliveService` / `KeepAliveAlarmReceiver` / 新增 `KeepAliveJobService` 全部声明 `android:process=":keepalive"`，`stopWithTask=false` + `START_STICKY`；划掉最近任务只杀主界面进程，常驻静音通知与巡检继续运行。
  - **跨进程心跳**：`KeepAlive` 改用 `filesDir` 小文件做跨进程状态（`keepalive_enabled` / `keepalive_service.hb` / `keepalive_listener.hb`）——SharedPreferences 有进程内缓存、不可靠；`ScheduleNotificationListener` 连上后每 15s 写监听心跳，常驻服务每 20s 写服务心跳并检查监听心跳，超过 60s 未更新（主进程被杀 / 监听断了）就 `requestRebind`，系统会重新拉起主进程绑定监听，恢复时间从 15 分钟压到 1 分钟内。
  - **复活链**：服务 `onDestroy` / `onTaskRemoved` 排 `setAndAllowWhileIdle` 15 秒快速复活；15 分钟 `InexactRepeating` 巡检（改用 `ELAPSED_REALTIME_WAKEUP`，CPU 休眠也能送达）；新增 `JobScheduler` periodic + `setPersisted(true)` 任务（重启后系统自动恢复，不依赖开机广播是否被 ROM 拦截）。
  - **开机 / 更新自愈**：`BootReceiver` / `PackageReplacedReceiver` 直接拉起常驻服务（`ACTION_BOOT_COMPLETED` / `ACTION_MY_PACKAGE_REPLACED` 是 Android 12+ 官方文档列出的「允许后台启动前台服务」豁免场景），并补排闹钟 + JobScheduler。
  - **UI**：消息保障页「后台常驻」文案改为「独立进程 / 划掉后台不断」，提示卡新增「划掉后台」说明、后台白名单补「允许后台拉起前台服务」；使用指引第 3 页同步；打开后台常驻后等 350ms 再刷新状态，避免刚开就显示「未运行」。
  - 测试：Dart 侧只有文案 / 延时调整，无新增用例，仍为 **118 例**；原生行为需真机验证——安装后从最近任务划掉时笺，常驻通知应仍在，主进程被杀后 1 分钟内监听自动恢复。
  - 升级：2.13.0 → 2.14.0 同签名可覆盖安装。

- **首次使用指引 + 通知监听保活 + 通知「删除」按钮（2.13.0）**：
  - **首次使用指引**：新增 `lib/features/onboarding/guide_page.dart`，第一次打开 App 进入 4 页引导（通知变日程 / 打开通知使用权 / 后台保活 / 日常手势），底部圆点 + 「下一步」，最后一页「开始使用」；右上角「跳过」。看完 / 跳过写入 SQLite（`onboarding_done`，`AppSettings.onboardingDone`），之后启动直接进主页；`app.dart` 用 `_RootGate` 按该标记在引导与主页间切换（360ms 淡入淡出）。设置 → 关于新增「使用指引」入口可随时重看（从设置打开时按钮为「关闭 / 完成」，看完 `Navigator.pop`）。
  - **通知监听保活（重点）**：定位到后台掉线的根因是「`NotificationListenerService` 进程被杀 → 监听解绑」，而原来只有 App 运行期的巡检能重连，进程一死就完全没人管。2.13.0 补三层：① `KeepAliveService` 后台常驻前台服务（`specialUse` 类型 + `IMPORTANCE_MIN` 静音通知，进程钉在前台优先级，`START_STICKY`）；② `ScheduleNotificationListener.onListenerDisconnected` 立即 `requestRebind` 并按 1s→2s→4s→8s 退避最多 8 次；③ `KeepAlive` 15 分钟 `InexactRepeating` 闹钟 → `KeepAliveAlarmReceiver`（进程被杀后由广播拉起再重绑），`BootReceiver` / `PackageReplacedReceiver` 负责开机 / 更新后重新排期。消息保障页新增「后台常驻」开关（默认开，可一键关闭并撤掉通知），进度变成 x/5；vivo / iQOO 增加「后台耗电管理 → 允许后台高耗电」提示。
  - **通知「删除」按钮**：`showScheduleAdded` 的通知从 3 个优先级按钮扩到 4 个（紧急 / 中等 / 一般 / 删除，`ic_action_delete` 白色垃圾桶矢量图标）；`PriorityActionReceiver` / `PendingPriorityStore` 重构为 `ScheduleActionReceiver` / `PendingScheduleActionStore`（动作队列支持 `{type: priority}` 与 `{type: delete}`，删除为终态会清掉同日程旧动作，兼容 2.12 旧队列格式）；Dart 侧 `ScheduleNotifier` 新增 `onDelete` 回调，`applyPending` 按 type 分发，`main()` 绑定 `scheduleRepo.remove`（进回收站可恢复）。MethodChannel 方法 `consumePendingPriorityActions` → `consumePendingScheduleActions`、原生回调 `onPriorityAction` → `onScheduleAction`（Dart 兼容旧名）。
  - 测试：新增 `onboarding_guide_test.dart`（首屏 / 逐页翻到最后一页 / 跳过 / 消息保障入口 / 设置重看文案 5 例）；`message_guard_test.dart` 补后台常驻开关与服务未运行提示 2 例并更新 x/5 计数；`schedule_notifier_test.dart` 补通知「删除」动作 1 例、改用新队列方法；共 110 → **118 例**。
  - 原生新增：`KeepAlive.kt` / `KeepAliveService.kt` / `KeepAliveAlarmReceiver.kt` / `BootReceiver.kt` / `ScheduleActionReceiver.kt` / `PendingScheduleActionStore.kt`、`res/drawable/ic_action_delete.xml`；Manifest 增加 `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SPECIAL_USE` / `RECEIVE_BOOT_COMPLETED` 权限与常驻服务 / 开机 / 巡检 receiver。
  - 升级：2.12.0 → 2.13.0 同签名可覆盖安装；第一次打开会看到使用指引（老用户升级后也会看到一次，属预期）。

- **回收站：长按按压放大 + 一键清空（2.12.0）**：
  - **长按卡片轻微放大**：按住回收站卡片（长按删除单条）时，卡片在 180ms 内放大到 1.04 倍（`easeOutBack` 略微过冲后落定），松手弹性回到原大小；`Transform.scale` 只做绘制级缩放，不影响 Dismissible 滑动 / 列表布局。
  - **长按一键清空**：回收站标题栏右侧新增「清空」胶囊，交互与日志页完全一致——**按住 1.5s 进度环走满**才执行（中途松手进度环倒退归零、不误删），走满震动一次 + 按钮左右轻震 + 变成「对勾 + 已清空」，2.4s 后恢复；清空 = 回收站内日程全部永久删除（`ScheduleRepository.purgeAll()` / `AppDatabase.deleteAllTrashedSchedules()`），不弹底部 SnackBar。
  - **抽公共组件**：日志页原来的私有长按清空实现抽成 `lib/core/theme/hold_to_clear_pill.dart` 的 `HoldToClearPill`（可配置文案 / 图标 / 完成文案 / hold 时长），日志页与回收站共用，日志页行为不变。
  - 测试：新增 `hold_to_clear_pill_test.dart`（走满触发 / 中途松手取消 / 完成文案可配置 3 例）、`trash_page_test.dart` 补 2 例（长按清空整个回收站且无 SnackBar、长按卡片放大后弹回且未走满不删除），共 105 → **110 例**。
  - 升级：2.11.2 → 2.12.0 同签名可覆盖安装。
- **日志页「清空」按钮一进页面就放大 1.3 倍（2.11.2）**：
  - 现象：进入日志页时右上角「清空」按钮明显偏大（文字也大一号）；长按清空一次（或轻点一下）后恢复原大小，退出再进又变大。
  - 原因：`PressScale` 的 `AnimationController` 初值写成 `value: 1.0`，而 1.0 表示「按到底」——首帧就按 `1 + (1.3-1) × 1 = 1.3` 倍绘制；按下 / 松手把控制器归零后才回到 1.0 倍。
  - 修复：初值改为 `0.0`，常态即 1.0 倍，只有按住时才从 1.0 → 1.3（`easeOutBack` 过冲后落定）。
  - 测试：新增 `press_scale_test.dart`（未按 1.0 倍 / 按住 1.3 倍 / 松手回 1.0 / `onTap` 回调），共 101 → **105 例**；把初值改回 1.0 该测试会直接失败（已实测）。
  - 升级：2.11.1 → 2.11.2 同签名可覆盖安装。
- **关于页链接 / 邮件 / 更新区文案（2.11.1）**：
  - 关于页「GitHub 地址」只显示 `hjy2008/TimeNote`（点按仍打开完整仓库页）；「意见反馈」邮箱完整展示。
  - 修复：链接行值原来由 `Spacer` + `Flexible` 平分宽度，长邮箱 / 仓库地址被省略号截断——抽出 `AboutLinkRow`（`Expanded` 占满剩余宽度，右对齐）。
  - 修复：点「意见反馈」拉起邮件 App 时收件人前面多一个 `/`（`Uri.Builder().scheme("mailto").path(to)` 会补斜杠）——原生改为直接拼 `mailto:<收件人>?subject=<编码后的标题>`。
  - 精简：**设置 → 软件更新** 去掉「无需设置：每次启动都会静默检查…」整段说明，只保留状态行 + 「每次启动自动检查更新」一行 + 按钮。
  - 回收站：恢复 / 永久删除后**不再弹底部 SnackBar**，只靠卡片消失 + 右上角计数刷新反馈（测试断言 `find.byType(SnackBar)` 为空）。
  - 测试：新增 `about_link_row_test.dart`（GitHub 只显示 owner/repo、窄卡片下邮箱完整不截断、点按回调），共 98 → **101 例**。
  - 升级：2.11.0 → 2.11.1 同签名可覆盖安装。
- **固定每次启动检查更新 + 动画/状态条/回收站/反馈（2.11.0）**：
  - **自动更新**：去掉「自动检查更新」开关与 24 小时限流，**每次启动固定静默检查一次**（`UpdatePromptHost` 不再读写 `update_last_check`，`AppSettings.autoUpdateCheck` 移除）；「稍后」的版本仍不自动打扰。
  - **更新弹窗生长动画**：`showGeneralDialog` + 0.84→1 缩放（轻微回弹）+ 淡入入场；阶段之间 `AnimatedSwitcher` 淡入淡出 + `AnimatedSize` 高度平滑过渡。
  - **深浅色切换过渡**：新增 `AppPalette`（ThemeExtension，存 0→1 进度），背景渐变 / 文字 / 卡片 / 描边 / 投影按进度插值；`themeAnimationDuration` 450ms `easeInOutCubic`。
  - **通知状态条刷新旋转**：刷新期间刷新图标持续旋转（900ms / 圈），结束缓停归位；修复「转半圈突然跳回」。
  - **大模型状态条**：主页顶部新增同款小条——没有可用渠道时显示「大模型未配置，点按添加渠道」，点按直达添加渠道页，渠道正常后自动消失。
  - **回收站**：`schedules` 增加 `deleted_at`（DB v5），删除改为软删除；主页左下角新增与 AI 按钮同款的回收站按钮（角标显示条数）；回收站卡片左右滑都是恢复、长按按住 0.9s 永久删除（松手取消），有独立空状态。
  - **关于页**：新增可点的「GitHub 地址」与「意见反馈」（`timenote@hjylock.top`，点按拉起邮件 App 写邮件，收件人 / 标题已填好）。
  - 修复：`MessageGuardController` 查询原生状态 / 本地设置增加超时，原生无响应时状态条不会一直卡在「正在刷新」。
  - 测试：新增 `theme_palette_test.dart`（调色板插值 + MaterialApp 主题动画）、`llm_channel_status_chip_test.dart`（显示 / 隐藏 / 点按进添加页）、`trash_page_test.dart`（空状态 / 左右滑恢复 / 长按永久删除 / 主页入口），`update_dialog_test.dart` 补生长动画与阶段过渡，`home_notification_status_test.dart` 补刷新图标旋转，共 82 → **98 例**。
  - 升级：2.10.1 → 2.11.0 同签名可覆盖安装（数据库 v4 → v5 自动迁移）。
- **通知提示音 / 图标修复 + 测试通知（2.10.1）**：
  - 提示音：通知渠道换新 ID（`schedule_added_v2` / `schedule_extract_failed_v2`），`IMPORTANCE_HIGH` + 显式默认提示音 + 震动 + 呼吸灯；启动时删除旧的 `schedule_added` / `schedule_extract_failed` 渠道（Android 渠道创建后不可修改声音，旧渠道可能被 ROM 建成静音）。
  - 图标：`setLargeIcon` 改为用 `applicationInfo.loadIcon()` 的 Drawable 绘制 Bitmap（`BitmapFactory.decodeResource` 在 Android 8+ 解不出自适应图标），通知里稳定显示新版彩色图标。
  - 设置 → 通知权限 新增「发送测试通知」按钮，一键核对新图标 / 提示音 / 权限；新增 `schedule_notifier_test.dart`「showTestNotification」用例（共 82 例）。
  - 升级：2.10.0 → 2.10.1 同签名可覆盖安装。
- **应用内自动更新 + 通知体验补全 + 新通知图标（2.10.0）**：
  - **自动更新**：新增 `services/update/`（`UpdateService` + `ApkInstaller` 通道）与原生 `ApkInstaller.kt`——启动后 3 秒静默检查 GitHub 最新 Release（经 `gh-proxy.org` 镜像、失败回退直连，24 小时最多一次），发现新版弹更新弹窗 → 镜像下载（带进度，失败回退直连）→ 校验包名/版本/**签名证书**（防镜像劫持）→ 安装提示框：无「安装未知应用」权限先跳系统授权页、返回 App 自动继续，有权限直接经 FileProvider 拉起系统安装器。「稍后」的版本不再自动打扰；**设置 → 软件更新** 可关自动检查 / 手动检查。manifest 新增 `REQUEST_INSTALL_PACKAGES` 权限、FileProvider（`res/xml/file_paths.xml`）与 `res/drawable-*` 通知图标。
  - **申请发送通知权限**：设置 → 通知权限 新增「发送通知」卡片（Android 13+ `POST_NOTIFICATIONS`），显示已开启/未开启并可一键申请；原生 `requestNotificationPermission` 改为等用户作答后回真实结果，返回 App 自动重查状态。
  - **提取失败也发通知**：`ScheduleExtractor` 增加 `lastError`（未配置渠道 / 调用失败 / 模型认为不是日程），管线 `failed` 事件带上原因并在后台发「日程提取失败」通知（来源 / 内容 / 原因，点按回 App 看日志或手动补录）；日志页失败条目也显示具体原因。
  - **通知图标换新**：状态栏小图标从旧日历矢量图换成与 App 图标同族的品牌剪影（便签卡 + 表盘指针，`assets/branding/notification_icon.svg` → 各密度 `ic_stat_schedule.png`），通知内大图标使用新版彩色 App 图标；`tools/generate_icons.py` 一并生成通知图标。
  - 测试：新增 `update_service_test.dart`（版本比较 / Release 解析 / 镜像地址）与 `schedule_extractor_test.dart`，`schedule_notifier_test.dart` 补提取失败通知用例，新增 `update_dialog_test.dart`（新版本说明 / 下载完成安装提示 / 已是最新），共 66 → **81 例**。
- **新图标 + 安装包瘦身 + 换签名密钥（2.9.0）**：
  - 图标：SVG 设计（`assets/branding/app_icon.svg`：蓝紫渐变底 + 白色便签 + 蓝色表盘 + 通知红点），`tools/generate_icons.py` 生成 5 档 mipmap PNG 及自适应图标（`mipmap-anydpi-v26` + 渐变 `drawable/ic_launcher_background.xml`）；README 顶部直接展示。
  - 瘦身：只发 `arm64-v8a` 单架构（去掉 armeabi-v7a / x86_64 约 43MB），开启 `--obfuscate --split-debug-info`；onnxruntime 插件自带的 v7a/x86_64 `.so` 用 `defaultConfig.ndk.abiFilters` 过滤（73.4MB → 63.4MB，合计 106.9MB → 63.4MB）。
  - 签名：改用 `hanjingyun.jks`（SHA-256 `3452C09D…D767A20E`）；与旧包签名不同，**覆盖安装会失败，需先卸载旧版**。
  - 文档：`sop.md` 改为本地文档（加入 `.gitignore`，不再随仓库发布）；README 同步版本、图标、发布与安装说明。
- **文档：GitHub 远程仓库（2.8.0 文档）**：仓库 <https://github.com/hjy2008/TimeNote> 上线，本地 `master` 推送到远端 `main`，全部 69 个历史 commit 已推送。README §7.5 与 `sop.md` §6.9 补充 SSH 认证、首次 / 日常推送、Termux 与本地镜像对齐、34MB 模型文件推送注意事项；补回 MIT `LICENSE`（GitHub 建库时选的许可，推送时被覆盖）。
- **首页通知状态条 + 点按刷新（2.8.0）**：日程主页标题下方新增通知服务状态小条（`home/widgets/notification_status_chip.dart`，由 `HomePage` 头部接入）——三态显示「通知使用权未开启」（红）/「通知监听未连接」（黄，权限开着但系统没绑上，App 更新后常见）/「通知监听已连接」（绿），数据来自 `MessageGuardController.getState` 实时查询。**点按小条 = 重新查询**；已授权但未连接时自动 `rebindListener`（原生 `requestRebind`），等待 `healDelay`（默认 1200ms、测试注入 0）后再 `load()` 一次刷新结果；失败保留「未连接」可再点重试。刷新中显示「正在刷新通知状态…」+ 刷新图标单次旋转（有限动画），用 `_refreshFuture` 串行化请求，连点 / 切前台不会并发查询；首帧查询未完成显示「正在检查通知状态…」避免误报未授权；App 恢复前台也自动重查。`HomePage` 新增可选参数 `guardController` / `guardHealDelay`（默认全局单例与 1.2s）。新增 `test/home_notification_status_test.dart`（10 例，共 56 → 66 例）：三态显示、点按重查、自动重连 + 等待后重查、重连失败保持 / 重试成功、刷新中防重入、首帧不误报、resumed 刷新、首页集成。
- **通知监听守护：运行期持续巡检 + 自动重连直到成功（2.7.0）**：新增原生 `ListenerWatchdog.kt`，App 运行期间（`MainActivity.onCreate` / 通知监听服务 `onCreate` 启动）每 15s 巡检一次「通知使用权是否开着、监听服务是否真的连上」；一旦发现已授权但未连接，立即 `requestRebind` 并按 3s→6s→12s→24s→30s 退避持续重试，**直到连上为止**，连上后恢复常规巡检；权限没开时不重连（等用户开启，页面仍可引导）。巡检只读一次系统设置 + 进程内静态标记，不轮询通知内容，开销可忽略。效果：打开 App 后不用再管通知权限，监听断了会自动恢复。
- **自动重连双触发：进 App + 进页面（2.6.2）**：自动重连做成两处都会触发——① 进入 App（冷启动 / 前台恢复，`MainActivity.onResume` → `ListenerRebinder.healIfNeeded`，已授权但没连上时 `requestRebind`，30s 冷却）；② 进入「消息保障」页面（`initState` / 前台恢复自动 `rebindListener`，1.2s 后刷新状态），两处都不改用户授权、不需要手动开关；仍连不上时页面给「重新连接 / 去系统设置」手动兜底。
- **更新后通知监听自愈（2.6.1，修 bug）**：覆盖安装后，部分 ROM（实测 vivo / Android 17）不会自动把 `NotificationListenerService` 重新绑上——通知使用权明明还开着，但时笺收不到通知，必须去系统设置把「通知使用权」关掉再打开才恢复。新增原生 `ListenerRebinder.kt`：用公开 API `NotificationListenerService.requestRebind()`（API 24+，官方明确它是未连接时唯一可安全调用的方法）在 ① `PackageReplacedReceiver`（`ACTION_MY_PACKAGE_REPLACED`，App 更新完成）和 ② `MainActivity.onResume`（打开 App 时发现已授权但没连上）静默请求系统重绑，30s 冷却 + 最多 3 次重试，不改用户授权、不需要手动开关；若检查到授权确实被系统清掉，则发「需要重新开启通知使用权」通知，点按直达系统授权页（2.6.0 升级上来时还没有 `was_granted` 记录，用通知队列文件是否存在推断曾授权 / 收到过通知）。`ScheduleNotificationListener` 增加 `connected` 静态状态，`getState` 增加 `listenerConnected`；消息保障页「通知使用权」卡片区分「已开启 / 未连接」，进入页面自动重连，仍失败给「重新连接 / 去系统设置」手动兜底；设置页摘要同步显示「监听未连接」。`test/message_guard_test.dart` 新增 4 例（共 52 → 56 例），manifest 增加 `MY_PACKAGE_REPLACED` receiver。
- **消息保障中心：自启动 / 关联启动 / 后台白名单**（2.6.0）：新增「设置 → 消息保障」页面，把决定后台能否持续收通知的系统开关集中管理——① 通知使用权（实时查询）；② 后台白名单（`PowerManager.isIgnoringBatteryOptimizations` 实时查询，没加入时直接弹「忽略电池优化」系统确认框，MIUI 屏蔽弹窗时回退省电策略页）；③ 自启动、④ 关联启动（Android 无查询接口，按厂商拉起安全中心 / 手机管家页面，跳转失败回退应用详情，由用户点「我已开启」确认并 SQLite 持久化，键 `guard_autostart_ok` / `guard_associate_ok`）。原生新增 `MessageGuard.kt`（MethodChannel `tasks_flutter/message_guard`，厂商映射：小米/红米、华为/荣耀、OPPO/realme/一加、vivo/iQOO、魅族、三星、华硕、乐视、诺基亚、传音），manifest 增加 `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`。页面顶部显示「消息保障 x/4」进度、从系统设置返回自动重查；设置页新增摘要卡片，新增 `test/message_guard_test.dart`（7 例）。顺带修复关于页版本号长期停留在 2.1.0 的问题（改读 `AppConstants.appVersion`）。
- **长按菜单震动 + 弹窗提速**（2.5.0）：长按卡片、菜单出现的那一刻给一次实体震动（`HapticFeedback.mediumImpact`，统一放在 `GlassMenu.show` 里，所有长按菜单都生效）；弹出动画从 240ms 线性收到 **140ms `easeOutCubic`**（前快后缓、收尾不拖尾），起始位移 14→10px、起始缩放 0.86→0.90，观感更跟手。新增 `test/glass_menu_test.dart`：mock `SystemChannels.platform` 断言长按后正好震动一次；断言 70ms 时仍在过渡、150ms 内完全就位（旧 240ms 动画此时还没结束）。
- **成功添加日程通知 + 通知内设优先级**（2.4.0）：`ScheduleRepository.add` 落库成功后经 `ScheduleNotifier`（MethodChannel `tasks_flutter/notification_methods`）让 MainActivity 发系统通知——标题「成功添加日程」，正文 `标题 · 时间 · 地点`（BigText 展开为三行），带「紧急 / 中等 / 一般」三个按钮。按钮由 `PriorityActionReceiver`（不拉起 App）写入 `PendingPriorityStore`（SharedPreferences，同日程只留最后一次），App 运行中经广播 → `onPriorityAction` → `applyPending()` 立即刷新；没运行则 `main()` 启动时补上。Android 13+ 首次发送自动申请 `POST_NOTIFICATIONS`，`onRequestPermissionsResult` 授予后回调补发。新增 `test/schedule_notifier_test.dart`（6 例），APK 内已核验 receiver / 小图标资源 / dex 字符串。
- **置顶切换动画**（2.3.0）：新增 `home/widgets/pinned_section.dart`——「最近」置顶换人时用 `AnimatedSwitcher` 做交叉过渡（新卡从上方轻落 + 淡入放大，旧卡淡出收缩，360ms），高度变化交给 `AnimatedSize`；「最近」的闪电图标做一次 sin 波形脉冲、文字闪蓝色微光。首页 `_buildGroups` 抽出 `buildCard()`，置顶卡片改由 `PinnedSection` 渲染；新增 `pinned_animation_test.dart`（切换中两卡共存、动画后只剩新置顶、图标脉冲、置顶不变不触发），测试公共假仓库抽到 `test/support/test_fakes.dart`。
- **置顶只选未完成 + 优先级体系**（2.2.0）：①「最近」置顶改为从**未完成**里选距今天最近的一条，距离相同按接收时间先后；完成后自动顺延、取消完成恢复，完成状态一变立即重算。逻辑抽成纯函数 `features/home/schedule_order.dart`（`pickPinned` / `filterSchedules`），新增 `schedule_order_test.dart`。②每条日程新增三档优先级：紧急（红）/ 中等（黄）/ 一般（蓝，默认）；颜色统一走 `core/theme/priority_style.dart`，体现在卡片左侧图标；识别出的日程一律默认「一般」，LLM 提示词里已去掉 priority 字段。③过滤器新增第二行优先级维度（可叠加完成状态，再点取消）；详情页三档选择器 + 卡片长按菜单「设为紧急/中等/一般」。`schedules.priority` 落库（DB 版本 3→4，迁移把旧数据统一设为「一般」并补列兜底）。新增 `priority_ui_test.dart`（颜色/过滤/置顶联动/详情页/长按菜单）。
- **修复**：`GlassMenu` 计算菜单高度时没算分隔线（6 项菜单溢出 5px，3 项也差 2px），改为 `heightFor(count)` 计入 `dividerHeight`，高亮命中用同一 stride 计算。
- **去掉底部提示条**：手动输入分析完成后不再弹 SnackBar（「已添加日程：…」/「分析失败：…」），结果只由右下角按钮的绿勾 / 红叹号 + 震动表达，避免遮挡列表底部。版本 `2.1.0+2` → `2.1.1+3`。
- **更名「时笺」+ 版本 2.1.0**：应用显示名（桌面图标 / 通知使用权标签）、MaterialApp 标题、主页标题、关于页统一为「时笺」；版本号 `0.1.0+1` → `2.1.0+2`。后续按上方版本规则递增。
- **修复黄色双下划线**：输入面板、长按菜单等浮层没有 `Material` 祖先，`Text` 会继承 `MaterialApp` 的 fallback 文本样式（`_errorTextStyle`，黄色双下划线 + 红色等宽字）。修复：`showGeneralDialog` 内容与 `GlassMenu` 的 Overlay 各包一层 `Material(type: MaterialType.transparency)`；新增 `fallback_text_style_test.dart` 回归测试（测试先验证无 Material 时确实命中 fallback）。
- **分析按钮加载/结果动画**：点「分析并添加」后右下角按钮显示 `CircularProgressIndicator`；`NotificationPipeline.handleManual` 改为返回抽取到的 `ScheduleItem?`，成功绿勾、失败（含异常）红叹号，停留 1.6s 后恢复。手动输入面板只负责收集文本，分析统一由主页驱动；新增可注入的 `manualAnalyzer` 测试缝 + `manual_input_flow_test.dart`（转圈 / 绿勾 / 红叹号 / 异常归失败）。
- **滑动方向可对调**：设置页新增「滑动操作」区块——可选「右滑完成」（默认：右滑标记完成、左滑删除）或「左滑完成」（左滑标记完成、右滑删除）。`swipe_swap` 存入 SQLite 设置表，切换即时生效；`HomePage` 合并监听 `AppSettings`，已挂载的列表卡片立即按新方向响应。删除退场动画方向同步跟随删除侧。新增 2 条对调方向的手势回归测试。
- **右滑完成 / 左滑删除**：新增自研 `SwipeActions` 手势层（方向固定，不提供对调）。右滑露出绿色「标记完成 / 取消完成」条，过阈值松手切换完成状态（触觉反馈 + 卡片弹性回弹）；左滑露出红色「删除」条，过阈值松手先滑出淡出、再高度收缩到 0、下方行平滑补位后删除。拖动 1:1 跟手、超过条宽带阻尼、未过阈值回弹；快速轻甩也可触发；点击已展开的行先归位，未展开才进详情。操作条只画在卡片让出的空隙里（避免半透明卡片透出底色）。附带 `test/swipe_actions_test.dart` 手势回归测试。
- **修复**：`ScheduleCard` 中未被使用的 `_cardRadius` 常量清理。
- **完全移除液态玻璃**：删除 `LiquidGlass` 组件、`BackdropFilter` 模糊、离屏背景折射、`shaders/*.frag` 着色器与 `LiquidGlassShader` 预加载；全 App 统一使用 `GlassCard` 卡片样式。
- **AI 输入面板生长动画 + 按钮联动**：面板从右下角新建按钮矩形长出；展开期间按钮自动隐藏，关闭时按钮回归。
- **左滑删除（Swipe to Delete）**：列表行跟手向左拖动，右侧露出红色「删除」按钮；拖动 ≥80px 松手吸附停住，<80px 弹回原位；拖动过半宽松手直接删除——行向左滑出淡出、高度收缩到 0、下方行平滑上移补位（吸附/补位 300ms easeOut）。反向轻滑可标记完成，完成时卡片弹性回弹；设置 → 滑动操作可对调删除侧（`swipe_swap` 持久化）。
- **时间线重排**：离今天最近的一条日程置顶（「最近」），其余按天分组、组内按时间新→旧，不同天之间显示「今天 / 明天 / M月d日」分隔与当日数量。
- **完成状态过滤**：列表顶部「全部 / 未完成 / 已完成」标签切换，带各自数量。
- **手工添加面板不透明化**：AI 输入面板改为实色卡片（浅色白 / 深色墨蓝），「分析并添加」按钮改为实色强调色。
- **关于页瘦身**：移除「判定逻辑」条目。
- **数据层**：`schedules` 表新增 `completed` 列（DB v3 自动迁移）；`ScheduleRepository.setCompleted`。
- **长按菜单重做**：干净卡片菜单（图标 + 文案 + 分隔线 + 划过高亮），去掉深色半透明模糊面板。
- **日志清空**：日志页「清空」改为长按触发——按住时外圈进度环 1.5s 顺时针走满，中途松手进度环倒退归零；走满后按钮左右轻震并变为「对勾 + 已删除」，随后恢复。`ActivityLog.clear()` 清空记录与统计计数。
- **主题切换**：设置 → 外观 → 浅色 / 深色 / 跟随系统；`AppSettings.themeMode` SQLite 持久化，`TasksApp` 监听即时生效。
- **性能优化（前序）**：`RepaintBoundary` 隔离、自适应深浅色主题、长按菜单两种结算模式、通知离屏积压队列等。

---

## 9. 许可

MIT License，见仓库根目录 `LICENSE`。
