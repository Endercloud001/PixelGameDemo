# 阶段 7 旧档兼容取证

**阶段 6 存档足以一对一继承已遇见集合，也足以在下一次进战更换敌群。** 建议局内沿用 v3 和路线 v1，局外用独立新版本标记怪物 ID 语义切换。16 对候选已核到正式中文名。后续 [G4 规格](../specs_and_tickets/stage-7-presentation.spec.md)第 3 节已确定目标 ID，采用局外 v3、局内 v3 和路线 v1。这里没有执行阶段 7 迁移或生成新版敌群。

基线为 `b410b16095cea1a2bdb4de429ff75b47c1573abd`。依据为 [G1 Q6、Q7 和候选表](../grilling/2026-12-17-stage7-grilling.md)、[ADR-0010 阶段 7 补充决定](../ADRs/0010-stage6-meta-progression-and-save-migration.md) 与 [ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md)。以下路径以仓库根为准，样例均为合成数据。

## Q6 逐项核对

[旧怪物章](../../data/meta/codex_entries.json) 的 16 个键及标题与 G1 完全相等。按[美术名录](../art_bible.md)第 3、4 节的名称列逐行核对，27 普通、12 精英、4 场 Boss 共 43 条，16 个候选目标各命中一次，楼层和阶位相符。表中行为该基线名录行号。L2B 的机房场景不计入 Boss，守望者按[一场遭遇](../ADRs/0011-wardens-shared-health.md)计。

| 路线 | 旧 ID | 旧标题 | 拟继承目标 | 行 |
|---|---|---|---|---|
| L1 | `chaser` | 追逐兽 | 蕨芽甲虫 | 55 |
| L1 | `plant` | 喷籽草 | 海百合 | 56 |
| L1 | `elite` | 冲撞兽 | 鳞木巨角兽 | 62 |
| L1 | `chimera_boss` | 奇美拉 | 二叠纪兽孔融合兽 | 116 |
| L2A | `fantasy_beast_moss_stalker` | 苔影兽 | 鸡蛇兽 | 70 |
| L2A | `fantasy_beast_spore_spitter` | 吐孢兽 | 弗雷斯诺夜行者 | 73 |
| L2A | `fantasy_beast_thorn_charger` | 棘角兽 | 狮鹫 | 77 |
| L2A | `fantasy_beast_boss` | 幻境兽王 | 羽蛇神 | 117 |
| L2B | `robot_scrap_crawler` | 废铁爬行机 | 园艺滚轮球机 | 85 |
| L2B | `robot_turret_drone` | 炮塔机 | 悬浮扫描无人机 | 86 |
| L2B | `robot_siege_ram` | 攻城机 | 重型防撞盾机 | 92 |
| L2B | `robot_boss` | 大型电脑 | 粗野重工中央主机 | 118 |
| L3 | `humanoid_blade_raider` | 持刃试卫 | 地精短刃斥候 | 100 |
| L3 | `humanoid_hex_caster` | 咒术师 | 提夫林提灯祭司 | 102 |
| L3 | `humanoid_templar_charger` | 圣堂冲卫 | 半兽人重盾卫士 | 106 |
| L3 | `humanoid_boss` | 终局考官 | 守望者 | 119 |

[CodexCatalog.validate](../../scripts/meta/codex_catalog.gd) 仍从现有敌种、波次配置和 `robot_boss` 推导旧键集。美术资源键不能证明新图鉴 ID。实施时按 G4 的对应表把名称绑定到新版图鉴键，检查源集合相等、目标在 43 键内且去重后恰为 16，再核对实际出场登记。仅替换目录会使改名的旧记录从可见计数消失。

### 局外 v2 样例

[MetaSaveStore](../../scripts/persistence/meta_save_store.gd) 在 `meta_save.json` 中保存三栏共享的 `payload.encountered.enemies`，按字符串严格升序去重。没有首次遇见时间、来源栏位、次数或击杀证明。v1 补空集合，既往收集无法从路线反推。以下数字由 `record_encounters`、新建存储对象回读及 `CodexCatalog.progress/card` 得出，末列仅为 G1 预期。

| 样例文件名（省略 .json） | 阶段 6 实测 | 可读完整手记 | 阶段 7 应验 |
|---|---|---|---|
| `empty` | 0/16 | 0 | 0/43 |
| `partial` | 4/16 | 0 | 4/43 |
| `partial22` | 4/16 | 16 | 4/43，完整浏览 43 条 |
| `full22` | 16/16 | 16 | 16/43，另 27 条未遇见 |

部分集合为 `chaser`、`fantasy_beast_boss`、`robot_boss`、`humanoid_boss`。三个栏位各入账 10 M，依次购买 1、2、3、4、5、17、18、19、22 后余 11 M，购买前后三章集合相同。重复登记不增加修订号。`full22_backup` 与主档字节相同，破坏合成主档后从备份读回 16 条，再登记仍为 16。跨栏实际出场去重另见 [test_codex.gd](../../tests/test_codex.gd)。

`unknown` 的 `plant` 与 `synthetic_unknown` 均通过 v2 存储校验，目录只计 1 条。建议新版保留未知原值并隔离计数，避免巧合撞上新键。仅按已知旧键转换，按目标集合去重并排序。升级时原样保存契约章、事件章、余额、购买、收藏偏好和三栏结算 ID。节点 22 只改变浏览权。

## Q7 检查点和下一次进战

[RunSaveCodec.encode/decode](../../scripts/persistence/run_save_codec.gd) 写入物理栏、`run_id`、路线版本、24 项完整路线、恢复相位、待选契约、致死选项 ID、三项计时和 [RunState.snapshot](../../scripts/run/run_state.gd)。[RunController.resume_run](../../scripts/run/run_controller.gd) 恢复原相位。下表每份局内档都在物理索引 1 生成，重建控制器两次，比较整份状态快照、路线、计时和磁盘信封。坐标从 0 起算。

| 样例 | 阶段 6 已实测 | 下一版本应保持 |
|---|---|---|
| `opening`、`later_purchase` | 种子 11，莉娜持弓，开局已有 1、13，随后局外买 2。局外为 [1,2,13]，局内 `stage6` 玩法节点仍为 [1] | 独立保留角色、皮肤、初始和当前武器。续跑不从局外重算 |
| `draft` | (0,0) 已胜，`contract_draft` 有三份完整候选，首项 `bow_attack_recovery_rare` | 候选顺序、怜悯、待领状态不变，领取一次才推进 |
| `shelf` | (0,3) `shop`，六槽含三契约、两补给和一赐福 | 比对物品、价格、售出、刷新及净化状态，不重生成货架 |
| `choice`、`result` | 种子 10，(0,3) `night_watch`。选择前仅有事件 ID，选第 0 项后生命 14→8，货币 123→126，回执记支出 4、收入 7，回读拒绝再次提交 | 原选择页或结果页重开，原顺序和结果有效，不重复扣付 |
| `reselect0`、`reselect1` | (0,7)、(1,7) 均停在 `weapon_reselect`，已通过 1、2 层 | 不补打、不补发，确认后进下一层 |
| `fantasy` | 种子 2，(0,7) 已确认重选，回读后进入 (1,0) 生成 `fantasy_beast_spore_spitter` | 取原 `fantasy_beast` 路线装配 L2A。种子 11 的 `robot` 路线走 L2B |
| `door`、`interrupted`、`after_spawn` | 种子 11，(2,6) 为已结算事件，生命 30、货币 295、正负印记各 9。进入 (2,7) 生成 `humanoid_boss`，局外已登记，战中暂停后的局内档与门前档逐字节相同 | 旧档回到 (2,6) 地图，下一次进房才挑战守望者。已登记旧 Boss 可继承一次，三实体出场不叠加 |

### 保存边界与缺口

- [路线校验](../../scripts/persistence/run_save_codec.gd) 的 `_valid_route` 用种子重新生成并逐项比对坐标、类型、变体。实测把 `fantasy` 的单个变体换成 `robot` 返回 `route`，强设 `battle_in_progress=true` 返回 `resume_phase`。须保留[路线 v1 生成规则](../../scripts/run/route_generator.gd)，即便旧档已存完整路线。
- [进战入口](../../scripts/run/run_controller.gd) 的 `_enter_battle` 读取种子、楼层、节点、类型及变体。首层走单独逻辑，L2B Boss 走 `configure_robot_boss`，其余由波次配置装配。`_on_wave_spawned` 以配置 ID 或种类登记，机器人 Boss 另补一条。新群组需覆盖这些分支并区分遭遇与实体。局内无波次名单、敌方血量、弹体、玩家战中位置或尚未提交的战斗用时，不能还原战中现场。
- [开局范围](../../scripts/run/run_content.gd) 只存 `content_mode` 和 `unlocked_gameplay_nodes`，没有冻结的完整目录。保留 `stage6` 与 `stage5_compat` 两套解释，旧池仍按 134 契约、21 事件及原适用层处理。候选和货架有实体数据，读档仍校验合法性及槽数。事件通过 `EventCatalog.find` 查当前定义，未持久化选项列表和未选择结果，需冻结原 ID、选项顺序、权重和结算规则。致死确认另存索引与 `lethal_choice_id`。
- 安定点已抽卡保存在 `rest_contracts` 和 `rest_draft_used`。小游戏确认前没有可恢复的局面，回到事件选择。未确认换武器预览按原快照重算。终局 `terminal_receipt` 交给[结算协调器](../../scripts/persistence/settlement_coordinator.gd)按栏位和局 ID 防重、镜像后清栏，不参与换敌。安定点、致死确认、旧版兼容、已售货架与终局路径另由[现有持久化套件](../../tests/test_run_persistence.gd)覆盖。

## G4 建议与后续验收

1. 建议局外 v2→v3，沿用 [SaveSchema](../../scripts/persistence/save_schema.gd) 的逐版校验及 [SaveStore](../../scripts/persistence/save_store.gd) 的原子写入。独立版本能区分旧键与新键，旧程序遇到新版主档或备份也会锁定。验证 v1→v2→新版、纯旧档、已升级档、重复遇见、备份回退、未知键、重复或乱序非法数组。主备按有效世代选择，禁止把两代集合相加。双坏只读，失败不清零。
2. 局内新增敌群无需新增持久化字段。用三个物理栏分别回放战前、战后待领和事件结果档，另改局外购买，核对快照与原路线不动。覆盖 L1、L2A、L2B、L3 普通、精英、Boss 和战中中断。要求已结算战斗不重打，待选项不重抽，下次进战使用新版，守望者仅登记一条。再核对阶段 5 兼容池和终局入账一次。
3. 正式目录落地后逐个单 ID 测 16 对，加空、部分、全量、节点 22 前后及新旧键相撞样例。确认 16/43 后重复遇见对应敌人仍为 16，首次遇见未继承者才到 17。现阶段没有新版文件、迁移器或守望者实战结果可供验收。

## 复跑与原始证据

证据根为 `reports/stage7-g3-saves/`，随工作区留存，Git 忽略。`start.txt` 记录基线。`replay.ps1` 用 `git archive` 取指定提交，在 `copy/` 中改用独立项目名，临时目录及应用数据指向 `sandbox/`，控制器显式注入合成存档根。两份原套件复制到隔离副本，`probe.gd` 复用其辅助函数。未读取本机游戏档，未修改正式项目、测试或实现迁移。

在仓库根用独立 PowerShell 7 进程运行下列命令。复跑会更新本地样例和日志，局 ID、时间戳、计时及文件哈希随运行变化。

```powershell
& "$PSHOME/pwsh.exe" -NoProfile -File reports/stage7-g3-saves/replay.ps1 -Godot E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe
python -B reports/stage7-g3-saves/audit.py
```

- 最终在副本运行 `scripts/run_tests.ps1 -Godot E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe -Suite res://tests/g3`。Godot `4.3.stable.official.77dcf97d8`，导入、测试、入口退出码均为 0。图鉴 7、持久化 34、取证 6，共 47 例，失败、错误、跳过、孤儿节点均为 0。日志 `run.log`，清单与 JUnit 分别在 `copy/reports/test-20261217T094605-a1174614c84244fea5a923b7b9c860e7/` 下的 `test_manifest.json` 和 `report_1/results.xml`。
- 首次字体导入失败，测试退出 100，见 `font-failure.log`。复跑使用已核对源字体和产物 MD5 的本地导入缓存。最终进程退出时仍报 ObjectDB 泄漏和 1 个资源未释放，单跑 6 例也有相同诊断（`probe.log`）。未定位来源。局部套件、`worktree_clean=false`，仅作兼容调研证据。
- `samples/` 留存 18 份 JSON。`audit.py` 退出 0，核对旧键、名称、名录行、样例断言及两组字节相等，`audit.json` 列出对应行号和 SHA-256。脚本只比对集合与文件，没有把旧档写成新版。
