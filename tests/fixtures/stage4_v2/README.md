# 阶段 4 旧 `v2` 存档回归夹具

这些 JSON 是阶段 4 交付时 `RunSaveCodec` 写出的完整 `run_slot` 帧（`schema_version = 2`、
`route_version = 1`、槽位 1），用于锁定阶段 5 扩池后的零迁移读取与行为。

- 基线：`91f7d64d6d563fdef333a8154d2ce36465185b6e`（阶段 5 规格合入后，局内存档仍为 `v2`）。
- 固化参数：种子 `11`、槽位 `1`、`revision = 7`、`saved_at_unix = 1767225600`、固定 timing。
  这些字段写入后不再变化，`git diff` 只反映真实语义变更；不要随契约池扩池重生成。
- 数据只引用阶段 4 已存在的契约 / 印记 ID，不包含阶段 5 新增契约。

| 文件 | 相位 | 固定内容 |
| --- | --- | --- |
| `contract_draft.json` | `contract_draft` | 持有 `attack_damage_common`；待选 `attack_damage_rare` / `sword_gait_epic` / `float_fall_common` |
| `shop.json` | `shop` | 持有 `move_speed_common`、`attack_range_common`；6 槽货架含 1 件已售契约 |
| `rest.json` | `rest` | 持有 `move_speed_common`、`invulnerability_rare`、`jump_burst_common`；可休息强化 |
| `weapon_reselect.json` | `weapon_reselect` | 持有 `longsword_heavy_slash`、`attack_damage_common`、`attack_range_common`；目标 `dual_blades` 预览 9 点、6 候选 |

回归入口是 `tests/test_run_persistence.gd` 中的 `test_stage4_v2_*` 用例：恢复后断言
存档文件字节不变（无迁移重写），并分别验证领取、商店购买、休息强化与 Boss 后重选。

同一冻结策略的 96 条专属对位行快照位于
`tests/fixtures/contract_pool/stage4_counterparts.json`，由
`tests/test_contract_pool_freeze.gd` 校验。
