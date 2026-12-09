# Qliphoth 完整游戏开发路线图（草案）

> 状态：路线草案 v0.8（2026-12-09），基线 `feat/phase3.5-640x360-chillbitmap`（PR `#74`，起点 `main@eaf0793`）。**本文止于路线草案**：它是一张 Wayfinder 决策地图，不是 spec，不含工单，不授权任何实现。
> 标记约定（区分谁拍的板）：
>
> - 【用户已定】用户在本项目对话中明确给出的方向。
> - 【已定】访谈、构想或 ADR 已确认的项目规则。
> - 【agent 默认】agent 查证后选的做法，附理由与假设，**没有经用户拍板**，用户随时可推翻。
> - 【旧原型】当前代码里的试玩值；【候选】旧草稿或调研里的假设。

## 1. 本文是什么，不是什么

按 `/ask-matt` 的路由，「一次对话装不下、起点到终点之间还有迷雾的大工程」走 `/wayfinder`：先画决策地图并逐个解决决策票；地图本身**不实施游戏**。决策票可以借助研究或有证据价值的原型来回答问题，产出的是决定与证据，不是游戏交付物。地图清晰后才交给 `/to-spec`。

本轮用户**明确授权只写一份本地文档**，所以把 Wayfinder 适配成这份 Markdown。项目配置的 tracker 是 GitHub（[issue tracker 文档](../agents/issue-tracker.md)，目前没有「Wayfinding operations」一节）；用户认可方向后，spec 与 tickets 按该 tracker 发布。


| Wayfinder 原件                     | 本文位置                   | 说明                  |
| -------------------------------- | ---------------------- | ------------------- |
| Destination                      | §2                     | 照搬                  |
| Decisions so far                 | §5（项目既有）、§7（D1 的用户指示等） | 只索引，不重述细节           |
| 决策票                              | §7                     | 以条目呈现；不建 tracker 工单 |
| Not yet specified / Out of scope | §8 / §9                | 照搬                  |


### 技能来源

均经个人知识库 `tools/skills.py resolve <源>/<名>` 取得原文。Matt 系列优先：`mattpocock/skills@fe3b143d813e0d9f0b22531e4e4c5f239745d643`（[https://github.com/mattpocock/skills](https://github.com/mattpocock/skills)），已读 `ask-matt`（含 `PHASE-BOUNDARIES.md`）、`wayfinder`、`grilling`、`domain-modeling`、`grill-with-docs`、`prototype`、`research`、`handoff`、`to-spec`、`to-tickets`、`implement`、`implement-spec`、`tdd`、`code-review`、`retro`、`improve-codebase-architecture`。p-stack 仅作辅助：`backnotprop/pstack@4b327b30c6506be11d75cecd7a8dcad12f6e7185`（[https://github.com/backnotprop/pstack](https://github.com/backnotprop/pstack)），已读 §3.3 列出的几项。Skill 工具未安装 `ask-matt`，故直接读解析出的 SKILL.md 等效应用。

## 2. 目的地

一份用户认可的路线：让后续每一步都能定位到 Matt 工作流中的阶段与技能，覆盖从当前原型到「完整游戏可签收」的整个开发周期，并指出**第一个进入 `/to-spec` 的阶段**。拆解沿用用户的递进说法：**可开始 → 可败北重开 → 可跨层通关 → 可再开 → 可签收**，涵盖构想里的主要玩法与体验以及双端性能、包体、持久化与发布。到此为止，不拆 spec 与 tickets，不写组件/文件施工表。

## 3. 工作流对位：每一步落在 Matt 流程的哪里

### 3.1 主流程与「现在在哪」

```
/wayfinder（地图，本文）→ /grill-with-docs（逐阶段）→［/prototype + /handoff］
   → /to-spec → /to-tickets → /implement 或 /implement-spec（内含 /tdd）
   → /code-review →（/pr）→ /retro
```

**当前位置：阶段 1–3 与跨阶段专项阶段 3.5（`640×360` 逻辑分辨率与寒蝉点阵体 16px，[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)）均已完成并验收；阶段 4（武器与构筑广度）G1–G5 已完成并发布 Issues `#75–#81`，即将合入规格文档 PR 并启动 G6 实施。** 阶段 1（`#33–#38`）、阶段 2（`#43–#49`）与阶段 3（`#62–#66`）均已走完 G1–G8 并归档；并行 D5 弓原型已由用户拍板定案（见 §7 D5）。

> 进度更新（2026-12-09）：
> - **阶段 1（占位三层 24 节点贯通）**：Issues `#33–#38` 已通过 [PR #39](https://github.com/Endercloud001/PixelGameDemo/pull/39) 合入 `main`，规格与工单迁入 [`../archived/stage-1/`](../archived/stage-1/) 冻结；阶段 1 复盘改进项已随 [PR #41](https://github.com/Endercloud001/PixelGameDemo/pull/41) 合入 `main@7bb04e9`。
> - **阶段 2（首层加深/回填）**：G1 访谈与术语/ADR 收口（[阶段 2 访谈记录](../grilling/2026-12-08-stage2-grilling.md)、[GLOSSARY](../../GLOSSARY.md)、[ADR-0003](../ADRs/0003-json-data-and-validation.md)）、G4/G5 规格拆票（[PR #42](https://github.com/Endercloud001/PixelGameDemo/pull/42)、[PR #50](https://github.com/Endercloud001/PixelGameDemo/pull/50)）及 Issues `#43–#49`（[PR #51–#57](https://github.com/Endercloud001/PixelGameDemo/pulls?q=is%3Apr+is%3Aclosed)）已全部完成并关闭。并行 **D5 弓原型**已于 [PR #58](https://github.com/Endercloud001/PixelGameDemo/pull/58) 拍板定案（原型分支 `origin/prototype/d5-bow@17c5c6b` 保留供试玩，不合入 `main`）。
> - **阶段 2 G8 复盘与候选硬化**：G8 复盘改进项（[复盘报告](../retro/retro_%2343-%2349_stage2_improvement.md)、`/grill` 独立子代理规则、远程植物冷却调整）已随 [PR #59](https://github.com/Endercloud001/PixelGameDemo/pull/59) 合入 `main`；候选产物 SHA 绑定与托管 Android 模拟器 24 节点烟测（`.github/workflows/android-candidate.yml`）已随 [PR #60](https://github.com/Endercloud001/PixelGameDemo/pull/60) 合入 `main@a5ff6e3`。阶段 2 规格、工单与映射已整体迁入 [`../archived/stage-2/`](../archived/stage-2/) 冻结。用例数、包体字节与真机采样以 CI、导出脚本与归档记录为准，本文不重复缓存。
> - **阶段 3（持久化）G1–G8 收口**：独立子代理 G1 访谈（[阶段 3 访谈记录](../grilling/2026-12-08-stage3-grilling.md)，Q1–Q13）、两轮 G3 技术调研（[持久化与 Android 生命周期调研](../research/persistence_and_android_lifecycle_survey.md)、[二次可行性调研](../research/stage3_feasibility_review.md)）、[GLOSSARY](../../GLOSSARY.md#持久化) 与 [ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md) 随 [PR #67](https://github.com/Endercloud001/PixelGameDemo/pull/67) 合入；Issues `#62–#66`（[PR #68–#72](https://github.com/Endercloud001/PixelGameDemo/pulls?q=is%3Apr+is%3Aclosed)）已全部合入 `main@59149b2` 并关闭，完成 Windows 双进程冷启、MuMu 12（Android 15）与 GitHub Actions API 34 模拟器两次 `force-stop` 强杀冷启恢复及包体门禁验收。阶段 3 复盘见 [复盘报告](../retro/retro_%2362-%2366_stage3_persistence.md)，规格、工单与映射已整体迁入 [`../archived/stage-3/`](../archived/stage-3/) 冻结。
> - **阶段 3.5（跨阶段专项：逻辑分辨率与汉字清晰度）**：经一手调研（[分辨率与清晰度调研](../research/ui_resolution_and_clarity_survey.md)）、双端四方案并排原型（`origin/prototype/ui-clarity@0615e82`，不合入 `main`）与用户拍板（[阶段 3.5 访谈纪要](../grilling/2026-12-09-phase3.5-resolution-grilling.md)、[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)），主线已升级至 `640×360` 逻辑视口（桌面默认 `1280×720`、`FollowCamera.zoom = Vector2(2, 2)`）并统一替换为单字库 `ChillBitmap 16px`（SIL OFL 1.1），全量 UI/触控/飘字/24 节点取证链同步迁移并通过双端门禁与托管 CI（[PR #74](https://github.com/Endercloud001/PixelGameDemo/pull/74)）。
> - **阶段 4（武器与构筑广度）G1–G5 收口**：独立子代理完成第 1–3 轮 `/grill-with-docs`（[阶段 4 访谈记录](../grilling/2026-12-09-stage4-grilling.md)，Q1–Q16；确认跳过 G2 原型），GPT 6.2-Sol 完成 G3 实现与开源许可调研（[阶段 4 实现调研](../research/stage4_weapons_and_build_implementation_survey.md)），已落盘 [GLOSSARY](../../GLOSSARY.md)、[ADR-0006](../ADRs/0006-four-weapons-and-build-carryover.md)、[ADR-0003](../ADRs/0003-json-data-and-validation.md) 校验补充、正式规格（[stage-4-weapons-and-build.spec.md](../specs_and_tickets/stage-4-weapons-and-build.spec.md)）与工单映射（[stage-4-weapons-and-build.tickets.md](../specs_and_tickets/stage-4-weapons-and-build.tickets.md)，Issues `#75–#81`，`FAIL=0`），随文档 PR 合入 `main` 后启动 G6 实施。

### 3.2 每个阶段都要过的闸门


| 闸门             | 对应技能                                                   | 通过条件                                                      |
| -------------- | ------------------------------------------------------ | --------------------------------------------------------- |
| G1 前沿清空        | 独立子代理执行 `/grill`（含 `/grilling`、`/grill-with-docs`），用户在子代理会话回答。术语梳理用 `/domain-modeling` | 访谈结束并向主控回传纪要或结论文档，阻塞本阶段的决策已关闭。术语入 [GLOSSARY](../../GLOSSARY.md)，难撤回的决定记 ADR |
| G2 需要运行才能回答的问题 | `/prototype`（经 `/handoff` 进出）                          | 原型存 `prototype/<name>` 分支，主干只留验证过的结论                      |
| G3 外部事实        | `/research`                                            | 一手来源、带引用的 Markdown，后台进行                                   |
| G4 规格          | `/to-spec`                                             | **先和用户确认测试接缝**（越高越好、越少越好）；`/to-spec` 本身不访谈                |
| G5 拆票          | `/to-tickets`                                          | 垂直切片、声明阻塞边，**向用户逐条确认粒度与边后才发布**                            |
| G6 实现          | `/implement`（每票换新上下文）或 `/implement-spec`；内含 `/tdd`     | 只在已确认的接缝上写测试；单票装得进一个上下文                                   |
| G7 评审与合入       | `/code-review`、`/pr`                                   | 标准与规格两轴评审；PR 带前后证据                                        |
| G8 复盘          | `/retro`                                               | 把重复错误变成检查或规则，下一阶段从更好的环境开始                                 |


**上下文纪律**。G1 到 G5 的主控上下文尽量保留在同一会话内。进入 `/grill` 时，主控另开一个独立子代理主持访谈，告知用户会话入口后结束当前轮次。用户自行前往子代理会话回答，主控不代答或重复发问。访谈结束并回传纪要或结论文档后，用户返回主会话，主控据此继续 G2–G8。会话保留方式见[子代理派发约定](../agents/subagent-dispatch.md#用户直接交互式子代理)。

超出「聪明区」（约 15 万 token）时在阶段边界 `/compact`。`/handoff` 用于换目录、换 harness 或拆出原型支线（`PHASE-BOUNDARIES.md`）。一次会话只解一张需要人在场的决策票。

**阶段切换的文档约定（阶段 1 复盘 P2-6 固化）**：

- **先合入规格再切开发 worktree**：`G5` 确认并发布 Issue 前，先把本阶段规格与路线图更新提交合入 `main`，再从同一含最新规格的基线切出各实施 worktree；不在主工作区长期悬置未提交的规格改动，避免并行 worktree 从过期基线开工、收口时人工搬运。
- **阶段内 spec/tickets 单一真相源与收口归档**：实时进度与验收证据只保留在 GitHub Issue / PR，不再双向回写本地 Markdown 勾选框；阶段关单后用 `git mv` 把该阶段规格与工单迁入 `docs/archived/` 冻结，由 [归档只读守卫](../../.githooks/pre-commit) 与 CI 拦截对已归档文件的正文改写。

### 3.3 p-stack 辅助（不替代 Matt 流程）


| p-stack 技能                                           | 用在哪                                             |
| ---------------------------------------------------- | ----------------------------------------------- |
| `principle-sequence-verifiable-units`                | G5/G6：每票收尾于一个可验证状态，前一张绿了再做下一张                   |
| `principle-explain-the-number`、`benchmark-checklist` | 任何帧率、内存、包体、整局时长的数字：写下要改变的决定、找限制因素、排除「测的不是这件事」   |
| `principle-exhaust-the-design-space`                 | G2：D4、D5 的原型各做 2–3 个并排比较，不只做一个                  |
| `principle-prove-it-works`                           | 每阶段签收：对真实产物（真机、导出包）验证，不以「编译通过」代替                |
| `principle-never-block-on-the-human`                 | 本文的运作方式：可逆的取舍由 agent 选默认并记录理由，不可逆或属用户本人的才上交（§7） |
| `show-me-your-work`                                  | §7 的「默认—理由—假设」就是这份决策记录的纸面版；长时间无人值守的阶段改用 TSV 日志  |
| `blast-radius`                                       | 改 `RunState`、契约数据等被广泛依赖的接口前，先查会波及哪里             |


## 4. 当前已证实基线（截至阶段 3.5 收口）

> 阶段 1 实施前（2026-12-07）的原始起点快照与阶段 1–3 过程证据已归档于 [`../archived/vs1-vs2/`](../archived/vs1-vs2/)、[`../archived/stage-1/`](../archived/stage-1/)、[`../archived/stage-2/`](../archived/stage-2/) 与 [`../archived/stage-3/`](../archived/stage-3/)。下表汇总当前进入**阶段 4**前的主线事实：

| 事实 | 证据 |
|---|---|
| 三层 24 节点主流程、首层真实商店/休息处/事件/精英/Boss 与 3 栏位原子持久化（含局外货币 `M` 幂等入账与 Android `force-stop` 续跑恢复）均已合入 `main` 并归档 | [ADR-0003](../ADRs/0003-json-data-and-validation.md)、[ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md)、[`../archived/stage-1/`](../archived/stage-1/)–[`stage-3/`](../archived/stage-3/) |
| 逻辑视口已升级至 `640×360`（桌面默认 `1280×720`、`viewport + integer`、`FollowCamera.zoom = Vector2(2, 2)` 维持 `320×180` 世界空间与 `48×48` 角色格网），全量 UI/触控/飘字统一采用单字库 `ChillBitmap 16px`（SIL OFL 1.1） | [ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)、[PR #74](https://github.com/Endercloud001/PixelGameDemo/pull/74) |
| 自动化门禁与 CI 全链自动断言就绪：无头测试（`scripts/run_tests.ps1`）、Windows 导出与玩法烟测（`≤ 90 MB`）、Android 双 ABI debug APK 体积门禁（`≤ 55 MB`，替换单字库后净省包体并扩大余量）与托管模拟器 24 节点触屏烟测（`.github/workflows/android-candidate.yml`） | [ADR-0002](../ADRs/0002-package-size-metrics.md)、[README](../../README.md#ci-github-actions) |
| 玩法范围边界：当前主线仅含长剑与首层实装内容、占位色块、无音频、无科技树界面；并行原型 `origin/prototype/d5-bow@17c5c6b`（弓，已拍板定案）与 `origin/prototype/ui-clarity@0615e82`（分辨率/字体对比，已定案）作为只读分支留存，不合入 `main` | §7 D5、[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md) |

文档口径说明：ADR-0002 的 MB 按 `10⁶` 字节计（MiB 为 `2²⁰` 口径）；本文与 [README](../../README.md) 均不缓存实时用例数与精确字节数，以最新导出/校验脚本与 CI 输出为准。

## 5. 已定规则索引（Decisions so far）

必须尊重，不重新讨论；若证据迫使重开，走 §10。出处：[构想](basic_idea.md)、[访谈](../grilling/2026-12-04-grilling-session.md)、[GLOSSARY](../../GLOSSARY.md)、ADR。

- **技术与平台**：Godot 4.3、GDScript、Compatibility、逻辑分辨率 320×180（viewport 拉伸、整数缩放；桌面默认窗口 960×540，设备输出另计）；Windows + Android 8，iOS 暂不做；Web 仅可选产物，不参与验收。
  - **变更（2026-12-09，[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)）**：基于阶段 3.5 一手调研与 `prototype/ui-clarity@0615e82` 双端并排实测并经用户明确拍板，逻辑分辨率升级为 **640×360**（仍保持 `viewport` 拉伸、`integer` 整数缩放；桌面默认窗口同步升至 **1280×720**），战斗房间 `FollowCamera` 采用 `zoom = Vector2(2, 2)` 保持原 `320×180` 世界空间与 `48×48` 角色格网不变；UI 与战中/调试文字统一替换并收编为单字库 **ChillBitmap 16px**（SIL OFL 1.1 子集），彻底移除旧 `Fusion Pixel 10px/8px`。
- **性能与包体**：60 FPS 目标、45 FPS 底线、内存 ≤250 MB；包体三分口径与「禁止用非同口径手段达标」；流畅高于视觉。
- **局结构**：3 层 × 8 节点、无分叉、种子决定，普通×2→商店→精英→休息→Boss，再插 2 个互不相邻的事件；不设宝箱；**每局 30–40 分钟是已定目标**，是否达到属实测问题；每节点结束自动存档。
- **构筑**：契约/正负印记；稀有度三档与怜悯机制；同 ID 取高覆盖、异 ID 加法；单属性倍率封顶（伤害约 2 倍）。
- **武器**：单一主武器；正式版四把武器（长剑、双刃、弓、法杖）**从首发开局即全部开放**，科技树不锁武器，只解锁后续的印记池、事件、小游戏、角色与收藏内容（当前原型只实现长剑，那是进度，不是范围缩减）；每层 Boss 后可重选；对位印记自动转换，换武器至多一个选择界面；同屏弹道上限 8；禁止「大数字」与「满屏弹道」。
- **经济与成长**：局内货币开局 99、绝对价格不随层数变；局外货币仅解锁；科技树 25 节点、全树 55。
- **内容与表现**：层主题；音频离线烘焙成 WAV、不得刺耳；48×48 角色、关键帧预算 ≤18；素材仅 CC0 并走许可闸门。
- **验收口径**：武器换与不换强度比 ±10%、各武器击杀 Boss 时长落入同一区间，均用自动化模拟。


| 数值                                                                         | 身份                                                           |
| -------------------------------------------------------------------------- | ------------------------------------------------------------ |
| 开局 99、折算率 0.8、怜悯 −5%/+0.5%/上限 +20%、稀有度 60/37/3、科技树 55                      | 【已定】（初值，可后调）                                                 |
| 契约 18 条目录、怜悯万分比 `−500/+50/2000`、玩家默认生命 3                                   | 【旧原型】                                                        |
| 战斗奖励 12/28/20、商店强化 60/65、净化 25、刷新 15、精英 5 点生命、Boss 9 点生命与 36/24/48 tick 节奏 | 【候选】，出自未被授权的 [切片 3 草稿](../archived/vs1-vs2/vertical_slice_3_plan.md)，部分与经济方案区间不同 |


## 6. 路线

### 6.1 方向（【用户已定】）

**先用占位内容把三层整局跑通，再逐层加深。** 这是用户给出的方向，不再作为问题退回。采用它的好处：跨层状态（怜悯跨层保留、货币、重选武器、结算）和整局时长最早暴露；通关、结算、重开有了载体；后续每个阶段都在一条已经可玩的整局骨架上加深，而不是从首层往外长。「先填满首层」不再作为主线，首层的商店、休息处、精英、事件在阶段 2 回填，并兼作后两层的深度样板。

### 6.2 阶段总览


| 阶段          | 产出（可观察结果）                                                                    | 里程碑                 | 入口技能（G1–G3）                                 | 粒度  |
| ----------- | ---------------------------------------------------------------------------- | ------------------- | ------------------------------------------- | --- |
| 1 三层占位贯通    | 种子输入 → 三层 24 个节点逐个可通过 → 通关结算或败北后同种子重开；状态机欠账还清；`RunState` 新增局内货币；整局计时与完整战斗帧采样 | 可开始、可败北重开、可跨层通关（占位） | grilling（占位形态、结算内容、接缝）                      | 近   |
| 2 首层加深（回填）  | 首层的商店（强化/净化/刷新）、休息处、两个事件、精英与首层 Boss 的真实行为；确立后两层可复用的节点内容形态                    | 首层完整                | grilling；经济数值走 prototype 或模拟                | 中   |
| 3 持久化       | 节点结束自动存档与续跑；局外存档（货币、解锁、设置）；存档版本号；Android 被杀后台后恢复                             | 可再开的前半              | grilling；research（`user://` 与 Android 生命周期） | 中   |
| 4 武器与构筑广度   | 4A 远程武器与触屏自动瞄准；4B 对位印记与换武器；4C 双刃、印记池与平衡模拟。正式版四把武器首发开局全开                      | 完整战斗系统              | prototype（弓）、research                       | 中偏远 |
| 5 内容广度      | 第 2、3 层的敌人家族、Boss 机制与两个场景变体；事件与小游戏；印记池扩充                                     | 可跨层通关（完整内容）         | grilling；各小游戏可独立并行                          | 远   |
| 6 局外成长与重开循环 | 科技树 25 节点（解锁后续印记池、事件、小游戏、角色与收藏，不锁武器）；解锁节奏约 10 局                              | 可再开                 | grilling                                    | 远   |
| 7 呈现层       | 程序化角色与部件动画、音频烘焙、主界面/设置/图鉴；逐步替换占位                                             | 体验完整                | prototype（美术）、grilling                      | 远，雾 |
| 8 发布硬化与签收   | 双端完整战斗帧与内存、包体三口径记录与门禁、签名与安装测试、签收清单；模板裁剪与 Android AAB 是否纳入取决于 D3，**不默认必做**    | 可签收                 | research、grilling                           | 远，雾 |


「可再开」同时依赖阶段 3 与阶段 6。每个阶段的 G4–G8 相同，见 §3.2，不在表里重复。

### 6.3 已完成阶段归档索引（阶段 1–3 与阶段 3.5）

阶段 1（三层薄贯通占位，含原占位原则）、阶段 2（首层真实商店/休息处/事件/精英/Boss 回填）、阶段 3（3 栏位局内/局外持久化与强杀恢复）的正式规格、工单与验收映射均已迁入 [`../archived/stage-1/`](../archived/stage-1/)、[`../archived/stage-2/`](../archived/stage-2/)、[`../archived/stage-3/`](../archived/stage-3/) 冻结；阶段 3.5（`640×360` 逻辑视口与 `ChillBitmap 16px` 单字库升级）决策与实测记录见 [ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md) 与 [阶段 3.5 决策计划](phase3.5-resolution-decision-plan.md)。

### 6.4 持续轨道

- **性能与包体账**：每个候选记录三口径包体与**完整战斗全程**的最低完整秒；Windows/Android 包体门禁断言脚本与托管 Android 候选工作流（`.github/workflows/android-candidate.yml`）已就位并持续追踪基线增量；任何数字按 `explain-the-number` 解释限制因素。
- **确定性与数据校验**：沿用「同种子同选择同结果」与加载时校验。
- **CI 与干净检出**：沿用 [复盘](../retro/retro_%232-%2312_improvement.md) 的 P0 要求，新增导出资源进入烟测。
- **决策日志**：§7 的默认与理由随阶段更新。

### 6.5 阶段依赖


| 阶段  | 必须先有                        | 可并行              |
| --- | --------------------------- | ---------------- |
| 1   | 状态机欠账清单（已知）                 | D3 的门禁断言；D4 美术原型 |
| 2   | 阶段 1                        | D5 弓原型           |
| 3   | 阶段 2 之后字段基本稳定（层、货币、怜悯、商店状态） | —                |
| 4   | D5 证据；阶段 1 的重选武器流程壳         | 平衡模拟基础设施可早建      |
| 5   | 阶段 2 的节点内容形态；阶段 4 的战斗系统     | 小游戏与事件可独立并行      |
| 6   | 阶段 3                        | 解锁内容随阶段 4、5 增长   |
| 7   | D4 结论                       | 占位替换可逐步进行        |
| 8   | 前面全部                        | 基线采样可从阶段 1 开始    |


## 7. 决策记录与前沿


| ID  | 议题        | 状态                                |
| --- | --------- | --------------------------------- |
| D1  | 路线形状      | 【用户已定】占位三层先行                      |
| D2  | 首个签收的最小范围 | 【agent 默认】全集为目标，附砍减顺序             |
| D3  | 包体与模板、AAB | 【agent 默认】维持 90/55 门禁，另一项属用户审批    |
| D4  | 美术何时转向程序化 | 【agent 默认】与阶段 1 并行做一次限定原型         |
| D5  | 远程武器与触屏输入 | 【用户已定】两键加自动瞄准成立；弓定案见下文 D5「变更（2026-12-08）」 |


**目前没有必须立即回主对话的阻塞问题。** 阶段 1–3、D5 弓方案拍板与阶段 3.5 分辨率/字库升级均已完成；当前由用户主导的检验与决策环节如下（均不阻塞进入阶段 4 G1）：① 新 `640×360` 主线实机试玩与 30–40 分钟单局节奏体感核对（含 `origin/prototype/d5-bow@17c5c6b` Android 真机手感复验，供阶段 4 参考）；② D4 程序化角色美术原型（`prototype/<name>`）的启动与审美裁定；③ 阶段 8 前是否批准 Android AAB 交付变更。

### D1 路线形状（【用户已定】）

用户的方向见 §6.1。随之产生的 §6.3 占位细节是 agent 默认。**整局计时**是阶段 1 之后的检验：战斗用真实时长，非战斗节点按设计预算估计；占位节点过快，因此这次计时只能给出下界与框架，完整结论等阶段 2 之后再复核。若明显偏离 30–40 分钟，重开相关假设（节点数、节奏或目标本身），先由用户裁定。

### D2 首个签收的最小范围（【agent 默认】）

- **默认**：以构想全集为目标——三层、三个 Boss、四把武器首发全开、科技树 25 节点、首批五个小游戏、1 个初始角色加解锁角色。设**砍减顺序**，当证据显示超支时依次放弃：三档收藏（皮肤、BGM、图鉴、背景）→ 事件包与印记池的条目数量 → 小游戏由五个减到三个 → 角色 D。**不砍**：三层与 Boss、四把武器与换武器、存档、重开循环。
- **理由**：构想已把三层、四武器写成已定规则；先定「不能砍的线」和「先砍什么」，比先承诺一个缩小版更有利于连续推进，也不需要现在拍板。
- **假设**：内容类工作大多可并行且彼此独立；阶段 1、2 的实际耗时能作为后续量尺。
- **复核点**：阶段 2 结束与阶段 4 开始前各复核一次，用实际速度修订砍减线。若用户希望换一条首发线，推翻即可，影响只在阶段 5、6。

### D3 包体与模板、AAB（【agent 默认】；AAB 审批属用户）

- **默认**：门禁维持 ADR-0002 的 90/55 MB（原始产物），MB 取 10⁶ 字节（与 ADR-0002 的数值一致）；包体门禁断言脚本、基线增量归因与托管 Android 候选检查已落地（PR `#41`、`#59`、`#60`）；模板裁剪与 Android AAB **不进关键路径**，也不是阶段 8 的默认必做。
- **查到的事实**：内容增长在资源层占比较小；阶段 3.5 将 `Fusion Pixel 10px/8px` 替换为单字库 `ChillBitmap 16px` 后，Android 双 ABI debug APK 距 55 MB 上限余量已净增约 42 KB、回升至约 565 KB 级（具体字节以 `scripts/verify_android_apk.ps1` 与 `Android candidate` 输出为准）；本机没有 MSVC 与 `scons`，Windows 空项目消融需要先搭工具链，成本不确定。
- **理由**：风险是「内容把 1.2 MB 余量吃掉」而非模板，所以先让门禁可自动守住；消融是研究类后台任务（`/research`），有空档再做，不拖主线。
- **属于用户的部分**：ADR-0002 规定 Android AAB 或单 ABI release 属交付变更，需单独审批。默认不申请；阶段 8 前再请用户批准或放弃。
- **会翻转默认的证据**：断言脚本显示余量在阶段 2–4 内被吃光；或用户要把 30/25 MB 提为发布门槛。

### D4 美术何时转向程序化角色（【agent 默认】）

- **默认**：玩法阶段继续用占位色块；**与阶段 1 并行**做一次有限的抛弃式原型（`/prototype`，按 `exhaust-the-design-space` 做 2–3 个并排方案）：一个猫角色、6 层部件、统一描边、待机/奔跑/攻击，在真机量帧；用户在原型出来后一次性判断是否「可爱」。
- **理由**：[美术调研](../research/art_pipeline_survey.md)指出角色表情与多帧动作难以纯算法达到可爱水准，这是构想里最大的风格风险；早验证、晚投入，不挤占玩法主线。
- **假设**：原型可在不改玩法代码的情况下独立完成，在 `prototype/<name>` 分支上。
- **失败退路**：CC0 素材与程序化混合（走许可闸门）、缩小角色种类；阶段 7 变成独立生产线。

### D5 远程武器与触屏输入（【用户已定】，基于 `prototype/d5-bow` 拍板）

- **默认假设**：保持现有「摇杆/方向键 + 跳跃 + 攻击」两键；远程武器靠自动瞄准，按住攻击键表达蓄力或节奏；**阶段 2 期间并行**做一次抛弃式弓原型，真机与键鼠各试，量帧并由用户判断手感。
- **理由**：触屏布局已签收，两键是对已有投入破坏最小的假设；先验证再决定要不要第三个键，比先扩键更省。
- **假设**：自动瞄准加按住表达足以覆盖弓的蓄力与法杖的节奏。
- **失败退路**：需要第三键则回头改触屏布局与 320×180 的界面空间；自动瞄准不可控则缩窄构想第 6 节的远程方向。
- **变更（2026-12-08 用户已定）**：阶段 2 并行 `prototype/d5-bow` 原型已验证「两键 + 自动瞄准」成立、无需第 3 个动作键，正式拍板阶段 4 弓的实现方案如下（详见[构想 §6 弓方案与专属契约草案](basic_idea.md#6-%E6%88%98%E6%96%97%E4%B8%8E%E6%AD%A6%E5%99%A8)）：
  1. **索敌设置**：将「仅锁面朝前方 `±60°` 最近敌人（默认启用）」与「全向锁定最近可受击目标」作为游戏设置项供玩家切换。
  2. **可读性与冻锁**：保留世界内锁敌虚线；补充「按下蓄力瞬间冻结当前目标，直到目标死亡/离场或松手才重选」，避免蓄力期间换锁打偏。
  3. **动作表达**：保留「蓄力条 + 金色完美窗口（伤害提升 + 穿透）」核心表达；进入完美窗口时播放音效提示；蓄力超时过载自动释放，但取消穿透。
  4. **C 方案拆分归位**：将连射/移动蓄力等节奏变化拆入弓的专属契约正负印记池，具体方向（含快速射击、散雨射击、沉重射击、重复射击、天空射击、绽放射击 6 例）记录于 [构想 §6](basic_idea.md#6-%E6%88%98%E6%96%97%E4%B8%8E%E6%AD%A6%E5%99%A8)，数值在阶段 4 `/to-spec` 与平衡模拟时校准。

## 8. 迷雾（Not yet specified）

- 第 2 层两个场景变体里的具体敌人与召唤 Boss 机制；第 3 层 Boss。
- 三层难度曲线与敌人数值；锁血保护的每层/每局限次。（注：重选主武器的完整保留规则已于阶段 4 G1/ADR-0006 收口。）
- 事件清单、五个小游戏的规则与档位阈值、印记池条目、角色 B/C/D 设定。
- 首次进入的体验：主菜单、教程或引导、暂停、设置、死亡后统计；手柄是否支持。
- 发布渠道与要求：商店页、图标与版本号、签名、上架政策（届时查一手来源）。
- 小屏手机上的可读性底线与 **`320×180` 逻辑分辨率下汉字清晰度（跨阶段高优待议题）**：320×180 是内部逻辑视口，设备实际显示取决于整数放大后的像素与物理屏幕尺寸；用户在阶段 3 访谈（Q10）中明确反馈实机汉字像素过低难以辨认，要求在保持像素风的基础上保证字体与场景清晰可见，需在阶段 3 之后或独立专项中评估「320×180 像素世界 + 高清 UI 层」或分辨率调整方案。
  - **进展（2026-12-09，[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)）**：汉字清晰度与分辨率方案已通过阶段 3.5 双端原型实测并正式拍板为 `640×360` `viewport` + `Camera2D.zoom=2` + 单字库 `ChillBitmap 16px`（见 §5 变更行）；小屏物理尺寸下的极限可读性在阶段 4/发布硬化中持续观察。

## 9. 暂不覆盖（Out of scope）

- **已排除**：iOS；ASTC/Basis/Texture Carving；包体 1/100；换引擎。
- **构想未提及，既非已排除也非已纳入，需用户确认**：联网、云存档、排行榜、内购或广告、多语言本地化。

## 10. 何时缩小、转向与重开决策

- **缩小地图**：一张票关闭或默认被推翻后，把结论写进 §5 或 §7，把已清晰的迷雾升级成新票。
- **转向**：出现下列证据之一，暂停该阶段、回到 grilling——阶段 1 之后的整局计时明显偏离 30–40 分钟；Android 完整战斗全程最低完整秒低于 45 帧；D4 原型不被认可；D5 需要第三个键；换武器模拟无法落入 ±10%；包体门禁断言显示余量耗尽。
- **重开已定决定**：必须先有证据，再由用户明确同意，并在原条目后追加「变更」行，不删原文（访谈约定）。**agent 默认可由 agent 依据新证据修订并记录，用户已定与项目既有规则不可。**
- **一次只解一张需要人在场的票**（wayfinder）；research 类票可后台并行。

## 11. 何时一个阶段够格进入 `/to-spec` → `/to-tickets`

`/to-spec` 不访谈，所以进入前访谈必须已做完。同时满足：

1. 阻塞它的决策已关闭或已有被记录的默认，术语已入 GLOSSARY。
2. 结果能用「玩家看见什么」写成一长串用户故事，残留数值能写成可调参数并标【候选】。
3. 能找出最高的、数量最少的测试接缝，并已在 `/to-spec` 的接缝确认环节（G4）得到确认。
4. 验收可观察：headless 测试、导出烟测、真机采样，口径明确。
5. 能拆成数张单上下文装得下的 tracer bullet。

> 阶段 1–3 均已按上述五条标准完成 G4–G8 并归档；阶段 1 历史复核表见[阶段 1 访谈记录](../grilling/2026-12-07-stage1-grilling.md)与 [`../archived/stage-1/`](../archived/stage-1/)。阶段 4 及后续阶段进入 `/to-spec` 前重新按这五条标准判定。

## 12. 下一步

> 状态更新（2026-12-09，阶段 3.5 收口 / [PR #74](https://github.com/Endercloud001/PixelGameDemo/pull/74)）：阶段 1（`#33–#38`）、阶段 2（`#43–#49`）、阶段 3（`#62–#66`）均已归档冻结；跨阶段专项阶段 3.5（`640×360` 逻辑视口 + `ChillBitmap 16px` 单字库，[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)）已完成双端门禁与托管 CI 验证。

### 当前可推进事项（进入阶段 4：武器与构筑广度）

1. **推进阶段 4 G6 实施（当前主线）**：合入阶段 4 G1–G5 文档与规格 PR 至 `main` 后，从最新 `main` 切出独立 worktree 并行启动 Issues `#75`（T1）与 `#76`（T2），沿 `T1/T2 → T3 → T4 ∥ T5 → T6 → T7` 依次推进 TDD 实施、双轴评审、无头平衡模拟与双端验收。
2. **用户侧并行试玩与原型（不阻塞阶段 4）**：
   - 在 `640×360` 新主线上实机试玩，核对汉字清晰度与 30–40 分钟整局节奏（必要时按 §10 校准）；
   - `origin/prototype/d5-bow@17c5c6b` 的 Android 真机手感复验（供阶段 4A 实现参考）；
   - 按 §7 D4 在合适窗口启动角色程序化美术抛弃式原型（`prototype/<name>`，可与玩法并行）。

---

### 阶段起步文档约定（通用）

按 Matt 的流程，路线图之后直接进入 `/grill-with-docs`（产出访谈纪要、GLOSSARY 与 ADR 更新），随后由 `/to-spec` 生成该阶段唯一正式规格，再由 `/to-tickets` 拆票。若阶段前存在需要运行验证的问题，走 `/prototype` 并以 `prototype/<name>` 分支留证；若需要外部一手证据，走 `/research` 落盘 `docs/research/`。不额外撰写与 spec 重复的阶段起步文档。