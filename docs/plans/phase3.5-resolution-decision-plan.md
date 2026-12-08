# 阶段 3.5（跨阶段专项）｜320×180 逻辑分辨率与汉字清晰度决策计划

> 创建日期：2026-12-09
> 起始基线：`main` / `origin/main` = `eaf0793d19ed331e03b8505377f7efdf211706bf`（阶段 3 持久化已完成 G1–G8 并归档冻结）
> 定位：本计划用于承接跨阶段高优待议题——「`320×180` 逻辑分辨率下的汉字清晰度」，在进入**阶段 4（武器与构筑广度）**前产出可验证证据、可视化对比原型与正式架构拍板（ADR），**本文本身不是 spec，也不授权直接改造主线**。

## 1. 背景与待解问题

- **问题来源**：用户在阶段 3 访谈（[2026-12-08-stage3-grilling.md](../grilling/2026-12-08-stage3-grilling.md) Q10）与实机体验中反馈，当前 `320×180` 逻辑分辨率下汉字像素密度过低、难以辨认；要求在**保持像素风**的前提下，确保字体与场景清晰可见，避免后续引入正式美术后造成不可逆的体验受损。
- **已登记位置**：[路线图 §8 迷雾](game_development_roadmap.md) 与 [阶段 3 复盘 P2](../retro/retro_%2362-%2366_stage3_persistence.md)。
- **为什么必须专项决策**：
  1. 属于「必须亲眼看到才能拍板的 UI/视觉问题」（`ask-matt`：*"a UI you have to see"*）；
  2. 涉及重开路线图 §5 已定规则（`逻辑分辨率 320×180，viewport 拉伸、整数缩放`），按路线图 §10 **必须先有实测证据，再由用户明确同意并记入 ADR**；
  3. 强关联多项项目硬约束与波及面。

## 2. 项目硬约束与现状参考（新对话必核对）

| 约束 / 现状 | 当前事实（基线 `eaf0793`） | 参考文档 / 代码 |
|---|---|---|
| 引擎与渲染器 | Godot 4.3.stable、GDScript、Compatibility 渲染器 | `project.godot`、`README.md` |
| 当前显示配置 | 逻辑视口 `320×180`、`viewport` 拉伸、整数缩放；桌面默认窗口 `960×540`；UI 使用 `fusion-pixel-10px-ui.ttf` / `8px` 子集字体 | `project.godot`、`scripts/ui/ui_font.gd`、`scripts/tools/subset_ui_font.py`、`tests/test_ui_font_coverage.gd` |
| Android 包体门禁 | 双 ABI debug APK 上限 `55,000,000` 字节；阶段 3 实测 `54,477,301` 字节，**剩余余量 `522,699` 字节（约 522 KB）**；禁止用非同口径手段达标 | [ADR-0002](../ADRs/0002-package-size-metrics.md)、`reports/stage3-t5-evidence/acceptance.md` |
| Windows 包体门禁 | 单 EXE 上限 `90,000,000` 字节；阶段 3 实测 `85,063,488` 字节 | [ADR-0002](../ADRs/0002-package-size-metrics.md) |
| 性能底线 | 60 FPS 目标、最低完整秒 `≥ 45 FPS`、PSS `≤ 250 MB`（阶段 3 MuMu 12 实测 53 FPS / 235.12 MB） | [路线图 §5](game_development_roadmap.md) |
| 自动化烟测波及面 | `scripts/tools/run_android_24_nodes.py` 依赖 `ViewportMapping`（基于逻辑分辨率和像素色块坐标点击/判态）；`scripts/demo/run_flow_smoke.gd` 依赖控件点击 | `scripts/tools/run_android_24_nodes.py`、`scripts/demo/run_flow_smoke.gd` |
| 仓库纪律 | 禁止直接 `git push origin main`（走 PR）；严禁修改 `docs/archived/`；保留 `origin/prototype/d5-bow@17c5c6b` 原状；派发子代理前读 [派发约定](../agents/subagent-dispatch.md) | `AGENTS.md`、`docs/agents/subagent-dispatch.md` |

## 3. 核心结论与推荐执行链路（Matt + p-stack 路由）

依据 Home Repo 的 `mattpocock/ask-matt` 与本项目 `p-stack` 辅助原则，本议题采用以下四步链路：

> **`mattpocock/research` + `pstack/blast-radius`** → **`mattpocock/prototype`（配 `pstack/principle-exhaust-the-design-space`）** → **`mattpocock/grill-with-docs`（含 `mattpocock/domain-modeling` / ADR）** → **视拍板体量决定主线实施路径**

| 步骤 | 对应 Skill | 目标与产出 |
|---|---|---|
| **步骤 1：技术边界与波及面调研** | `mattpocock/research`（后台）+ `pstack/blast-radius` | 1. 调研 Godot 4.3 Compatibility 在 Windows + Android 下 2–3 种候选管线的一手可行性、优缺点与性能/字库体积影响（至少对比：① 维持 `320×180` 像素世界 `SubViewport` + 高清 UI `CanvasLayer`；② 改用 `canvas_items` 拉伸 + 像素世界缩放；③ 提高整体逻辑分辨率如 `480×270` / `640×360` 并按整数倍绘制像素世界）；<br>2. 盘点各方案对现有 UI（`TitleView`、`SaveSlotView`、`RouteView`、`ShopView`、`RestView`、`EventView`、`ContractView`、`TouchControls`）、输入坐标、48×48 美术比例、`run_android_24_nodes.py` 的 `ViewportMapping` 以及 `522 KB` APK 余量的真实波及面；<br>3. 产出带一手来源引用的调研报告，落盘 `docs/research/ui_resolution_and_clarity_survey.md`。 |
| **步骤 2：并排可视化对比原型** | `mattpocock/prototype` + `pstack/principle-exhaust-the-design-space` | 1. 在独立原型分支 `prototype/ui-clarity`（不合入 `main`）搭建抛弃式对比原型；<br>2. **并排提供 2–3 个可一键切换的方案**（含当前 `320×180` 原版作为对照组），覆盖典型中文 UI 文案（主界面/存档栏位/商店/事件长文本）与像素战斗场景同屏展示；<br>3. 在 Windows 桌面窗口与 MuMu/Android 模拟器上实测对比，留存截图、FPS/PSS 及字库体积增量数据（落盘 `reports/<run-id>/`），并整理原型结论 `docs/prototypes/ui_clarity_findings.md` 供用户肉眼裁定。 |
| **步骤 3：用户拍板与文档留痕** | `mattpocock/grill-with-docs`（内含 `mattpocock/domain-modeling`） | 1. 带着步骤 1 调研与步骤 2 实机对比观感，由独立访谈子代理（或短平快访谈）与用户确认最终方案、字体/分辨率目标、是否调整美术/触屏比例及包体预算取舍；<br>2. 沉淀正式 **ADR-0005**（记录新视口/UI 渲染管线与权衡）；<br>3. 按路线图 §10 在 [路线图 §5](game_development_roadmap.md) 追加「变更」行（保留原文不删），如有新术语同步更新 [GLOSSARY.md](../../GLOSSARY.md)。 |
| **步骤 4：落入主线（拍板后启动）** | `/to-spec` → `/to-tickets` → `/implement` + `/code-review`（若改动仅单票规模可直接 `/implement` + `/code-review`） | 按拍板方案改造主线代码、同步更新字体守卫与 `run_android_24_nodes.py` 坐标映射，过全套无头测试、Windows 烟测、Android APK `≤ 55 MB` 门禁及真机/模拟器 24 节点验证后合入 `main`。 |

### 为什么不直接采用其他 Skill？
- **不先盲开 `/grill-with-docs`**：缺乏实机对比画面时，「清晰度是否达标、与像素风是否协调」无法在纸面收敛，容易反复推翻；
- **不用 `/wayfinder`**：该议题是聚焦的跨阶段单点架构决策，而非多阶段大型迷雾工程；
- **不用 `/diagnosing-bugs`**：这不是回归故障，而是 `320×180` 逻辑视口在中文像素密度上的早期设计取舍。

## 4. 承接对话的建议起步动作

1. 核对本地 `main` 与 `origin/main` 处于干净基线（预期 `eaf0793d19ed331e03b8505377f7efdf211706bf` 或其后最新 `main`）；
2. 确认是否先把本计划文档经 PR 合入 `main`（或直接在步骤 1 调研完成后与调研文档一并提交 PR）；
3. 启动步骤 1：**`mattpocock/research` + `pstack/blast-radius`** 调研，拿出一手结论与 2–3 个候选方案后，再向用户确认切出 `prototype/ui-clarity` 搭建并排对比原型。
