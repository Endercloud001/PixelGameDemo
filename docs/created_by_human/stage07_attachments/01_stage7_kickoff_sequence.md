# 阶段 7 起步顺序与前置工作总览

本文基于 `Endercloud001/PixelGameDemo`（`main@6c8d620`）的只读架构审计整理，用于衔接阶段 6 收口（PR `#145` / `#146`）与阶段 7（呈现层）正式启动。目标是在批量生产正式像素美术与音频资产前，先消除机械门禁缺口、预算前提冲突与运行时接缝断层。

## 总体结论

进入阶段 7 之前**不需要引入新的运行时第三方库**。仓库已内嵌 `third_party/agent-sprite-forge` 离线美术工具链，`.venv-audio/` 隔离环境已约定 `Leonxlnx/earshot` 离线 SFX 烘焙与质检边界，Godot 4.3 原生节点（`AnimatedSprite2D`、`TileMapLayer`、`Parallax2D`、`AudioServer`、`AudioStreamPlayer`）已覆盖全部呈现层需求。

真正需要在资产量产前完成的是三类轻量前置工作：机械门禁前置接线、前提冲突澄清（纳入 G1 访谈），以及运行时脚本与数据形状接缝（作为阶段 7 首个工程切片 T0）。

## 三项前置工作简要概述

| 序号 | 专项文档 | 核心问题 | 解决目标 |
| :--- | :--- | :--- | :--- |
| 1 | `04_stage7_mechanical_gates_wiring.md`（机械门禁前置接线） | `check_art_budget.py`、`check_art_quality.py`、`subset_ui_font.py --check` 尚未接入 CI；Godot 4.3 禁用 API 仍靠人工目视；UI 改动需等 20 分钟以上导出烟测才暴露断链 | 在资产高频提交前把机械规则全部沉淀为 CI 与 `pre-commit` 自动检查，并前置几秒级源码无头烟测 |
| 2 | `03_stage7_premise_conflicts_and_clarifications.md`（文档与前提冲突） | `data/art_spec.json` 的 350 KB PNG 总上限与阶段 7 全名录（4 主角 + 39 常规/精英怪 + 4 Boss + 5 场景主题）算术冲突；敌群名录与现有行为骨架（含 L3 守望者三人组）映射未定 | 在阶段 7 G1 访谈中拍板预算口径与敌群实现边界，避免做到一半被预算门禁或行为返工卡死 |
| 3 | `02_stage7_runtime_seams_and_data_shapes.md`（运行时脚本与数据形状接缝） | 普通/精英怪无 `SpriteMetadataLoader` 入口；主角硬编码单猫娘图集；`RoomTheme` 仅有 3 主题且未接 `TileMapLayer`；全仓无音频总线布局与 `AudioManager` | 先统一数据契约与运行时加载接缝，用 1 组正式样本跑通全链路，再并行展开各层资产量产 |

## 推荐执行顺序（对齐项目 Matt 工作流）

### 第 1 步：前置工程基线 PR（纯机械门禁，不阻塞 G1 访谈）

本步骤只做确定性校验与现有脚本接线，不涉及产品决策，可立即独立合入 `main`：

1. 在 `.github/workflows/ci.yml` 的 `clean-checkout-tests` 接入 `check_art_budget.py`、`check_art_quality.py` 与 `subset_ui_font.py --check`。
2. 在 `scripts/hooks/` 新增 Godot 4.3 禁用 API 静态扫描脚本并接入 `.githooks/pre-commit` 与 CI，随后精简 `AGENTS.md` 中的长表格。
3. 在 `clean-checkout-tests` 或本地测试脚本中前置源码无头 `run_flow_smoke.tscn` 检查，提前拦截 UI 布局或抽池断链。
4. 视时间顺手排查阶段 6 复盘记录的 Godot 4.3 无头退出 4 资源未释放问题（`R6-4`），消除退出阶段偶发 signal 11 噪音。

### 第 2 步：阶段 7 G1 访谈（`/grill-with-docs`）

在生成阶段 7 规格（`/to-spec`）之前，通过独立 G1 访谈关闭所有阻塞性前提冲突并回写 `ADR` / `GLOSSARY.md`：

1. 拍板 `data/art_spec.json` 的 PNG 总预算口径（按 `ADR-0009` 调整总上限，或明确资产复用策略）以及多角色登记 Schema。
2. 拍板 `docs/art_bible.md` 中 27 普通怪 + 12 精英怪 + 4 Boss 与既有 `Enemy.KIND_*` 行为骨架的映射表，明确 L3 守望者三人组的实现形态（单实体协同或三实体编队）及 `codex_entries.json` 是否同步扩容。
3. 确认三套 UI 主题在小屏（`640×360`）下的默认主题与验收口径，以及音频 10 首核心 BGM 的外部来源与 `bgm_registry` 登记规则。

### 第 3 步：合入阶段 7 规格与拆票（G4 `/to-spec` 与 G5 `/to-tickets`）

沿用阶段 6 复盘验证有效的 S7 门禁：先将阶段 7 规格与路线图更新合入 `main`，再从统一基线切出并行开发 worktree。

### 第 4 步：阶段 7 首个实现切片（T0 运行时接缝层）

在启动各层美术和音频大批量生产之前，优先完成并合入 T0 接缝切片，确保后续所有资产工单都能直接“填数据 + 跑校验”而无需修改核心战斗与场景代码：

1. 落地 `default_bus_layout.tres` 与运行时 `AudioManager`（读取 `assets/audio/audio_manifest.json`，接入 `Music` / `SFX` 总线与音量设置、BGM 循环切歌、SFX 并发池）。
2. 在 `EnemyProfile` 与 `enemy.gd` 补齐 `sprite_meta` 接缝，让普通/精英怪可直接通过 `SpriteMetadataLoader` 加载精灵表并复用 `enemy_visual.gdshader`。
3. 重构 `player.gd` 与 `CharacterSkinCatalog` 为按 `character_id` 查表加载 4 套角色主体图集与异色皮肤，同步升级 `data/art_spec.json` Schema。
4. 扩展 `RoomTheme` 为 5 个视觉主题并打通 `room.gd` 的 `TileMapLayer` 与视差背景替换边界（静态碰撞体零变更）。
5. 用现有样本（例如 `fern_beetle`、现有 3 条已烘焙 SFX 与 1 套瓦片样本）跑通端到端无头测试与导出烟测。

### 第 5 步：并行展开阶段 7 正式资产生产与双端验收

T0 合入 `main` 后，按文件写范围隔离并行推进四主角正式服饰、四层敌群与 Boss、五套场景瓦片与视差背景、三套 UI 主题美化、10 首 BGM 与全套 SFX，最后在物理 Android 设备上补齐真机 `surfaceflinger_fps` 与 `TOTAL PSS` 实测（`R6-5`）。

## 明确不需要提前做的事项

1. **暂不提前重构 `run.tscn` 的视图按需实例化（`R5-3`）**：当前主场景常驻 7 个 UI 视图（`scenes/run/run.tscn`），但在正式大图集与音频接入前缺乏真实内存热点数据。应等首批正式资产合入并拿到真机 `TOTAL PSS` 读数后，再按实测决定是否按需释放非活跃视图。
2. **不提前编写通用复杂动画状态机框架**：主角 27 帧动作集与 `SpriteMetadataLoader` 的 `actions` 字典、巨型 Boss 的 `ModularRigController` 已足够清晰，避免引入无第二调用方的抽象层。
3. **不引入新的运行时音频或动画插件**：坚守 Godot 4.3 原生能力，避免破坏 Compatibility 渲染器与 Android APK 体积余量。
