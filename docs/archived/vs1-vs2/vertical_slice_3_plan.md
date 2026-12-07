# 垂直切片 3 实施计划：首层打通与构筑取舍

> 历史草案说明（2026-12-07）：本文为未授权的切片 3 草稿，其「先打通三层占位，再回填首层」路径调整已被[开发路线图（草案）](game_development_roadmap.md)与[阶段 1 规格](../specs_and_tickets/stage-1-placeholder-run.spec.md)取代；阶段 1（`#33–#38`）已通过 [PR #39](https://github.com/Endercloud001/PixelGameDemo/pull/39) 合入 `main`（`e86c739`），本文中的首层商店/休息/事件/Boss 真实玩法留待阶段 2 独立审定与设计。

**下一步把第 1 层的 8 个节点全部接通。** 玩家带着前两场留下的伤和印记走进商店，可以花钱移除拖慢自己的负面印记，随后在休息处选择回血或升级，最后用这套构筑挑战首层 Boss。

> 基线为 `main` 的 `f3beb45`。沿用 Godot 4.3.stable、GDScript、Compatibility、320×180 整数缩放，以及 Windows 键鼠和 Android 横屏触控。本文中的新增数值为切片试玩初值。

## 切片 2 核对

旧计划 20 项均已勾选。地图、两场普通战斗、三选一、局内印记和试玩结算均已落地，历史验收记录覆盖双端流程。逐项按原文验收仍有偏差，进入商店前先补上会直接影响首层流程的状态与构筑逻辑。[切片 2 计划](vertical_slice_2_plan.md) · [双端实测](https://github.com/Endercloud001/PixelGameDemo/pull/29) · [人工确认记录](https://github.com/Endercloud001/PixelGameDemo/pull/31)

| 原计划 | 核对结果 |
| --- | --- |
| 任务 1 | 已实现。固定种子生成三层共 24 节点，事件位置和第 2 层两种变体均有测试。[路线测试](../../tests/test_route_generator.gd) |
| 任务 2A | 快照与常规奖励流程已实现。`RunState.advance_to` 仍允许同层跳点，且可在战斗或领奖未完时推进。`report_battle_result(true)` 未要求有进行中的战斗，领取后重复上报可重新开启领奖。真实界面限制住了常规输入，但新增节点也需要状态层拒绝这些操作。 [局内状态](../../scripts/run/run_state.gd) |
| 任务 2B | 目录实际有 18 条、每档 6 条。校验器接受每档 3 条。固定种子测试只跑 40 轮，末尾断言为「发生过稀有重置或到过上限」，原计划要求跑 200 轮，分别验证稀有、重置和全程上限。 [目录](../../data/contracts/vertical_slice_2.json) · [抽取测试](../../tests/test_contract_draft.gd) |
| 任务 2C | 同 ID 取高、异 ID 加法、0–2 倍钳制和两次报价重现均有测试。卡面只展示候选印记，选择同 ID 的较低值时缺少「数值不变」提示。 [构筑测试](../../tests/test_run_build.gd) · [契约界面](../../scripts/ui/contract_view.gd) · [流程测试](../../tests/test_run_flow.gd) |
| 任务 3A–3C | 真实入口完成双战斗、生命传递、触点隔离和结算。玩家可复用预设种子，却无法在界面输入新种子。若第二场之后恰好是可进入的占位事件，须再走该事件才结算，和原交付描述的「第二次选择后显示结果」有出入。切片 3 直接把结束条件改为首层 Boss 胜利。 [节点模式测试](../../tests/test_room_node_mode.gd) · [入口控制器](../../scripts/run/run_controller.gd) |
| 任务 4A–4C | 原始候选 `b9e92ff` 留有 Windows 与 Android 试玩记录。Android 约 2 秒滚动采样中战斗均值 60.6 FPS、最低窗口 60.1 FPS、最长帧间隔 33 ms，PSS 206,233 KB。后续人工确认了契约体感、占位提示与新字体。该短窗记录无法证明完整战斗全程的最低完整秒，也未覆盖高频命中特效压力。切片 3 用同一候选在双端重跑，并将采样扩到完整战斗。 [Android 采样](https://github.com/Endercloud001/PixelGameDemo/pull/29#issuecomment-7459749897) · [Windows 键鼠](https://github.com/Endercloud001/PixelGameDemo/pull/29#issuecomment-7459975819) · [当前基线 CI](https://github.com/Endercloud001/PixelGameDemo/actions/runs/47681389980) |

本次复核中，`f3beb45` 的 34 个测试套件共 294 项全过，测试脚本退出码为 0。Godot 退出日志报告 `ObjectDB` 有泄漏实例及 1 个仍在使用的资源。当前 Windows 导出烟测通过，EXE 为 84,464,848 字节。另校验了历史 `b9e92ff` 的 53,846,134 字节 APK，双 ABI、签名和默认场景均通过，真机数据采用历史采样。[Android 历史构建](https://github.com/Endercloud001/PixelGameDemo/pull/29#issuecomment-7455938421)

## 可玩范围

- 地图仍显示 3 层 × 8 节点。第 1 层按种子逐个进入普通战斗、普通战斗、商店、精英、休息处和 Boss，原位插入两个不相邻事件。第 2、3 层显示「仅占位」。同种子、同选择顺序应重现事件排布、契约报价、货架与刷新结果。[基础构想第 7、9、10 节](basic_idea.md)
- 普通战斗沿用已有场景和长剑，每场胜利发 12 局内货币并开一次三选一。精英发 28 并开一次三选一。Boss 发 20 后直接结算。开局余额为 99，败北无奖励。本轮的货币只在局内流通。[基础构想第 7 节](basic_idea.md) · [经济系统方案第 1–3 节](../research/economy_system_plan.md)
- 商店首批两件强化定价 60 与 65。没做事件交易时，两场普通战斗后持有 123，差 2 枚才能买空货架。另可花 25 指定移除一项负面印记，或花 15 刷新两件强化一次。休息处的恢复与升级二选一，免费离开只在两项都不可用时开放。[基础构想第 7、9 节](basic_idea.md)
- 战斗沿用现有房间、对象池、分级顿帧和触屏动作。精英增加一次能看见的停顿冲撞，Boss 用「预警 → 冲撞 → 暴露」形成可反击的节奏。成品 60–90 秒战斗平衡、正式美术音频、多武器与 Boss 后换武器、局外货币与科技树、存档文件、小游戏和第 2、3 层玩法留待后续切片。[基础构想第 4–10 节](basic_idea.md)

## 文件与职责

| 文件 | 职责 |
| --- | --- |
| `scripts/run/run_state.gd` | 持有/校验节点进度、当前阶段、生命、货币、印记与奖励。提交时按当前节点和选项 ID 拒绝过期或重复请求。 |
| `scripts/run/run_controller.gd`、`scripts/ui/route_view.gd`、`scenes/ui/route_view.tscn` | 默认入口仍加载地图。界面提交种子和节点选择，控制器挂载对应内容、隔离触点并展示胜负。 |
| `scripts/build/contract_draft.gd`、`scripts/build/run_build.gd`、`scripts/ui/contract_view.gd` | 复用独立报价序列、合并与生效规则，展示契约、净化和升级带来的实值变化。 |
| `data/run/shop.json`、`data/run/events.json`、`scripts/run/floor_one_content.gd` | 用稳定 ID 描述原型货架与事件，校验价格、奖励封顶和印记引用；生成只读选项，由 `RunState` 提交结果。 |
| `scenes/ui/node_choice_view.tscn`、`scripts/ui/node_choice_view.gd` | 商店、休息处、事件共用选项界面，显示生命、余额、收益、代价、不可用原因，发出选项 ID。 |
| `scripts/rooms/room.gd`、`scripts/actors/enemy.gd` | 在实例挂载前配置节点战斗，复用现有敌人和战斗判定。训练房独立启动时仍使用既有重生和调参流程。 |

## 实施顺序与验收

任务 1 先锁定一次提交的语义。任务 2 与任务 3 的内容分别验证，再在 `run.tscn` 汇合。任务 4 用汇合后的同一提交出双端候选。

### 1. 收紧节点与奖励提交，补齐种子入口

- [ ] 更新 `tests/test_run_state.gd`。从未开局只可进 `(0, 0)`，同层只可进下一节点，前一节点未结算时禁止推进。只有已结算的本层第 8 节点可接下一层第 1 节点，超界或跨层跳点会被拒绝。测试未开战报胜、领奖后补报胜、结算后旧节点重复提交，逐次对比未改变的快照。
- [ ] 在 `RunState` 以当前节点和阶段核验战斗、待领奖、已完成、失败。节点完成时只更新一次。固定路线仍由 `RouteGenerator` 提供，`RouteView` 用相同的下一节点规则画高亮。成功完成首层 Boss 后明确进入胜利结算，禁用第 2 层节点入口。
- [ ] 地图开局区域允许输入 `0–2147483647` 的十进制种子，默认保留 `1`。胜败结算可沿用当前种子重开或回到种子输入。空值、非整数与越界显示错误并保留现局。`test_route_view.gd` 与 `test_run_flow.gd` 覆盖有效改种子、非法输入、同种子重开和菜单触点在进房后释放前不触发攻击。
- [ ] 更新 `tests/test_contract_draft.gd` 与 `tests/test_contract_view.gd`。每档至少 6 个定义为载入门槛，5 条要拒绝。固定种子连续抽 200 轮，每轮断言偏移 ≤ `2000`，累计至少出现一次稀有并逐次验证归 `-500`。卡面以合并前后的印记值标出较低或相同值「数值不变」，正负印记分别比较。

### 2. 接通商店、休息处与两个事件

- [ ] 先在 `tests/test_floor_one_content.gd` 覆盖 JSON 检验。拒绝重复 ID、无效契约引用、非整数或非正的付费价格、超出 40 的单事件货币奖励和缺少免费离开选项的事件。商店从 6 份罕见契约的正面印记各建一个强化条目，以种子和节点坐标抽两种，首轮 60/65。刷新复抽两种并排除当前在售及本访问已买 ID，刷新与首轮使用独立于契约的随机序列。
- [ ] 接入 `RunState` 的余额和节点交易。商店购入时写入对应正面印记，显示提升数值，旧值更高或相同时禁买。每个商品每次访问最多买一次；刷新扣 15 并限一次；净化扣 25 并限一次。净化用目录的 `negative_mark` 成员识别负面，清除所选 ID 在领取历史中的所有实例，避免旧的低幅度负面重新浮现。同 ID 之外的印记继续生效，下落重力的负数正面印记仍可升级。
- [ ] 休息处可恢复最大生命的 30%，向上取整，以当前局上限截断，默认 3 点满血时一次回 1 点。升级选一项已持有的正面印记，按同 ID 的幅度升到目录中下一档更高值，保留原负面印记。满血禁用恢复，最高档或无有效目标禁用升级，提交一个有效选项后结束节点。
- [ ] 两个事件按首层出现顺序各使用一次。倒挂钱罐用 1 点生命换 20，剩 1 点生命时禁用；绷带摊用 20 换 1 点生命，满血或钱不够时禁用；两处均可免费离开。补 `tests/test_run_state.gd` 与 `tests/test_node_choice_view.gd`，确认钱不够、无目标、双击和旧面板提交均不改账，且结算后显示实际余额与生命。

### 3. 接通精英、Boss 与结算

- [ ] `tests/test_room_node_mode.gd` 先覆盖按节点配置敌人、同帧胜负仍只发一个结果、最终敌人淡出后才开契约或结算，以及退出后训练房保持原有补刷。普通敌人沿用现值，精英先用 5 点生命，冲撞开始前预警 24 个物理 tick，冲撞最长 18 tick 或遇墙结束，每次最多命中一次、扣 1 点生命，之后停顿 24 tick 再追击。
- [ ] Boss 用首层植物与甲虫特征做可辨识占位，先用 9 点生命。进入攻击范围后锁定方向，地面标记预警 36 tick，冲撞最长 24 tick 或遇墙停止，之后暴露 48 tick，半血及以下的下一次预警缩为 24 tick。冲撞期间接触最多扣 1 点玩家生命，Boss 只在暴露窗口受击。用现有跳跃可避开冲撞，再用长剑反击。测试用固定 tick 核对各阶段双方的判定、墙边停止、死亡立即禁用攻击和失败无奖励。
- [ ] 更新 `tests/test_run_flow.gd`。从真实 `run.tscn` 至少用种子 `1` 与 `11` 走遍首层，记录两种路线顺序。至少一条用脚本移动和长剑打完普通、精英和 Boss。覆盖商店净化或购入、休息处升级或回血、两个事件各结算一次，以及下一场玩家实际读到的印记和生命。重复同种子同选择，逐次比对报价、货架、刷新与最终快照。胜利结算显示种子、剩余生命、货币与合并后的印记，败北可同种子重开且余额回到 99。

### 4. 导出、双端试玩与签收

- [ ] 按 [README](../../README.md#运行) 安装 Godot 4.3.stable 与模板。逐任务运行 `powershell -ExecutionPolicy Bypass -File scripts/run_tests.ps1`，保留退出码 `0` 和非空 JUnit。新增 JSON、界面和 Boss 资源进入 Windows 玩法烟测与 Android APK 校验。将 `data/run` 加入 `scripts/tools/subset_ui_font.py` 的扫描目录，重生成字体并实看最长的选项文本、价格和负号。
- [ ] 对同一提交执行以下命令并保存 Windows `BUILD_INFO.txt`、Android 导出日志和两份 SHA-256。Godot 不在 PATH 时按 README 为各脚本传 `-Godot`。记录原始、下载、安装后三个体积口径。原始门禁为 Windows 单 EXE ≤ 90 MB、Android 双 ABI debug APK ≤ 55 MB。下载产品目标按 [ADR-0002](../ADRs/0002-package-size-metrics.md) 记录，未产对应交付物的口径标为未测。

  ```powershell
  powershell -ExecutionPolicy Bypass -File scripts/smoke_windows_export.ps1
  powershell -ExecutionPolicy Bypass -File scripts/export_windows.ps1
  powershell -ExecutionPolicy Bypass -File scripts/export_android.ps1
  Get-FileHash -Algorithm SHA256 build/windows/PixelGameDemo.exe,build/android/PixelGameDemo-debug.apk
  ```

- [ ] 在 Windows 键鼠与 Android 真机上输入同一个种子并各走完整首层。复跑一次，首轮选择「净化＋升级」，复跑选择「保留负面＋回血」，固定其余选择，记录进 Boss 前的实际移速或起跳参数与生命。核对触屏选项、返回地图和入场时无误触、无漏按，在 320×180 下读清印记、余额、代价与预警。
- [ ] Android 用小米 `22041211AC` 对照历史基线，并把设备、刷新率、各场景采样区间和候选 SHA 写入验收记录。连续保留精英与 Boss 整场的帧呈现时间戳，统计每个完整秒、最长帧间隔与长帧次数；分别采地图切房、契约和高频命中。稳态目标 60 FPS，战斗完整秒 ≥ 45 帧，TOTAL PSS ≤ 250 MB。若仅取得滚动短窗，记录所覆盖区间并将全场门禁留为未验证。[切片 1 验收规格](../specs_and_tickets/vertical-slice-1.spec.md) · [切片 2 采集记录](https://github.com/Endercloud001/PixelGameDemo/pull/29#issuecomment-7459749897)

首层签收后，下一项做节点结束自动存档。恢复测试用「商店已刷新且已净化 → 退出 → 续跑」，同时核对货架、已扣余额、选择过的印记和怜悯偏移，避免继续游戏时凭空多出一次刷新或一份奖励。[基础构想第 1、7、9 节](basic_idea.md)
