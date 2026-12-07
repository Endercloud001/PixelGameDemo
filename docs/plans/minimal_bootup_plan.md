# 最小启动计划（Minimal Bootup Plan）

> 版本 v0.1（2026-12-04）。目标：从“只有想法”走到“一个能在 PC 和手机上跑起来、手感可验证的最小原型”，并为后续迭代建立文档与工作流基础。
> 输入文档：`docs/plans/basic_idea.md`。

## 0. 当前状态

| 项 | 状态 |
|---|---|
| 项目目录与 `docs/` 子目录 | 已建好（ADRs、archived、created_by_human、grilling、plans、research、specs_and_tickets） |
| Home Repo skills | 已连接，通过 `personal-wiki-skills` 解析器调用（`tools/skills.py resolve <source>/<name>`） |
| git / gh CLI | 可用，gh 已登录账号 `Endercloud001` |
| Git 仓库 / GitHub Repo | 已创建并推送（`Endercloud001/PixelGameDemo`，公开） |
| 引擎 | 已选定 Godot 4.x + Compatibility → `docs/ADRs/0001-engine-choice.md` |

## 0.1 进度

- 步骤 1–3 已完成。
- 步骤 4（需求访谈）已完成第 1–9 轮，全部【待定】项收敛，正式完成。
- 步骤 5（首个 spec 与 tickets）已完成：spec 为 GitHub issue #1，20 张 tracer bullet ticket 为 #2–#21，全部带原生 blocked-by 依赖。仓库内快照见 `docs/specs_and_tickets/`。
- 步骤 6 已完成。Windows 与 Android 真机可运行第一个垂直切片，20 张实施票已关闭。音频由切片规格明确延期，Web 导出为可选项。
- 步骤 7 已完成本轮验收。用户逐项确认 Windows 试玩清单第 1–9 项，确认 Android 真机操作，并决定保留现有模块、按需重构。[验收工单 #1](https://github.com/Endercloud001/PixelGameDemo/issues/1) · [下一轮实施计划](vertical_slice_2_plan.md)
- 后续（2026-12-07）：切片 2 已完成；阶段 1（占位三层 24 节点贯通：`#33–#38`）亦已完成实施、双端/真机取证并通过 [PR #39](https://github.com/Endercloud001/PixelGameDemo/pull/39) 合入 `main`（`e86c739`），详见[开发路线图（草案）](game_development_roadmap.md)与[阶段 1 工单与实测取证](../specs_and_tickets/stage-1-placeholder-run.tickets.md)。

### 启动计划验收记录

| 步骤 | 核对结果 | 证据 |
| --- | --- | --- |
| 1 仓库初始化 | `main` 和 GitHub 仓库已建立并可用。当前仓库为公开，原案第 3 节「私有仓库」与实际配置有差异 | [GitHub 仓库](https://github.com/Endercloud001/PixelGameDemo) |
| 2 Agent 工作流 | 工单、标签、ADR、术语表和可执行派发校验已落地；根指令采用当前精简版 | [协作指引](../agents/issue-tracker.md) · [派发约定](../agents/subagent-dispatch.md) · [PR #27](https://github.com/Endercloud001/PixelGameDemo/pull/27) |
| 3 技术选型 | Godot 4.3 与 Compatibility 已在双端交付中验证 | [引擎 ADR](../ADRs/0001-engine-choice.md) |
| 4 需求访谈 | 访谈结论已进入构想、术语表和首轮规格 | [访谈记录](../grilling/2026-12-04-grilling-session.md) · [项目构想](basic_idea.md) |
| 5 切片规格与任务 | #1 下的 #2–#21 全部关闭 | [切片规格](../specs_and_tickets/vertical-slice-1.spec.md) · [实施票发布记录](https://github.com/Endercloud001/PixelGameDemo/pull/28#发布记录) |
| 6 手感原型 | 单房间、参数热改、调试面板、双端构建及试玩已交付 | [PR #28 验证记录](https://github.com/Endercloud001/PixelGameDemo/pull/28#验证) |
| 7 验证与收尾 | 主分支 191 项测试与 Windows 导出烟测通过，真机数据与审查结果已归档；用户批准保留原型 | [主分支 CI](https://github.com/Endercloud001/PixelGameDemo/actions/runs/47621655463) · [下一轮实施计划](vertical_slice_2_plan.md) |

版本边界按 [切片规格](../specs_and_tickets/vertical-slice-1.spec.md#out-of-scope) 执行。Windows 84,368,016 字节及 Android 53,812,032 字节为官方模板对照值。原定 30 MB / 25 MB 目标仍有效，精简模板与「空项目 → 5 MB」实验继续在 ADR-0001 下跟踪。

## 1. 步骤总览

| # | 步骤 | 产出 | 主要工具 / skill | 需要用户参与 |
|---|---|---|---|---|
| 1 | 初始化仓库并关联 GitHub | 本地 git + 私有 GitHub Repo | `git`、`gh`；`chinese-git-workflow`（如需 Gitee 镜像） | 确认仓库名与可见性 |
| 2 | 配置 agent 工作流 | `CLAUDE.md`、`docs/agents/`、`GLOSSARY.md` | `mattpocock/setup-matt-pocock-skills` | 确认 issue tracker 类型 |
| 3 | 技术调研与选型 | 调研报告 + ADR-0001 引擎选型 | `mattpocock/research`（后台子代理）、`agent-reach` | 拍板引擎 |
| 4 | 需求访谈收敛 | grilling 记录、ADR、更新后的 basic_idea | `mattpocock/grill-with-docs`（= grilling + domain-modeling） | 是，主要环节 |
| 5 | 写首个 spec 与 tickets | 垂直切片 spec + 带依赖的 tickets | `mattpocock/to-spec`、`mattpocock/to-tickets` | 审阅 |
| 6 | 手感原型（throwaway） | 一个房间内的移动/跳跃/攻击原型 | `mattpocock/prototype`、`test-driven-development` | 试玩反馈 |
| 7 | 验证与收尾 | 性能/体积实测数据，下一轮计划 | `verification-before-completion`、`run`、`requesting-code-review` | 确认是否进入正式开发 |

## 2. 各步骤细节

### 步骤 1：初始化仓库并关联 GitHub

操作：
1. `git init`，默认分支 `main`。
2. 添加 `.gitignore`（引擎选定后补充对应规则）、`README.md`（一句话简介 + 文档目录说明）。
3. 首次提交 `docs/` 现有内容。
4. `gh repo create <name> --private --source . --push`。

注意：创建远程仓库属于对外操作，执行前需用户确认仓库名、公开/私有。

### 步骤 2：配置 agent 工作流

操作：
1. 解析并执行 `mattpocock/setup-matt-pocock-skills`：设定 issue tracker（建议 GitHub Issues；若想离线，可用本地 markdown 放在 `docs/specs_and_tickets/`）、triage 标签、ADR 与术语表位置。
2. ADR 目录：沿用现有 `docs/ADRs/`，在配置中指明，避免再建 `docs/adr/`。
3. 用 `/init` 生成项目 `CLAUDE.md`，写入：文档目录约定、性能第一原则、数值平衡硬约束。

### 步骤 3：技术调研与选型

操作：
1. 后台子代理（Sonnet，中等强度）已在执行引擎与技术调研：对比 Godot 4、Phaser/TS + Web 封装、Defold、LÖVE 等，并评估 ASTC、Basis Universal、Sprite Atlas、程序化纹理与音频、对象池在候选引擎中的可行性。
2. 主代理阅读报告，向用户给出推荐与取舍。
3. 用户拍板后写 `docs/ADRs/0001-engine-choice.md`。

选型的关键判据：包体大小、低端机性能、手机支持、能否在 CLI 下由 agent 编辑和测试、许可证。

### 步骤 4：需求访谈收敛

操作：
1. 执行 `mattpocock/grill-with-docs`，逐条追问 `basic_idea.md` 中的【待定】项。优先级：
   - 单局时长与层/节点结构；
   - 手机操作方式与屏幕方向；
   - 可量化的性能/体积目标；
   - 数值平衡的具体规则（加法/乘法、上限、弹道数上限）；
   - 美术生产方式（手绘 + 程序化变体的边界）；
   - “Texture Carving”具体指什么。
2. 访谈记录存 `docs/grilling/`，每个重大决定落一篇 ADR，术语进 `GLOSSARY.md`。
3. 把结论回写到 `basic_idea.md`（升级为 v0.2）。

### 步骤 5：写首个 spec 与 tickets

范围只取第一个垂直切片：**“一个角色在一个房间里移动、跳跃、攻击一个敌人”**，并包含以下手感机制：土狼时间、输入预存、分级顿帧、偏袒玩家的判定框、对象池。

操作：
1. `mattpocock/to-spec` 生成 spec，存 `docs/specs_and_tickets/`（或发布到 GitHub Issues）。
2. `mattpocock/to-tickets` 拆成带阻塞关系的 tickets。

明确不在本切片内：地图节点、三选一构筑、科技树、程序化音乐、残血保护（这些放到后续切片）。

### 步骤 6：手感原型

操作：
1. 按 `mattpocock/prototype` 原则搭建：占位色块美术 + 程序化生成的简单音效。
2. 手感参数（土狼时间帧数、输入缓存时长、顿帧分级）做成可调配置并暴露调试面板，方便试玩时调参。
3. 纯逻辑部分（输入缓存、判定框、对象池）用 TDD 写单元测试。
4. 构建 PC 版与 Android/Web 版各一次，确认能在手机上运行。

子代理分配：
- 独立的 ticket 可用 `subagent-driven-development` 并行实现，实现类子代理用 Sonnet 或 GPT 6.2-Sol 等；
- 涉及架构或手感参数设计的决策留在主代理（Opus）处理；
- 简单的文件整理、格式化可交给 Haiku 或 DeepSeek 等。

### 步骤 7：验证与收尾

操作：
1. `verification-before-completion`：实际运行构建、测试，记录包体大小、帧率、内存。
2. `requesting-code-review` 或 `/code-review` 审查原型代码。
3. 用户试玩并反馈，决定原型代码是保留重构还是丢弃重写。
4. 产出下一轮计划（地图节点系统 + 三选一构筑），存 `docs/plans/`。

## 2.5 p-stack skills 的使用点

| 步骤 | p-stack skill | 用途 |
|---|---|---|
| 3、4 | `pstack/principle-experience-first` | 做范围与手感取舍时，优先玩家体验 |
| 5 | `pstack/architect` | 写代码前先定模块结构与接口（输入缓存、判定框、对象池） |
| 5、6 | `pstack/principle-sequence-verifiable-units` | 每个 ticket 结束时都处于可验证状态 |
| 6 | `pstack/principle-subtract-before-you-add` | 控制原型范围，先删后加 |
| 7 | `pstack/benchmark-checklist` | 审核帧率、内存、包体的实测数据是否可信 |
| 7 | `pstack/principle-prove-it-works` | 以真实构建产物验收，而非“能编译”就算完成 |
| 7（可选） | `pstack/interrogate` | 对原型代码或设计做对抗式审查 |

## 3. 完成标准

- GitHub 私有仓库已建立并推送。
- ADR-0001（引擎选型）已落地。
- `basic_idea.md` 中最关键的【待定】项已收敛。
- 手感原型可在 PC 和至少一台手机上运行，并有实测的体积、帧率数据。

## 4. 风险与应对

| 风险 | 应对 |
|---|---|
| 范围膨胀，过早开发构筑/地图系统 | 严格只做步骤 5 的垂直切片 |
| ASTC/Basis 等纹理压缩对小像素图收益有限，反而增加复杂度 | 以调研结论为准，必要时在 ADR 中明确放弃 |
| 程序化美术质量不达预期 | 允许主体角色手绘/免费素材，程序化用于变体与环境 |
| 引擎需要 GUI 编辑器，agent 难以自动化 | 选型时把 CLI 可测试性作为硬性判据 |
