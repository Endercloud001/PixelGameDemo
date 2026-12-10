# 阶段 5 · T5b 长剑 / 双刃构筑路线与对位说明

- 对应 Issue：#101（Stage5-T5b：近战双武器机制扩充——长剑 & 双刃构筑路线）
- 基线：`80e3b2fe9636d0c102483d7880794e0108d6a6cd`（阶段 5 规格 + T5a 契约池基础架构）
- 关联：[阶段 5 内容广度规格](stage-5-content-breadth.spec.md) §3、[ADR-0007](../ADRs/0007-stage5-content-breadth-architecture.md) 决策 4、[ADR-0006](../ADRs/0006-four-weapons-and-build-carryover.md)、[G1-C 访谈纪要](../grilling/2026-12-10-stage5-g1c-contracts-and-balance88.md) Q1 / Q2

本切片在长剑、双刃各补齐 1 条稀有 + 1 条史诗专属机制，使两把武器各自形成两条玩法可区分的构筑路线。四条新机制全部接通 `WeaponActions` / `RoomCombat` / `Player` 生产结算、休息处强化、商店净化与单目标 `3×` 伤害预算。

## 新增机制数据

| 机制 ID | 武器 | 稀有度 | 正向参数 | `enhanced` 强化键 | 负向代价 |
| --- | --- | --- | --- | --- | --- |
| `cleave_arc` | 长剑 | `rare` | `sweep_scale` 0.6、`sweep_radius_pixels` 46、`main_damage_scale` 0.8 | `sweep_scale` → 0.7 | `main_damage_scale` 0.8：正面单体伤害降低 |
| `execution` | 长剑 | `epic` | `execute_threshold_ratio` 0.35、`execute_damage_scale` 2.2、`healthy_damage_scale` 0.7 | `execute_damage_scale` → 2.6 | `healthy_damage_scale` 0.7：对健康目标伤害降低 |
| `whirl_blades` | 双刃 | `rare` | `sweep_scale` 0.6、`sweep_radius_pixels` 42、`main_damage_scale` 0.8 | `sweep_scale` → 0.8 | `main_damage_scale` 0.8：正面单体伤害降低 |
| `overdrive` | 双刃 | `epic` | `damage_bonus_scale` 1.2、`heal_ratio` 0.4、`self_damage` 1 | `damage_bonus_scale` → 1.4 | `self_damage` 1：每次挥斩自损 1 生命 |

- 契约 ID 分别为 `longsword_cleave_arc`、`longsword_execution`、`dual_blades_whirl_blades`、`dual_blades_overdrive`，登记于 `data/contracts/vertical_slice_2.json`；机制白名单在 `scripts/build/contract_draft.gd` 的 `MECHANICS`。
- 正负印记固定 `±0.5`；`enhanced` 只覆写强化键且严格提升；全部中文名称/描述通过 `test_ui_font_coverage` 的 ChillBitmap 16px 字库检查。

## 四条构筑路线

### 长剑 · 回旋控场（稀有）

- **主印记**：`cleave_arc` + `blade_wave` + `guard_barrier`
- **打法**：保持中距离用剑气消耗；被贴身时挥砍开帧横扫攻击框之外的敌人，起手同时叠招架屏障，适合多目标房间。
- **代价取舍**：换掉纯单体爆发，主目标近身伤害 ×0.8；横扫只覆盖半径 46 像素内的侧后目标。
- **生产结算**：`RoomCombat._sweep_melee` 在有效帧首帧对攻击框外、半径内目标按 `sweep_scale` 结算，与主判定同一攻击编号共用预算。

### 长剑 · 处决爆发（史诗）

- **主印记**：`execution` + `heavy_slash` + `bleeding_slash`
- **打法**：先用轻斩与流血把目标压到 35% 生命以下，再用蓄势重斩处决；对低血量目标单次 ×2.2（强化 ×2.6）。
- **代价取舍**：对健康目标 ×0.7，且重斩前摇更长；需要先铺垫血线。
- **生产结算**：`_settle_player_attack` 按命中前的目标生命比例选择 `execute_damage_scale` / `healthy_damage_scale`。

### 双刃 · 旋刃清场（稀有）

- **主印记**：`whirl_blades` + `combo_haste` + `aerial_followup`
- **打法**：两段快斩各自横扫周围敌人，全中后缩短下一套连击，适合连续处理成群小怪。
- **代价取舍**：主目标单体 ×0.8，纯对单时输出低于不选该机制的同档构筑。
- **生产结算**：两段挥砍的有效帧首帧各触发一次 `_sweep_melee`，每段使用独立攻击编号与预算。

### 双刃 · 超频连斩（史诗）

- **主印记**：`overdrive` + `backstab` + `shadow_leech`
- **打法**：靠背刺与双斩增伤打单体爆发，命中后按实际生命损失吸血，续航来自连续命中。
- **代价取舍**：每次挥斩先自损 1 生命，落空时纯亏；吸血按 `actual_hp_loss` 结算，过量伤害不转化为治疗。
- **生产结算**：`_start_melee_active` 扣自损；`_settle_player_attack` 用 `damage_bonus_scale` 增伤并按 `actual_hp_loss × heal_ratio` 回血。

## 换武器对位与 `null` 盈余

按 G1-C Q2 裁定同时覆盖两类转换：

| 来源契约 | 目标武器 | 结果 |
| --- | --- | --- |
| `longsword_cleave_arc` | `dual_blades` | 显式同档对位到 `dual_blades_whirl_blades` |
| `dual_blades_whirl_blades` | `longsword` | 显式同档对位到 `longsword_cleave_arc` |
| `longsword_execution` | 其余三武器 | 全 `null` 盈余，按当前强化后稀有度 × 冻结 `0.8` 折算 |
| `dual_blades_overdrive` | 其余三武器 | 全 `null` 盈余，同上 |

- 共享构筑目标是「近身范围清场」，因此稀有对按同档双向显式对位；两把武器的高辨识度史诗保持全 `null`，走单屏盈余折算。
- 跨近远程方向（`bow` / `staff`）本切片先填 `null`，待 T5c 视需补跨组对位。
- 既有 96 条阶段 4 对位行、`0.8` 折算率与第 1/2 层 `16/24` 点上限未改动，由 `test_contract_pool_freeze` 继续锁定。

## 回归入口

- `tests/test_stage5_melee_contracts.gd`：逐条覆盖 4 条机制的战斗生效、休息处强化、商店净化、单目标 `3×` 预算、长剑↔双刃对位转换、`null`（含强化）盈余单屏换武器提交，以及阶段 4 旧 `v2` 存档携带新机制的零迁移读取。
- 全量回归：`scripts/run_tests.ps1`（`test_manifest.json` 路径见交付回报）。
