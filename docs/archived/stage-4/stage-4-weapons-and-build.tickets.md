# 阶段 4：武器与构筑广度 —— 工单映射与实施参考（已发布 `#75–#81`）

> **状态**：G5 拆票已获用户确认并发布为 GitHub Issues `#75–#81`（`ready-for-agent`，`sync_issue_deps.py --apply` 校验 `FAIL=0`，2026-12-09）；后续实时进度与验收证据只保留在 GitHub Issue / PR，本映射不在实施中双向回写。
> **来源规格**：[阶段 4 本地规格](stage-4-weapons-and-build.spec.md)（G4 5 条测试接缝与 G5 7 票粒度/阻塞边均已获用户确认）。
> **Issue 映射**（`T1–T7` → 真实 Issue 号与原生 `blockedBy`）：
> - `T1` → [#75](https://github.com/Endercloud001/PixelGameDemo/issues/75)（无前置阻塞）
> - `T2` → [#76](https://github.com/Endercloud001/PixelGameDemo/issues/76)（无前置阻塞）
> - `T3` → [#77](https://github.com/Endercloud001/PixelGameDemo/issues/77)（`blockedBy`: #75, #76）
> - `T4` → [#78](https://github.com/Endercloud001/PixelGameDemo/issues/78)（`blockedBy`: #77）
> - `T5` → [#79](https://github.com/Endercloud001/PixelGameDemo/issues/79)（`blockedBy`: #76）
> - `T6` → [#80](https://github.com/Endercloud001/PixelGameDemo/issues/80)（`blockedBy`: #78, #79）
> - `T7` → [#81](https://github.com/Endercloud001/PixelGameDemo/issues/81)（`blockedBy`: #80）
> **参考调研**：[阶段 4 武器与构筑实现调研](../../research/stage4_weapons_and_build_implementation_survey.md)（含 Godot 4.3 一手资料与 10 个 GitHub 仓库固定提交/许可筛查）。
> **许可红线（所有工单通用）**：仅允许借鉴下文列出的 **MIT** 仓库代码模式（若复用具体代码须保留版权与许可声明，美术资源一律不引入）；**严禁引入或移植** GPL v3（`micahkepe/43-monkeys`）或无许可声明仓库（`UluruMao/godot_2D_shooting_auto`、`EnriqueSampson/tower-defense-roguelike`）的任何代码。

---

## 1. 依赖分层与阻塞边理由

### 分层依赖图（最小直接阻塞边，无传递边、无平切）

```text
L0a   T1（4A 基础：四武器动作框架、两键自动瞄准、地形分层与 8 槽弹道溢出池）
L0b   T2（4B/4C 底座：四武器契约目录、对位表、ADR-0003 严格校验与存档 v1→v2 迁移）
      │
      ├─ L1a  T3（4A 进阶：统一伤害回执、屏障/状态聚合与弓/长剑/双刃特色契约）     ← Blocked by: T1, T2
      │       │
      │       └─ L2a  T4（4A 进阶：法杖 10 条专属契约、长按优先级与多机制条 HUD）   ← Blocked by: T3
      │
      └─ L1b  T5（4B 闭环：开局选四武器、同槽替换/弓冲突弹窗与单屏换武器事务）      ← Blocked by: T2
              │
L3    T6（4C 平衡：无头纯 GDScript 蒙特卡洛平衡模拟、套利对抗与数值校准）           ← Blocked by: T4, T5
      │
L4    T7（4C 验收：双端导出烟测、24 节点适配、重负载房间性能与包体门禁收口）        ← Blocked by: T6
```

### 直接阻塞边必要性与去传递边说明

| 工单 | 所属子阶段 | 直接 Blocked by | 为什么该直接依赖不可省 / 为什么不加传递边 |
| --- | --- | --- | --- |
| `T1` | 4A | 无（可立即开始） | 建立四武器动作解释层、两键自动瞄准（`cone_60`/`omni` + 实墙遮挡）、单向平台/实墙碰撞分层与 8 槽 `REJECT` 弹道溢出池；与 `T2` 文件域隔离，可并行启动 |
| `T2` | 4B / 4C | 无（可立即开始） | 建立四武器契约 JSON 目录、对位映射表、ADR-0003 严格加载校验器、字库增量校验及 `run_slot_*.json` `v1 → v2` 自动迁移；与 `T1` 并行 |
| `T3` | 4A / 4C | `T1`, `T2` | 在 `T1` 战斗底座与 `T2` 契约目录上扩展统一伤害回执（`actual_hp_loss`）、单目标机制总伤硬顶、屏障与敌人状态/抗性表，并实装弓 6 例与长剑/双刃特色契约 |
| `T4` | 4A / 4C | `T3` | 在 `T3` 的伤害回执、屏障与状态表上实装法杖全部 10 条专属契约、长按优先级、敌弹调度顺序与多机制条 HUD；因 `T3` 已阻塞于 `T1/T2`，不重复列传递边 |
| `T5` | 4B | `T2` | 在 `T2` 契约目录、对位表与 `v2` 存档结构上实装 `SaveSlotView` 开局四武器单选、同槽互斥替换、弓冲突二次确认与 `WeaponReselectView` 单屏换武器/折算点数事务；与 `T3/T4` 并行 |
| `T6` | 4C | `T4`, `T5` | 无头纯 GDScript 蒙特卡洛模拟器（`≥ 24,000` 局 + 12 对 `A→B→A` 套利对抗）与【候选】数值校准需要四武器完整机制（`T4`）与换武器折算引擎（`T5`）均就位；不重复列上游传递边 |
| `T7` | 4C | `T6` | 双端导出烟测、24 节点触屏适配、重负载房间 FPS/PSS 与双端包体硬门禁必须基于平衡校准定标后的最终完整代码验收；不重复列上游传递边 |

---

## 2. 规格故事与测试接缝覆盖对照

| 工单 | 覆盖的用户故事编号（见[阶段 4 本地规格](stage-4-weapons-and-build.spec.md)） | 绑定测试接缝 |
| --- | --- | --- |
| `T1` | 2, 3, 4, 5, 6, 7, 8 | 接缝 1（基础战斗、自动瞄准、地形与 8 槽溢出） |
| `T2` | 12, 13, 14, 16 | 接缝 2（数据/对位/字库校验）、接缝 3（`v1 → v2` 迁移） |
| `T3` | 4, 8, 14 | 接缝 1（伤害回执、屏障、状态、弓/长剑/双刃机制） |
| `T4` | 5, 7, 9, 14 | 接缝 1（法杖 10 条机制、长按优先级、多机制条 HUD） |
| `T5` | 1, 9, 10, 11, 12, 13 | 接缝 3（开局选武器、互斥/冲突弹窗、单屏换武器与防套利续跑） |
| `T6` | 14, 15 | 接缝 4（`≥ 24,000` 局无头蒙特卡洛平衡模拟与套利对抗） |
| `T7` | 16 | 接缝 5（全量测试、双端导出包体、24 节点烟测与重负载性能） |

---

## 3. 各工单详细范围与开发参考指引

### T1 `[阶段 4 T1]`（4A）四武器动作框架、两键自动瞄准、地形分层与 8 槽弹道溢出池
- **目标与边界**：
  1. `ActionState` / `DeviceInputSource` 新增 `attack_held: bool` 并区分按下沿、按住、松开沿与系统取消（菜单/失焦/切房/死亡/触点取消只清动作，绝不触发完美释放）；`TouchSettings` 在 `user://touch_settings.cfg` `[controls]` 节新增 `aim_mode`（`"cone_60"` | `"omni"`，默认 `"cone_60"`，坏值回退），扩充 `Controls` 为双端通用操作设置；
  2. 从 `Player` 抽出武器动作解释层（共享 60 Hz 物理 tick 与 `RoomCombat` 顿帧门）：保留**长剑**全量既有行为与调试参数；新增**双刃**（单按自动两段斩，两段独立 `attack_id` 与轻顿帧，仅在实际接受起跳时取消待执行第二斩，按住不自动循环）；新增**弓基础形态**（D5 冻锁身份、实墙遮挡锁线变暗不换锁、蓄力条 + `[0.72, 0.88)` 完美窗口闪金与 0 字节内存程序化 `AudioStreamWAV` 提示音 + 过载强放去穿透）；新增**法杖基础形态**（点按单发 + 长按匀速连射，无初始机制条，含点按/长按分界 tick 如 12 tick）；
  3. 房间内区分**实心墙壁/地面**与**单向可穿透平台**碰撞层（保留玩家与敌人既有站立/碰撞 mask）；实装玩家 8 槽 `REJECT` 弹道池（预热 8 槽禁止扩容），扫掠 `intersect_ray` 对实墙层与扫掠线段对敌人 `get_hurt_box()` 按最早交点裁决（普通弹撞实墙销毁，反弹弹 `velocity.bounce(normal)`），同屏 8 槽溢出按 `1 + k * (N - E) / E` 浓缩进本次发射，满 8 槽（`S = 0`）转为下一次成功发射的 1 层强化（上限 1 层）。
- **本项目必读参考代码**：
  - `scripts/actors/player.gd`、`scripts/combat/longsword_slash.gd`、`scripts/combat/combat_simulation.gd`、`scripts/combat/room_combat.gd`
  - `scripts/combat/object_pool.gd`、`scripts/combat/enemy_projectile.gd`、`scripts/rooms/room.gd`、`scenes/rooms/room_01.tscn`
  - `scripts/input/action_state.gd`、`scripts/input/device_input_source.gd`、`scripts/input/touch_controls.gd`、`scripts/input/touch_settings.gd`
  - 只读原型指针（仅参考 D5 手感与锁线/蓄力交互，严禁直接合并）：`git show origin/prototype/d5-bow:docs/prototypes/d5_bow_findings.md`
- **GitHub 与官方文档可借鉴参考（MIT / 官方）**：
  - [jsortizq/overload-protocol](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/scripts/weapons/projectile_system.gd)（**Godot 4.3 / GL Compatibility，MIT**）：参考自由列表预热弹道、单节点绘制、扫掠防穿薄墙与穿透/反弹去重，及其 [test_projectiles.gd](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/tests/test_projectiles.gd) 测试场景（注意：该项目满池直接丢弃，本工单必须自研 Q3 溢出浓缩与满池下发 1 层强化）。
  - [gdquest-demos/godot-design-patterns](https://github.com/gdquest-demos/godot-design-patterns/blob/d783a51bb7150e924754dc6078faee9aa3787f88/godot/finite_state_machine/node_version/state_machine.gd)（代码 MIT）：参考单一状态 tick 推进契约，沿用纯逻辑 FSM（不引入多余节点树）。
  - [zhtsu/DemoSurvivors](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/scenes/item/ability/fireball/fireball_projectile.gd#L32-L38)（MIT）：参考候选列表单遍平方距离最近目标扫描（本工单自研 `±60°` 点积、平距刷怪序号决胜、实墙过滤与冻锁）。
  - Godot 4.3 官方文档：[PhysicsRayQueryParameters2D](https://docs.godotengine.org/en/4.3/classes/class_physicsrayqueryparameters2d.html)、[AudioStreamWAV](https://docs.godotengine.org/en/4.3/classes/class_audiostreamwav.html)（`FORMAT_16_BITS` + `PackedByteArray.encode_s16` 3528 B / 80 ms，headless 跳过播放）。
- **验证标准**：`scripts/run_tests.ps1` 全绿（新增接缝 1 测试覆盖长剑回归、双刃二连击与跳跃取消、弓冻锁/实墙变暗/完美窗提示音事件/过载、法杖基础点按/长按、自动瞄准 `cone_60`/`omni`、穿平台撞实墙/反弹、8 槽溢出浓缩与 `8→8→7` 满池下发强化）。

---

### T2 `[阶段 4 T2]`（4B/4C）四武器契约目录、对位映射表、ADR-0003 严格校验与存档 `v1 → v2` 迁移
- **目标与边界**：
  1. 扩展 `res://data/` 契约目录与对位配置：保留 8 组通用契约（各 3 档），补齐 6 组四武器共享基础对位契约（伤害、攻速/前摇、后摇/冷却、范围/射程、暴击、攻击移速，四武器各 3 档），全量纳入特色机制契约（**弓 6 例、法杖 10 例、长剑 4–6 例、双刃 4–6 例**，固定单一稀有度 + `mechanic_id` + `params` + `enhanced` + 可选 `exclusive_group`）；兼容旧目录/旧档 `sword` → `longsword` 标准化映射；
  2. 扩展 `DataValidator` 与 `ContractDraft`（ADR-0003）：校验全局 `id` 唯一、武器归属合法、**逐武器各稀有度档池可用性**、`exclusive_group` 与 `mechanic_id` 白名单、单一稀有度机制契约的 `enhanced` 合法性、以及四武器对位映射表完整性（目标存在、归属/极性一致、无歧义槽冲突、`A→B→A` 对称校验）；
  3. 升级 `RunSaveCodec` / `SaveSchema` 至 `RUN_SLOT_SCHEMA_VERSION = 2`（`META_SAVE` 保持 `v1`），新增 `weapon_id` 字段与 `v1 → v2` 自动迁移（旧档默认补 `weapon_id = "longsword"`）；在 `RunState` 中解耦稳定领取实例 ID 与当前目录/强化档位 ID、`negative_purified` 标记；
  4. 运行 `scripts/tools/subset_ui_font.py` 与 `tests/test_ui_font_coverage.gd` 核验零缺字且 `ChillBitmap 16px` 子集增量 `< 10 KB`。
- **本项目必读参考代码**：
  - `data/contracts/vertical_slice_2.json`、`data/runtime_manifest.json`
  - `scripts/data/data_validator.gd`、`scripts/build/contract_draft.gd`、`scripts/build/run_build.gd`
  - `scripts/persistence/save_schema.gd`、`scripts/persistence/run_save_codec.gd`、`scripts/persistence/save_store.gd`、`scripts/run/run_state.gd`
  - `tests/test_ui_font_coverage.gd`、`scripts/tools/subset_ui_font.py`、`export_presets.cfg`
- **GitHub 与官方文档可借鉴参考（MIT）**：
  - [jsortizq/overload-protocol](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/scripts/weapons/weapon_spec.gd)（4.3 / MIT）：参考 `WeaponSpec.compose()` 将基础参数与装配修饰合成有效配置的纯逻辑分层，结合本项目 `RunBuild` 的同 ID 取高、异 ID 加法与封顶规则。
  - [statico/godot-roguelike-example](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/src/equipment.gd)（代码 MIT）：参考逻辑层槽位准入与数据表示模式。
- **验证标准**：`scripts/run_tests.ps1` 全绿（新增接缝 2 校验测试 + 接缝 3 `v1 → v2` 主档/备份/中间态/终局收据/高版本锁定迁移测试 + 字库零缺字且增量 `< 10 KB`）。

---

### T3 `[阶段 4 T3]`（4A/4C）统一伤害回执、屏障/状态聚合与弓/长剑/双刃特色契约
- **目标与边界**：
  1. 扩展 `RoomCombat` 伤害回执携带 `attack_id`、`source_kind`、`raw_damage`、`actual_hp_loss`、`is_lethal`、`is_crit`；落地 `RunBuild` 基础 `2.0×` 封顶 + **单目标机制总倍率硬顶**（`≤ 3.0×` 基础伤害，穿透/锁链多目标分计）；
  2. 实装 `Player` **屏障**（`take_damage()` 中先无敌/增减伤校验 → 优先扣屏障 → 剩余扣生命与锁血判定；战中无上限、进房/胜败/离场清零）与敌人按来源记录的**状态表**（`{kind, magnitude, expire_tick, permanent}`：同类减速 `max` 覆盖、石化硬控通道、敌人数据驱动异常抗性 `status_duration_scale` 默认 `1.0`）；
  3. 实装**弓 6 条特色契约**（快速射击、散雨射击、沉重射击、重复射击、天空射击、绽放射击，其中绽放回血按 `actual_hp_loss` 结算、重复射击同初击编号排 2 次后续伤害且目标先死取消）以及**长剑 4–6 条、双刃 4–6 条特色契约**的战斗逻辑与轻量绘制。
- **本项目必读参考代码**：
  - `T1` 产出的武器动作解释层与 8 槽弹道池、`T2` 产出的四武器契约目录
  - `scripts/combat/room_combat.gd`、`scripts/combat/combat_simulation.gd`、`scripts/actors/player.gd`、`scripts/actors/enemy.gd`、`scripts/build/run_build.gd`
- **GitHub 与官方文档可借鉴参考（MIT）**：
  - [OctoD/godot-gameplay-systems](https://github.com/OctoD/godot-gameplay-systems/blob/9349931cc7a5f3cb748c7f820b4073f2e31fc981/addons/godot_gameplay_systems/attributes_and_abilities/nodes/gameplay_effect.gd)（MIT）：参考效果与施放者/属性修改解耦思想（不引入插件，自研轻量 tick 状态表）。
  - [statico/godot-roguelike-example](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/src/status_effect.gd)（代码 MIT）：参考按类别、剩余周期和幅度记录状态的精简数据结构。
- **验证标准**：`scripts/run_tests.ps1` 全绿（新增接缝 1 测试覆盖 `actual_hp_loss` 防过量吸血、单目标 `≤ 3.0×` 硬顶、屏障优先承伤与战后清零、同类减速取高与恢复、弓 6 例及长剑/双刃全部特色契约）。

---

### T4 `[阶段 4 T4]`（4A/4C）法杖 10 条专属契约、长按优先级与多机制条 HUD
- **目标与边界**：
  1. 实装法杖长按优先级管线（`已就绪一次性长按替代动作 → 常规长按形态 → 基础长按连射`）与 `HealthHud` 多机制条并存渲染（允许 `overheat` + `charge` + 屏障同时存在，按当前激活机制动态显示）；
  2. 统一由房间调度敌方弹道与清弹顺序（消除 `EnemyProjectile` 自行 tick 引发的节点顺序竞态），统一房间层 `Node2D._draw()` 轻量几何绘制（像素整数对齐、仅在状态/几何变化时 `queue_redraw()`）；
  3. 实装**法杖全部 10 条专属契约**：渐快急板（过热槽与禁射冷却）、扫荡射线（实墙裁剪细光束 + 长按禁跳）、超能光束（实伤充能 + 满槽下一次长按粗光束 + 长按移速/跳高 -25%）、电动力学（3 目标实墙过滤等额锁链 + 1s `-50%` 减速 + 像素折线闪电 + 间隔 `+50%`）、沸血燎原（死亡下 tick 入队 3s 灼烧地段对象池 + `-50%` 减速/最高 DoT + 受击 `+1`）、延异视阈（`±30°` 扇区绘制 + 敌弹减速 `-50%` + 完美松手清弹 + 期间停普通法球）、统统石化（实伤充能 + 6s 仅禁移动 + 按敌人自身抗性结算 + 自身受减速时长 `+50%`）、寒流（短按实伤换屏障 + 移速 `-8%`）、冰之长枪（短按充能 + 5s 大雪球仅短按生效 + 永久 `-25%` 减速）、冰雹风暴（有盾长按 `+25%` + 无盾击倒自损 1 HP 可致死且尊重锁血）。
- **本项目必读参考代码**：
  - `T3` 产出的统一伤害回执、屏障与状态表
  - `scripts/combat/room_combat.gd`、`scripts/combat/enemy_projectile.gd`、`scripts/rooms/room.gd`、`scripts/ui/health_hud.gd`、`scripts/actors/enemy.gd`
- **GitHub 与官方文档可借鉴参考（MIT / 官方）**：
  - [gdquest-demos/godot_2d_and_3d_lasers](https://github.com/gdquest-demos/godot_2d_and_3d_lasers/blob/bba5987b154d519e83b9778b69509c7145c0ccb3/laser_2d/laser_steps/laser_2d_020_with_line.gd#L36-L49)（代码 MIT）：参考首次实墙碰撞点裁剪射线端点并使视觉与判定共用端点（本工单改用 4.3 `CanvasItem._draw()` 几何，不引入示例粒子/后处理）。
  - [zhtsu/DemoSurvivors](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/scenes/item/ability/electric_field/electric_field.gd)（MIT）：参考持续区域成员与固定周期 DoT 结算分离模式（本工单改用对象池与下一 tick 死亡生成队列）。
  - Godot 4.3 官方文档：[Custom drawing in 2D](https://docs.godotengine.org/en/4.3/tutorials/2d/custom_drawing_in_2d.html) 与 [4.3-stable GLES3 合批源码](https://github.com/godotengine/godot/blob/4.3-stable/drivers/gles3/rasterizer_canvas_gles3.cpp#L593-L640)。
- **验证标准**：`scripts/run_tests.ps1` 全绿（新增接缝 1 测试覆盖法杖 10 条全部契约、长按优先级冲突组合、延异视阈清弹与敌弹碰撞顺序、冰雹自损致死/锁血、石化 6s 与敌人异常抗性、多机制条 HUD 状态）。

---

### T5 `[阶段 4 T5]`（4B）开局选四武器、同槽互斥替换、弓冲突二次确认与 `WeaponReselectView` 单屏换武器事务
- **目标与边界**：
  1. `SaveSlotView` 建档弹窗上方输种子、下方新增四武器单选（默认 `longsword`），同种子重开沿用初始武器；
  2. 在三选一（`ContractView`）、商店（`ShopView`）与换武器折算选购池统一接入**同槽互斥替换**（UI 标「将替换 XXX」，确认后原子移除旧来源正负印记）与**弓「快速射击」↔ 完美窗口型契约冲突二次确认弹窗**；
  3. 实装四武器**对位转换与折算点数引擎**（通用保留、6 组基础对位、显式特色配对、休息强化档位继承、商店已净化负面不复活、转换后同 ID 取高覆盖不重复计点、盈余正面按 `0.8` 折算点数与层封顶向下取整、负面盈余不返还）；
  4. 升级 `WeaponReselectView` 与 `RunController` 为**单屏事务**：选「继续当前武器」直接进下一层；选新武器实时预览保留/转换/折算点数；点数 `> 0` 时同屏展开 `4–6` 条由 `run_seed + floor_index + target_weapon + "reselect"` 确定性抽取的候选（切回同目标不刷新、买不起置灰、支持多选并实时更新余额与同槽提示）；最终确认后 `RunState` 二次校验并原子提交写盘、销毁未花零头；全程严格至多 `1` 个选择界面。
- **本项目必读参考代码**：
  - `T2` 产出的四武器契约目录、对位表、持有态解耦与 `v2` 存档结构
  - `scripts/ui/save_slot_view.gd`、`scripts/ui/weapon_reselect_view.gd`、`scripts/ui/contract_view.gd`、`scripts/ui/shop_view.gd`
  - `scripts/run/run_state.gd`、`scripts/run/run_controller.gd`、`scripts/run/shop_inventory.gd`
- **GitHub 与调研参考**：
  - 本项目调研 [weapon_swap_build_carryover.md](../../research/weapon_swap_build_carryover.md) §4.1–§4.3 与 [stage4_weapons_and_build_implementation_survey.md](../../research/stage4_weapons_and_build_implementation_survey.md) §3（单屏事务、确定性候选种子与防套利边界）。
- **验证标准**：`scripts/run_tests.ps1` 全绿（新增接缝 3 端到端测试覆盖开局选四武器、同槽替换与弓冲突二次确认、休息强化/商店净化继承、单屏换武器零头作废、以及完整防套利轨迹「旧长剑 `v1` 档 → 第 1 层换弓 → 退出重启续跑核验同候选且不重复领点 → 第 2 层换回」+ 字库零缺字）。

---

### T6 `[阶段 4 T6]`（4C）无头纯 GDScript 蒙特卡洛平衡模拟、套利对抗与数值校准
- **目标与边界**：
  1. 新增 `tests/balance_runner.gd`（置于 `tests/` 天然排除出导出包），支持 `godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=500`（以及小样本快速冒烟参数）；
  2. 同源加载 `res://data/` 与 `RouteGenerator`、`ContractDraft`、`RunBuild`、对位转换与四武器有效 DPS / Boss 击杀时间代理模型，使用独立随机流避免面板预览污染后续掉落；
  3. 跑满基础矩阵（`4 武器 × 3 策略 × 换/不换 × 第 1/2 层 = 48` 单元 × `≥ 500` 局 = `≥ 24,000` 局）与 12 对 `A→B→A` 套利对抗矩阵，输出完整确定性统计报告至 `reports/balance-<run-id>/`（含 Godot 版本、基线 SHA、数据哈希、中位/P90 时长、未击杀率、分母为零/死亡样本处理，严禁剔除死亡样本）；
  4. 依据模拟数据反哺校准【候选】参数，直至三项硬断言全绿（换/不换有效 DPS 比 `0.90–1.10`、四武器 Boss 击杀时长同区间、反复换武器不套利且界面数 `≤ 1`）。
- **本项目必读参考代码**：
  - `T4` 四武器机制与伤害口径、`T5` 换武器折算引擎
  - `scripts/run/route_generator.gd`、`scripts/build/contract_draft.gd`、`scripts/build/run_build.gd`、`scripts/run/run_state.gd`、`export_presets.cfg`
- **GitHub 与官方文档可借鉴参考（MIT / 官方）**：
  - [sterium-ai/deepholm](https://github.com/sterium-ai/deepholm/blob/5fec9a79b9291b1914ba476cc143611d42c30641/game/scripts/tests/test_world_state_determinism.gd)（MIT）：参考 `SceneTree` 无头 CLI 入口、确定性种子与状态摘要校验模式（不引入高版本工程）。
  - Godot 4.3 官方文档：[Command line tutorial](https://docs.godotengine.org/en/4.3/tutorials/editor/command_line_tutorial.html)、[RandomNumberGenerator](https://docs.godotengine.org/en/4.3/classes/class_randomnumbergenerator.html)。
- **验证标准**：`tests/balance_runner.gd -- --runs-per-cell=500` 退出码 `0` 且 `reports/` 落盘完整 JSON/摘要证据；`scripts/run_tests.ps1` 全绿（含快速平衡冒烟回归）。

---

### T7 `[阶段 4 T7]`（4C）双端导出烟测、24 节点触屏适配、重负载性能与包体门禁收口
- **目标与边界**：
  1. 适配 `scripts/demo/run_flow_smoke.gd`、`scripts/smoke_windows_export.ps1` 与 `scripts/tools/run_android_24_nodes.py`（含离线单测 `scripts/tools/test_run_android_24_nodes.py`）覆盖新开局四武器选择与 Boss 后单屏换武器流程；
  2. 执行 `test_ui_font_coverage.gd` 零缺字校验与 `subset_ui_font.py` 复核，确认 `ChillBitmap 16px` 压缩增量 `< 10 KB`；
  3. 在干净检出执行全量 `scripts/run_tests.ps1`、`scripts/export_windows.ps1` + `scripts/smoke_windows_export.ps1`（Windows EXE `≤ 90 MB`）、`scripts/export_android.ps1` + `scripts/verify_android_apk.ps1`（Android 双 ABI debug APK `≤ 55 MB`，附同 SHA 三口径与基线差）；
  4. 在 MuMu 模拟器 Android 环境中运行 24 节点触屏烟测与**重负载房间采样**（同时开启 `overheat` + `charge` 双机制条、满 8 玩家弹、延异视阈敌弹减速扇区与沸血燎原灼烧区重叠），核验最低完整秒 `≥ 45 FPS`、`TOTAL PSS ≤ 250 MB`，证据落盘 `reports/<run-id>/`。
- **本项目必读参考代码**：
  - `scripts/demo/run_flow_smoke.gd`、`scripts/smoke_windows_export.ps1`、`scripts/export_windows.ps1`
  - `scripts/export_android.ps1`、`scripts/verify_android_apk.ps1`、`scripts/tools/run_android_24_nodes.py`、`scripts/tools/test_run_android_24_nodes.py`
  - `.github/workflows/ci.yml`、`.github/workflows/android-candidate.yml`
- **验证标准**：全部自动化测试、Windows/Android 双端包体门禁、24 节点触屏烟测与重负载房间 FPS/PSS 门禁全绿，证据落盘 `reports/`。
