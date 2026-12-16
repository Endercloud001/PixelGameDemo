# 阶段 6 最低验证与 #88 复查（#133）

按 [ADR-0010 决策四](../ADRs/0010-stage6-meta-progression-and-save-migration.md) 复查，两池共 8 局走完 192 个节点，24 组往返均未出现折算增值、重复领印记或重复结算。旧版 `balance_runner.gd` 的 0.90–1.10 比值、Boss 秒数与代理 DPS 排名仅供诊断，本次没有重跑旧版 500 样本模拟，也不据此判定强度趋同。

## 固定输入与测量结果

生产基线 `9a3628fa2e7ef7b59c3047da0ecc1f8af434f337`，Godot `4.3.stable.official.77dcf97d8`。测试入口为 [test_stage6_minimum_verification.gd](../../tests/test_stage6_minimum_verification.gd)。用 `scripts/run_tests.ps1` 加 `-Suite res://tests/test_stage6_minimum_verification.gd` 可局部复现，候选身份以干净全量清单的 `commit_sha` 为准。

| 实测项目 | 初始池（0 节点） | 全解锁池（25 节点） |
| --- | ---: | ---: |
| 开局玩法节点数（排除角色与收藏） | 0 | 18 |
| 每武器实际抽到的不同契约 | 32/32 | 80/80 |
| 合并去重后逐条领取并验证生效 | 92/92 | 176/176 |
| 其中阶段 6 新增契约 | 0 | 42 |
| 三层加权抽取的事件并集 | 13/13 | 31/31 |
| 24 节点完成局数（中断） | 4/4（0） | 4/4（0） |
| 每局入账 / 重放同一收据新增 | 12 M / 0 M | 12 M / 0 M |
| 有序往返通过 / 实际选购次数 | 12/12 组，11 次 | 12/12 组，11 次 |

- **完整流程**。长剑、双刃、弓、法杖各以种子 11 开局。逐节点调用 RunState，战斗注入胜利结果，按生产种子 `hash("%d:%d" % [seed, reward_index])` 抽三选一并领首张，非战斗节点免费离开，两次保留武器。每局检查 6 个事件、逐节点生命和古币、事件收入上限、有限倍率与重复操作拒绝，终局经 RunSaveCodec 和 SettlementCoordinator 两次提交同一收据。这里测流程可达性，未采样玩家死亡率。另跑 `run_flow_smoke.tscn` 得到 24 节点、剩余生命 33、古币 117、结算 12 M，重开恢复 30 生命与 99 古币。
- **目录与生效**。各武器以种子 11、偏移 0 连续抽取，最多 4096 轮。按池去重后分别领入空构筑，验证倍率或机制参数与重复领取拒绝。事件逐层用 0–2047 的种子抽至覆盖该层全部可用项，目录加载同时执行可达余量校验。抽取覆盖不代表遍历所有事件选项组合。
- **反套利**。每池以四武器分别为 A，另外三把逐一为 B，固定种子 11。第一层定向领取 A 的两份初始特色机制，第二层不再领新印记。两次 Boss 后均在同一视图选择、返回、重选、解码续跑回第一步，再尝试选购首份可买且不需冲突确认的候选。按普通 4、稀有 8、史诗 12 计价，核对未转入价值的 80% 向下取整及 16/24 点逐层上限。重复 ID、超支和二次提交均拒绝，确认前快照不变，确认后直接回地图。每次核对正负印记数、生命、古币与实际购入价值，回到 A 后总价不超过出发值。该结论限于此固定构筑和选购策略。
- **伤害边界**。六项基础属性叠加 80% 和 90% 后，基值 10 均封顶为 20。全量回归中，`test_combat_marks.gd` 覆盖六种新增通用效果的实际命中和受击，`test_stage6_weapon_contracts.gd` 逐条覆盖新增 24 种武器机制。统一 3× 硬顶由 `test_stage5_melee_contracts.gd` 和 `test_stage5_ranged_contracts.gd` 的超三倍用例复核，近战原始伤害 44、实际损失 10，弓伤害 36、目标剩余 64。
- **字库**。`python -B scripts/tools/subset_ui_font.py --check` 覆盖 3886 个必需字符，缺字 0。扫描含 176 契约、31 事件、25 节点、143 张图鉴短卡（96 契约系列、16 怪物、31 事件）及脚本与场景文案。现有 968076 字节的子集已满足要求，未重写字体。

## 输入文件 SHA-256

按工作树原始字节计算，路径相对仓库根目录。

```text
77757e7f993ce9fd5507eac5a8cb46b1f72c926540d077166bc314b55793b19d  data/contracts/vertical_slice_2.json
f4ea33622a96e56de274d4476b198ffe65d94db948e18ff9175fc2319bb33bb7  data/contracts/weapon_carryover.json
ed9bba57a79abc2b06ff9c2d1fc89f9e987acde6958474ef49c43b07695c5554  data/contracts/weapon_counterparts.json
f370ca248742610c710625768c7e0b23f2a869349745d94d43ae4400587fd936  data/economy/economy_rules.json
3cd5319c5413ddfb5c523eb9bd8d1fa5e0b749f25aeabae5b4182252c8aac184  data/economy/events.json
17d8f1c96be3a5649f1a25c007360e1a4ff1a06a4cdd16e911b8946987303261  data/economy/shop_items.json
054aa4da8f11746ad9f929dcdcdf1ef34e0c6783db9eacb28ee2daaff7605620  data/economy/shop_rules.json
252a0fc1700c0648d730be010095151cdacf1c7416443472e744e30d9b10b7a9  data/meta/codex_entries.json
ea48766483dff1949283db36be9a00155a2cebeb32790d739bf4e090ffad5dd3  data/meta/tech_tree.json
c9616b8aee8c888a53490f9545398850d1d50e61b84c174a9e33b7b8961aa621  data/enemies/status_resistance.json
ff51794b1f55f802d498977b05660c16c06111e37badb14d5529def41a43e35c  assets/fonts/chill-bitmap-16px-ui.ttf
```
