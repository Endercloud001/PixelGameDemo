# 阶段 1（占位三层 24 节点贯通）`/grill-with-docs` 复核记录

- 日期：2026-12-07
- 基线：`main` `f3beb45` + 工作树未提交路线图与文档更新
- 适用技能：`grill-with-docs`（`grilling` + `domain-modeling`）
- 目标：收敛「先以占位内容走通三层 24 节点」进入 `/to-spec` 前的决策前沿，区分**事实**、**已定**、**可逆【agent 默认】**与**待确认共享理解**。

## 1. 领域模型与规则核对（`domain-modeling`）

- **术语表核对**（[GLOSSARY](../../GLOSSARY.md)）：阶段 1 涉及的「一局 (run)」「层 (floor)」「节点 (node)」「固定路线 (fixed route)」「重选主武器 (weapon re-pick)」「局内货币 (run currency)」「局外货币 (meta currency)」「契约 (Contract)」「正面印记 (Mark)」「负面印记 (negative Mark)」「怜悯机制 (pity mechanic)」「休息处选项 (rest option)」均已有明确定义，**无新术语需追加**。
- **ADR 核对**（[ADR-0001](../ADRs/0001-engine-choice.md)、[ADR-0002](../ADRs/0002-package-size-metrics.md)）：阶段 1 的占位形态与参数均属可逆临时设计，不满足「难撤回 + 无上下文会困惑 + 真实权衡」三项阈值，**不新增 ADR**。

## 2. 既有事实与代码核查

1. **路线与地图**：`scripts/run/route_generator.gd` 已按种子生成 3 层 × 8 节点（共 24 节点）固定路线；`scripts/ui/route_view.gd` 已自下而上渲染 3 层，当前非 `PLAYABLE_TYPES`（仅 `combat` 与 `event`）标为「仅占位」。
2. **入口与控制**：`scripts/run/run_controller.gd` 当前在 `_ready()` 直接以 `@export var start_seed: int = 1` 开局；`event` 节点当前为 45 tick 自动提示后返回地图；`get_summary_text()` 仅展示合并后的印记与重开提示，尚无种子输入界面、商店/休息/精英/Boss 节点入口与局外货币展示。
3. **状态机**：`scripts/run/run_state.gd` 已具备 `snapshot()` / `from_snapshot()` 序列化，但尚无 `currency`、`elite_wins`、`floors_cleared` 字段；且 `advance_to()` 允许同层跳点、`report_battle_result()` 不要求处于战斗中，存在路线图 §4 所列状态欠账。
4. **敌人生命覆盖**：`scripts/actors/enemy.gd` 通过 `enemy.max_health`（默认 `3`）绑定到 `BattleRoom.parameters`（`scripts/rooms/room.gd`），支持在房间挂载后/生成前通过参数表覆盖生命值。
5. **经济与局外公式**：[经济方案](../research/economy_system_plan.md) §1 给出开局 `99`【已定】、普通战斗 `12`（10–14）/ 精英 `28`（24–32）/ Boss `20`【假设】；[科技树 v1](../plans/tech_tree_v1.md) 已批准 `M = 精英胜场 + 2 × 通过层数 + 3 × 通关`（单局上限 `12`）。

## 3. 决策前沿收敛（全部分支）

| 分支 | 分类 | 结论与理由 |
| --- | --- | --- |
| 三层 24 节点占位先行 | **【用户已定】** | 沿用路线图 §6.1，不重开 |
| 精英、Boss 占位形态 | **【agent 默认】**（可逆） | 复用 `BattleRoom` 与 `Enemy`，通过 `enemy.max_health` 设为普通 `3` / 精英 `5` / Boss `9`（【候选】），不做新行为（§6.3） |
| 商店、休息处、事件占位深度 | **【agent 默认】**（可逆） | 共用单屏选项界面；商店提供至少 1 项可花钱占位商品＋离开，休息处提供恢复 30% 最大生命（向上取整，3 血回 1）＋离开，事件仅「免费离开」 |
| 第 1、2 层 Boss 后重选主武器 | **【agent 默认】**（可逆） | 为满足 §6.5「阶段 4 依赖阶段 1 的重选武器流程壳」，第 1、2 层 Boss 战后弹出单屏占位「重选主武器（占位：当前仅长剑可用）→ 继续」，第 3 层 Boss 后直接进入胜利结算 |
| 局内货币初值与战斗奖励 | **初始【已定】 / 奖励【agent 默认】** | 开局 `99`【已定】；普通 `12` / 精英 `28` / Boss `20`（阶段 1 固定值，标为【候选】参数），与经济方案 §1 一致 |
| 结算页内容与重开路径 | **【agent 默认】**（可逆） | 胜利与败北结算均显示种子、剩余生命、局内货币、合并后印记、按科技树 v1 计算的 `M`（不落盘），并支持同种子重开或回到种子输入 |
| 种子输入范围与错误处理 | **【agent 默认】**（可逆） | 十进制 `0–2147483647`，默认 `1`，非法输入留在输入界面报错并保留当前局状态 |
| `RunState` 状态机收口 | **【agent 默认】**（可逆） | 禁止同层跳点、禁止跨层未通关推进、校验战斗与领奖阶段；`snapshot()` 补齐 `currency`、`elite_wins`、`floors_cleared` |
| 测试接缝 | **【初步设想】** | `RunState` 纯逻辑单测 + `run.tscn` 整局流程测试；**正式接缝确认留待 `/to-spec`（G4）** |

## 4. 未决与待确认事项

- **无阻塞本轮的必须提问项**：上述各分支均未发现会造成高代价返工或必须由用户立即裁定的语义分歧。
- **尚待用户确认共享理解的事项**：
  1. 以上可逆【agent 默认】已依授权选定并记录，无需逐项审批；请确认对阶段 1 收敛结果的共享理解，若对其中的取舍（如第 1/2 层 Boss 后的占位重选壳、商店 1 项花钱占位、败北结算展示 `M`）有异议请直接指出。
  2. 后续若获授权进入 `/to-spec`，将在 G4 正式确认测试接缝。
