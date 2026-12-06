# Handoff：垂直切片 1 交接

> 给接手的 agent：本文件只写「现状、进度、下一步」和**会直接影响你决策的约定**。
> 需求与设计的细节不在这里重复，去读下面「文档地图」里指向的原件。

## 1. 项目一句话

横版 2D 像素风动作冒险 Roguelike，Godot 4.x + GDScript，渲染后端固定 **Compatibility**，逻辑分辨率 **320×180**，目标 Windows 与 Android。

仓库：`Endercloud001/PixelGameDemo`（公开），分支 `main`。

## 2. 当前状态

**仓库只有文档和 issue，没有任何代码。** 没有 `project.godot`、没有场景、没有测试框架、没有导出预设。

- 需求访谈（步骤 4）已全部收敛，`docs/plans/basic_idea.md` 里没有【待定】项。
- 垂直切片 1 的 spec 与 20 张 ticket 已发布到 GitHub Issues。
- **下一步是步骤 6：手感原型**，从 issue #2 开始。

## 3. 文档地图

| 内容 | 位置 |
|---|---|
| 需求总纲（v1.1，全部已定） | `docs/plans/basic_idea.md` |
| 启动计划与进度 | `docs/plans/minimal_bootup_plan.md` |
| 科技树方案 v1.0（已批准） | `docs/plans/tech_tree_v1.md` |
| 全部 9 轮访谈问答（Q1–Q55） | `docs/grilling/2026-12-04-grilling-session.md` |
| 引擎选型与包体风险 | `docs/ADRs/0001-engine-choice.md` |
| 垂直切片 1 spec | issue #1；仓库快照 `docs/specs_and_tickets/vertical-slice-1.spec.md` |
| 20 张 ticket 映射与依赖图 | issue #2–#21；仓库快照 `docs/specs_and_tickets/vertical-slice-1.tickets.md` |
| 术语表 | `GLOSSARY.md` |
| 项目约定与文档目录规范 | `AGENTS.md` |
| 技术调研（引擎/美术/经济/事件/Web 等） | `docs/research/` |
| 主角参考图 | `docs/images/neko_reference.jpg` |

## 4. 已完成的工作

1. **仓库初始化**：git + GitHub，`.gitignore` 按 Godot 4 配置，`README.md`。
2. **agent 工作流配置**：`AGENTS.md`、`docs/agents/`（issue tracker 用 GitHub Issues，五个 triage 标签已建好）、`GLOSSARY.md`。
3. **技术调研与选型**：Godot 4.x + Compatibility 定案（ADR-0001）。ASTC / Basis Universal / Texture Carving 已明确排除，不要再引入。
4. **需求访谈**：9 轮 55 题，覆盖玩法、手感、经济、美术规格、世界观、科技树。
5. **首个 spec 与 tickets**：spec 为 issue #1，20 张 tracer bullet ticket 为 #2–#21，全部带 GitHub **原生 blocked-by 依赖**，标签 `ready-for-agent`。

## 5. 下一步

按 `subagent-driven-development` 逐票推进步骤 6（手感原型），每票结束跑测试、记录证据再进下一票。

**当前可开工的只有一张**：issue #2《工程骨架与 headless 测试链路》。它完成后 #3（Windows 导出）与 #4（动作映射与地面移动）可并行。

关键路径：`#2 → #4 → #5 → #8 → #9 → #12 → #16 → #17 → #19 → #20`。

其中 **#12 完成时核心演示成立**：一个角色在一个房间里移动、跳跃、砍死一个敌人。在此之前不必急着做调试面板。

## 6. 会直接影响实现的约定（不要推翻）

这些是用户拍板的，不是 agent 的临时建议：

- **命名**：三选一客体叫**契约 (Contract)**，含**正面印记 (Mark)** 与**负面印记 (negative Mark)**。旧称「属性」「词条」已停用。
- **测试接缝 2 条**：纯逻辑 `RefCounted` 单元（输入预存、土狼时间、判定框解算、顿帧查表、对象池）+ 动作映射的输入源抽象。**不伪造物理**，headless 跑真实物理做集成测试；手感靠人工试玩清单验证。
- **敌人**：可反复刷新的刷怪点，场上恒定 1 个存活敌人（这样对象池的借还才被真实验证）。
- **房间**：640×180 横向跟随，24 px 死区，整数像素对齐。
- **生命归零**：短暂顿帧 + 房间重置，**不做**死亡界面与重开流程。
- **对象池两段式**：#15/#16 先直接实例化留基线，#17 再统一入池。
- **导出配置**：`export_presets.cfg` **入库**，`export_credentials.cfg` 忽略。
- **性能硬指标**：Android 8 / 2GB / Adreno 5xx；60 FPS 目标、45 FPS 底线；内存 ≤250MB；包体按 [ADR-0002](../ADRs/0002-package-size-metrics.md) 分口径——原始产物 Windows ≤90MB、Android 双 ABI debug ≤55MB（VS2 门禁），下载体积 30/25MB（产品目标），原始产物 30/25MB 为模板裁剪后的 stretch。
- **第一原则**：流畅永远高于堆砌视觉效果。

## 7. 已知风险与未验证项

1. **Android 导出模板未验证**。ADR-0001 记录 Godot 默认包体偏大（~90MB），需自编译精简模板。ticket #21 只承诺产出可安装 debug APK 并记录实测，**不承担**压到 25MB（目标口径见 [ADR-0002](../ADRs/0002-package-size-metrics.md)）。
2. **程序化美术是最大风险**。角色关键帧必须人工或 AI 辅助后人工修整，`docs/research/art_pipeline_survey.md` 有 4 条未验证假设。
3. **默认参数表全是初值**，没有实测。80 px/s 走速这类数字只是试玩起点，不是验收标准。
4. **`gh --blocked-by` 吃的是 issue 号，不是 ticket 编号**。ticket 编号 N 对应 issue 号 N+1（spec 占了 #1）。手工加依赖时注意。

## 8. 工作方式

- 文档、issue、commit message 用**简体中文**；代码标识符、引擎 API、文件路径保持英文。
- 术语用 `GLOSSARY.md` 里的写法。
- semi-permanent 的工作流：写文档 → 跑验证 → 用事实说话 → 提交并推送。
- 实现类子代理用 Sonnet；架构与手感参数决策留在主代理。

## 9. Suggested skills

按需用 Skill 工具调用：

| 时机 | Skill |
|---|---|
| 开始实现前定模块边界与接口 | `pstack/architect` |
| 每票收尾，保证可验证状态 | `pstack/principle-sequence-verifiable-units` |
| 控制原型范围，先删后加 | `pstack/principle-subtract-before-you-add` |
| 写任何功能前先写测试 | `test-driven-development` |
| 并行实现独立 ticket | `subagent-driven-development` |
| 宣称完成、提交或建 PR 前 | `verification-before-completion` |
| 审核帧率/内存/包体实测数据 | `pstack/benchmark-checklist` |
| 以真实构建产物验收 | `pstack/principle-prove-it-works` |
| 需要重新拆票或写新 spec | `mattpocock/to-spec`、`mattpocock/to-tickets` |
| 原型阶段的取舍原则 | `mattpocock/prototype` |
