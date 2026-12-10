# 阶段 5 · T5c 弓 / 法杖构筑路线与跨近远程对位收口说明

- 对应 Issue：#102（Stage5-T5c：远程双武器机制扩充——弓 & 法杖构筑路线与跨武器对位收口）
- 基线：`b8adb6862ab8d5ef0fddecc43d6df7a323473d71`（阶段 5 规格 + T1a + T5a + T3a + T5b）
- 关联：[阶段 5 内容广度规格](stage-5-content-breadth.spec.md) §3、[ADR-0007](../ADRs/0007-stage5-content-breadth-architecture.md) 决策 4、[ADR-0006](../ADRs/0006-four-weapons-and-build-carryover.md) 决策 1–4、[G1-C 访谈纪要](../grilling/2026-12-10-stage5-g1c-contracts-and-balance88.md) Q1 / Q2、[T5b 近战路线说明](stage-5-t5b-melee-build-routes.md)

本切片在弓、法杖各补齐 1 条稀有 + 1 条史诗专属机制，使两把远程武器各自形成两条玩法可区分的构筑路线；四条新机制全部接通 `WeaponActions` / `RoomCombat` / `Player` 生产结算、休息处强化、商店净化、单目标 `3×` 伤害预算与 8 槽弹道池上限。同时按 G1-C Q2 把 T5b 的「近身范围清场」稀有对位组扩成**四武器同档显式双向对位组**，两把远程的高辨识度史诗保持全 `null` 走盈余折算。

## 新增机制数据

| 机制 ID | 武器 | 稀有度 | 正向参数 | `enhanced` 强化键 | 负向代价 |
| --- | --- | --- | --- | --- | --- |
| `blast_shot` | 弓 | `rare` | `splash_scale` 0.4、`splash_radius_pixels` 44、`splash_max_targets` 2、`charge_damage_scale` 0.85 | `splash_scale` → 0.6 | `charge_damage_scale` 0.85：蓄力箭直接伤害降低 |
| `hunter_mark` | 弓 | `epic` | `marked_damage_scale` 1.3、`mark_ticks` 120、`unmarked_damage_scale` 0.8 | `marked_damage_scale` → 1.45 | `unmarked_damage_scale` 0.8：对未标记目标箭伤降低 |
| `frost_nova` | 法杖 | `rare` | `splash_scale` 0.5、`splash_radius_pixels` 56、`splash_max_targets` 3、`slow_ratio` 0.35、`slow_ticks` 45、`direct_damage_scale` 0.8 | `splash_scale` → 0.7 | `direct_damage_scale` 0.8：法球直接伤害降低 |
| `siphon_orb` | 法杖 | `epic` | `heal_ratio` 0.6、`barrier_ratio` 0.5、`direct_damage_scale` 0.75 | `heal_ratio` → 0.8 | `direct_damage_scale` 0.75：法球直接伤害降低 |

- 契约 ID 分别为 `bow_blast_shot`、`bow_hunter_mark`、`staff_frost_nova`、`staff_siphon_orb`，登记于 `data/contracts/vertical_slice_2.json`；机制白名单在 `scripts/build/contract_draft.gd` 的 `MECHANICS`。四条机制都不占用 `charge` / `overheat` 互斥槽（`exclusive_group` 为空），因此可与既有法杖长按形态并存。
- 正负印记固定 `±0.5`；`enhanced` 只覆写一个强化键且严格提升；全部中文名称/描述通过 `test_ui_font_coverage` 的 ChillBitmap 16px 字库检查。

## 四条构筑路线

### 弓 · 箭雨清场（稀有）

- **主印记**：`blast_shot` + `scatter_shot`，净化后可搭配 `rapid_shot`。
- **打法**：完美窗口松手，让散射箭以命中敌人为中心爆开，每次爆裂冲击半径内最多两名旁侧敌人。快速射击的负印记会禁用蓄力，选取冲突契约时需要二次确认，净化后才可把追加箭并入这套齐射。
- **代价取舍**：蓄力箭直接伤害 ×0.85，纯对单时低于满蓄重箭；爆裂只覆盖命中点半径 44 像素，隔着实墙的旁侧目标不会被打到。
- **生产结算**：`RoomCombat._fire_ranged` 把 `blast_shot` 参数挂到弹道的 `hit_effects["burst"]`；`_settle_projectile` 命中后调用 `_apply_burst`，以命中点为圆心、按 `splash_scale` 结算，最多 `splash_max_targets` 个目标。

### 弓 · 猎印追命（史诗）

- **主印记**：`hunter_mark` + `heavy_shot` + `sky_shot`
- **打法**：先用一发完美箭把目标钉成「追命」对象，之后所有箭矢对同一目标 ×1.3（强化 ×1.45）；空中出手叠加天空射击，形成对单个高血量目标的长线追击。
- **代价取舍**：对未标记目标的箭伤 ×0.8，且换目标会立刻吃这层降伤；`mark_ticks` 到期后标记消失，需要重新用完美箭续期。
- **生产结算**：`WeaponActions` 按出生实例记录标记并逐 tick 推进。`RoomCombat` 根据实际命中的目标计算倍率，命中不同敌人的穿透箭会分别检查标记。完美箭命中后会标记存活的目标，目标切换时旧标记失效。

### 法杖 · 霜环爆裂（稀有）

- **主印记**：`frost_nova` + `accelerando` + `hailstorm`
- **打法**：轻点或长按的基础法球在命中点爆出霜环，冲击最多三名敌人并施加减速；配合渐快急板的连射与冰雹风暴的屏障增伤，形成先铺减速再持续压制的清场节奏。
- **代价取舍**：法球直接伤害 ×0.8，纯对单输出低于电动力学锁链；爆裂半径 56 像素、过实墙不结算。
- **生产结算**：`_fire_staff` 给基础法球挂 `hit_effects["burst"]`；`_settle_projectile` → `_apply_burst` 结算伤害并调 `apply_status(&"frost_nova", &"slow", ...)`，战斗结束时由 `clear_player_projectiles` 统一清除。

### 法杖 · 噬血法球（史诗）

- **主印记**：`siphon_orb` + `cold_current` + `accelerando`
- **打法**：靠基础法球持续命中换取续航：每次命中按目标**实际生命损失**回血 0.6（强化 0.8）并叠 0.5 倍屏障；屏障再喂给冰雹风暴的增伤与寒流的屏障获取，形成「打—盾—打」的循环。
- **代价取舍**：法球直接伤害 ×0.75，且回血/屏障严格按实际失血结算，过量伤害不转化为治疗，对残血小怪收益很低。
- **生产结算**：`_fire_staff` 挂 `hit_effects["siphon"]`；`_settle_projectile` 取 `receipt.actual_hp_loss` 调 `_player.heal` / `_player.add_barrier`，与 `cold_current` 同一口径。

两条法杖路线作用于基础法球。电动力学接管基础法球时走锁链结算，雪滚球和特殊长按形态也沿用各自的结算与触发优先级。

## 换武器对位与 `null` 盈余

按 G1-C Q2 裁定，本切片把 T5b 的两条近战稀有横扫与两条远程稀有范围机制组成**四武器同档显式双向对位组**；跨武器的第三方传递一致性由 `ContractDraft.validate_counterparts` 的 `reverse.get(third) == targets.get(third)` 校验强制成立。

| 共享构筑目标 | 稀有对位组（全部 `rare` 机制契约） |
| --- | --- |
| 范围清场 | `longsword_cleave_arc` ↔ `dual_blades_whirl_blades` ↔ `bow_blast_shot` ↔ `staff_frost_nova` |

| 来源契约 | 目标武器 | 结果 |
| --- | --- | --- |
| `bow_blast_shot` | `longsword` / `dual_blades` / `staff` | 显式同档对位到三把武器的横扫/爆裂稀有机制 |
| `staff_frost_nova` | `longsword` / `dual_blades` / `bow` | 同上，指向近战横扫或箭雨清场 |
| `bow_hunter_mark` | 其余三武器 | 全 `null` 盈余，按当前强化后稀有度 × 冻结 `0.8` 折算 |
| `staff_siphon_orb` | 其余三武器 | 全 `null` 盈余，同上 |

- 共享构筑目标是「以命中点为中心的范围清场」，因此四条稀有机制按同档双向成组；两把远程的高辨识度史诗（追命标记、噬血续航）保持全 `null`，与 T5b 的 `longsword_execution` / `dual_blades_overdrive` 一起走单屏盈余折算。
- 既有 96 条阶段 4 对位行、`0.8` 折算率与第 1/2 层 `16/24` 点上限未改动，由 `test_contract_pool_freeze` 继续锁定；本切片只新增 4 行并改写 T5b 的 2 行（T5b 文档已声明跨近远程方向待 T5c 补齐）。

## 通用约束接线

- **8 槽弹道池**：`RoomCombat` 的 `_projectile_pool` 固定 `PLAYER_PROJECTILE_CAPACITY = 8` 并采用 `Overflow.REJECT`；溢出弹数按 `1 + overflow_coefficient × 溢出/实际发射` 浓缩进本次发射，满槽时改为给下一次成功发射附加 `full_pool_damage_bonus`。四条新机制的范围结算都是命中后的即时派生伤害，不额外占用弹道槽。
- **`3×` 单目标预算**：`_apply_damage` 以 `RunBuild.mechanic_damage_limit(base_damage, 3.0)` 按「攻击编号 + 出生实例」记账；爆裂/霜环与主判定共用同一 `attack_id`，因此单目标总伤始终被夹在 3 倍基础伤害内。
- **实墙与重复结算**：每次爆裂从被箭或法球直接击中的敌人锚点逐目标检查 `_solid_wall_hit`。直接命中和溅射共用攻击编号与伤害账本，穿透箭经过本次已溅射的敌人时跳过该敌人并继续飞行。
- **负向读数口径**：所有惩罚都只在 `"-<mechanic_id>"` 负印记存在时读取（`WeaponActions.penalty` / `mechanics.get("-<id>")`），商店净化后立刻恢复全额。

## 回归入口

- `tests/test_stage5_ranged_contracts.gd`：逐条覆盖 4 条机制的战斗生效（含爆裂目标数上限、实墙阻挡、同攻击防重复）、休息处强化、商店净化后惩罚消失、`3×` 预算、8 槽弹道拒绝与溢出浓缩/满槽蓄势、四武器同档对位往返、`null`（含强化）盈余单屏选购提交，以及阶段 4 旧 `v2` 存档零迁移读取。
- `tests/test_stage5_melee_contracts.gd`：T5b 共享横扫组断言更新为四武器同档（行数 100 → 104）。
- 全量回归：`scripts/run_tests.ps1`（`test_manifest.json` 路径见交付回报）。
