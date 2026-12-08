# 阶段 3：持久化与多栏位续跑（Stage 3 Persistence）

> **状态**：G4/G5 已获用户确认并发布 Issues `#62–#66`（2026-12-08，基线 `main@a5ff6e3`），随文档 PR 合入 `main` 后启动 G6 实施。
> **来源**：[开发路线图](../plans/game_development_roadmap.md)（§3.2、§5、§6.2、§6.5、§11）、[阶段 3 访谈记录](../grilling/2026-12-08-stage3-grilling.md)（Q1–Q13）、[术语表](../../GLOSSARY.md#持久化)、[ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md)、[ADR-0003](../ADRs/0003-json-data-and-validation.md)、[ADR-0002](../ADRs/0002-package-size-metrics.md)、[首轮持久化与 Android 生命周期调研](../research/persistence_and_android_lifecycle_survey.md)、[阶段 3 二次可行性调研](../research/stage3_feasibility_review.md)。
> **范围一句话**：在 Windows 与 Android 8+ 上落地 3 栏位独立局内自动存档与断点续跑、独立局外货币 `M` 持久化（按物理栏位幂等防重）、简要主界面与 3 栏位选择层、带 `.bak` 校验的原子写入及损坏/高版本安全回退，并完成双端导出与杀后台恢复验收。

---

## Problem Statement

阶段 1 与阶段 2 已跑通三层 24 节点完整玩法闭环，但游戏尚无任何局内或局外进度落盘能力，无法支持 30–40 分钟单局在手机或桌面端的跨会话续跑，也无法沉淀跨局局外货币 `M`：

1. **进程退出或 Android 杀后台即进度归零。** [run_controller.gd](../../scripts/run/run_controller.gd) 启动即调用 `start_run(start_seed)`，尽管 [run_state.gd](../../scripts/run/run_state.gd) 已有内存 `snapshot()` / `from_snapshot()`，但既未落盘也缺少 `_offered`、整局计时器、恢复阶段与唯一 `run_id`。
2. **缺少防截断写盘与平台安全回退。** Godot 4.3 Windows 驱动的 `DirAccess.rename_absolute()` 在覆盖已有目标时会先删除目标再 `_wrename()`，直接覆盖或朴素轮转均存在主档丢失窗口；Android 切后台（`onPause()` → LMK）前无可靠写盘保证，必须以节点与关键交互即时落盘为锚、暂停通知仅作去重补写。
3. **局外货币 `M` 仅停留在结算页只读预览。** 尚无跨局持久化档案，且在 3 栏位并行存在时，若仅用单一 `last_settled_run_id` 或不镜像局外 `.bak`，会出现跨栏位覆盖导致重复入账或局外回退丢账。
4. **缺少面向多栏位续跑的启动入口。** 当前进入 `run.tscn` 直接落到地图页，玩家无法查看累计 `M`、在 3 个存档栏位间选择「读档 / 放弃 / 开启新局」，也无法对高版本或损坏存档获得明确反馈。
5. **现有验收链假定直接进入地图页。** [test_run_flow.gd](../../tests/test_run_flow.gd)、[run_flow_smoke.gd](../../scripts/demo/run_flow_smoke.gd) 与 [run_android_24_nodes.py](../../scripts/tools/run_android_24_nodes.py) 均依赖旧启动入口，且 Android 双 ABI debug APK 距 55 MB 硬门禁仅余约 586 KB，需要确保新文案零缺字且不触碰包体红线。

---

## Solution

在不提前实装阶段 6 科技树购买界面、不改动既有 `user://touch_settings.cfg` 与 `user://feel_parameters.json` 分区、不引入第三方原生插件的前提下，以纯 GDScript 交付**阶段 3（持久化）**完整系统：

- **四分区解耦存储（ADR-0004）**：3 个独立物理栏位 `user://run_slot_0.json`..`2.json` 存放局内存档，`user://meta_save.json` 存放局外 `M` 余额与按物理栏位记录的防重标识 `settled_run_ids_by_slot`（遵守 ADR-0003 不预留阶段 6 科技树字段）；`user://touch_settings.cfg` 与 `user://feel_parameters.json` 保持完全独立。
- **双端安全原子写入与四态读盘**：统一采用「写同目录 `.tmp` 并全量字节与载荷校验 → 若主档有效则拷贝其已验证字节到 `.bak.tmp` 校验并替换 `.bak` → 重命名 `.tmp` 替换主档」协议；读盘明确区分「不存在 / 有效（含 `.bak` 回退） / 高版本锁定 / 确认损坏 / I/O 访问失败」。高版本存档保留并锁定提示升级；局内存档双份损坏时提示后清栏；局外存档双份损坏时进入只读兜底态（保留 `.corrupt.<timestamp>`、允许游玩局内档、暂存终局收据、禁止静默归零，仅在玩家明确确认重置后初始化）。
- **Q1=B 自动写盘与反 SL 续跑**：在开局选种、节点结算回地图、战后抽定 `_offered`、进店与店内每次操作、休息处（含 `BENEDICTION_REST_ANY` 驻留）、事件（抽定、致死二次确认与取消、结算结果页及关闭结果页）、Boss 后重选武器以及非战斗态 `NOTIFICATION_APPLICATION_PAUSED`（共用修订号/脏标记去重）时写盘；战斗进行中不保存战中瞬时态，战中被强杀后读档回到进入本场战斗前的地图态；切后台时立即冻结整局计时器。
- **三栏位终局幂等结算事务**：通关或败北先提交局内终局收据（`terminal_receipt`），再在局外写串行化下校验 `settled_run_ids_by_slot[slot] != run_id` 累加 `M` 并提交 `meta_save.json`，随后将最新已校验局外世代镜像写入局外 `.bak`，最后才清理该栏位局内档（含 `.tmp` / `.bak.tmp` / `.bak`）。启动与打开栏位列表时自动复核并收尾未清理的已结算残档。
- **简要主界面与 3 栏位选择层**：保留 `application/run/main_scene = res://scenes/run/run.tscn`，在 `RunController` 内新增 `TitleView`（标题 `Qliphoth`、累计 `M` 余额、「开始游戏」）与 `SaveSlotView`（按 `saved_at_unix` 倒序展示 3 个栏位，空栏选种开局，已有栏位支持「读档」与二次确认「放弃」）。同步适配双端导出烟测、Android 24 节点触屏取证与字库覆盖守卫。

---

## User Stories

### 主界面与 3 栏位流转

1. 作为玩家，我想要启动游戏后先看到简洁主界面（标题 `Qliphoth`、累计局外货币 `M` 余额与「开始游戏」按钮），以便一眼确认我的跨局累计进度并自主选择进入哪一局。
2. 作为玩家，我想要点击「开始游戏」后看到 3 个独立存档栏位，其中已有存档按最近保存时间倒序排在前面（同秒按物理栏号升序），空栏位排在后面，以便最快继续我最近游玩的那一局。
3. 作为玩家，我想要在空栏位点击「开启一局新游戏」后输入十进制种子（`0–2147483647`）并确认开局，非法输入时停留在选种界面并提示错误，合法确认后立即保存初始存档并进入地图。
4. 作为玩家，我想要在已有存档栏位看到进度摘要（种子、层/节点、生命、货币等）以及「读档」和「放弃」按钮，点击「放弃」时弹出简洁二次确认（明确提示进度清空且不结算 `M`），以便防止误触丢失整局进度。
5. 作为玩家，我想要通关或败北结算后，在结算页看到「同种子重开」（直接在刚释放的物理栏位以同种子开新局）与「返回主界面」，以便快速再开或切换其他栏位。

### 自动存档、断点续跑与反 SL

6. 作为玩家，我想要每完成一个节点回到地图、或在战后三选一、商店、休息处、事件、Boss 重选武器界面发生关键操作后自动保存进度，以便随时退出或被系统回收后能够无缝续跑。
7. 作为玩家，我想要在战后三选一弹出后若退出再读档，仍看到完全相同的三个候选契约且怜悯值不会被重复累加，以便既能断点续跑又无法靠强杀重抽。
8. 作为玩家，我想要在商店中购买、净化、刷新后，或持有「休息处任意选」赐福在休息处驻留期间退出再读档，已执行的购买/净化/刷新/恢复/强化状态保持一致，不会刷新货架或重置次数。
9. 作为玩家，我想要在事件节点抽定后、打开致死二次确认后（或取消确认后）、以及事件结算结果页尚未关闭时退出再读档，能够准确回到对应状态且不会重抽事件或重复弹出已关闭的结果页。
10. 作为玩家，我想要在战斗进行中若强杀进程或被 Android 杀后台，重启读档后回到进入本场战斗前的地图态并重新进入该场战斗，以便既保留此前所有节点进度又防止残血强杀 SL 逃课。
11. 作为玩家，我想要整局累计计时（总时间、战斗时间、非战斗时间）随局内存档持久化，在主界面、栏位页与切后台期间自动冻结，恢复游玩后继续累计，以便结算时长统计真实准确。

### 局外货币 `M` 持久化与防重防丢

12. 作为玩家，我想要在通关或败北时按既有公式（`min(12, 精英胜场 + 2 × 通过层数 + 3 × 通关)`）自动把本局 `M` 累加进局外存档，并在结算页与主界面看到真实累计余额，以便跨局成长资产稳定落盘。
13. 作为玩家，我想要同时在不同栏位推进多局游戏时，无论在终局入账、局外备份或清理局内栏位的任意瞬间发生崩溃或强杀，重启后每局 `M` 都恰好入账一次且已结算的局不会重新出现在续跑列表里。

### 原子写入、版本演进与异常保护

14. 作为玩家，我想要在写入中途进程被强杀或磁盘短写时，重启能自动回退到上一份已验证的有效备份（`.bak`），不会因为单次写盘中断丢失已有进度。
15. 作为玩家，我想要在降级客户端遇到更高 `schema_version` 的存档时，系统保留该原文件并锁定对应栏位、提示「存档来自较新版本，请升级游戏」，而不是擅自清空或拿旧备份覆盖新版进度。
16. 作为玩家，我想要在局内存档主档与备份均确认损坏时收到明确提示并清理该栏位以允许开新局；而在局外存档主档与备份均损坏时，系统保留 `.corrupt` 现场并进入只读兜底（允许继续看可读局内档、暂存终局待入账收据、绝不静默归零），直到故障排除或由我明确确认重置。
17. 作为玩家，我想要现有触屏设置（`touch_settings.cfg`）与调试调参预设（`feel_parameters.json`）与新存档系统互不干扰，升级后原偏好继续生效。

### 双端验收与门禁

18. 作为独立开发者，我想要所有持久化与续跑测试通过可注入的隔离存档根目录在 headless 下确定性运行，不污染本机真实 `user://` 目录。
19. 作为独立开发者，我想要新增主界面与栏位中文文案全部通过字库覆盖测试（零缺字），且 Windows EXE `≤ 90 MB`、Android 双 ABI debug APK `≤ 55 MB` 及双端 24 节点烟测全绿。

---

## Implementation Decisions

### 1. 文件分区与统一 JSON 信封（ADR-0004）

- **物理文件分区**（相对可注入的 `save_root`，运行时默认为 `user://`）：
  - 局内存档 3 个独立物理栏位：`run_slot_0.json`、`run_slot_1.json`、`run_slot_2.json`（各自配 `.tmp`、`.bak.tmp`、`.bak`）；
  - 局外存档：`meta_save.json`（配 `.tmp`、`.bak.tmp`、`.bak`，损坏保留 `meta_save.json.corrupt.<unix_ts>`）；
  - 既有偏好与调试预设保持原路径与格式不变：`user://touch_settings.cfg`（`ConfigFile`）、`user://feel_parameters.json`（JSON）。
- **统一外层信封**：
  ```json
  {
    "schema_version": 1,
    "archive_kind": "run_slot | meta_save",
    "revision": 1,
    "saved_at_unix": 1765195200,
    "payload": { }
  }
  ```
  - `run_slot` 与 `meta_save` 各自独立维护 `schema_version`（阶段 3 均为 `1`）；`revision` 单调递增，用于与后台暂停共用脏/去重判定；
  - 所有整数字段（含 `seed_value` `0..2147483647`、`saved_at_unix`、`revision`、`meta_currency`）在解析后均校验「有限数、无小数、在安全范围内」。
- **局外存档最小 Payload（遵守 ADR-0003 不预留未启用字段）**：
  - `meta_currency: int`（`>= 0`）；
  - `settled_run_ids_by_slot: Array[String]`（固定长度 `3`，索引 `0..2` 对应物理栏位 `0..2` 最近一次已入账的 `run_id`，未结算时为 `""`）。

### 2. 双端安全原子写入与四态读盘协议

- **写盘顺序（规避 Godot 4.3 Windows `rename_absolute()` 先删目标再 `_wrename()` 双空窗）**：
  1. 按目标文件串行执行；先在内存校验信封与载荷，再序列化为 UTF-8 字节；
  2. 写入同目录 `*.tmp` → `flush()` → `close()` → 重开验证精确字节长度、全量字节一致且通过读盘校验；任一步失败即中止，主档与 `.bak` 均不动；
  3. 若现有主档存在且通过读盘校验，将其已验证字节写入 `*.bak.tmp` → `flush()` → `close()` → 重开校验 → `DirAccess.rename_absolute()` 替换 `*.bak`；若此步失败立即中止提交（原主档仍在）；若主档缺失或已确认损坏而现有 `.bak` 有效，则保留现有 `.bak`；
  4. `DirAccess.rename_absolute()` 将 `*.tmp` 替换为主档，校验返回码；读盘时 `*.tmp` 与 `*.bak.tmp` 一律视为未提交产物忽略。
  5. **防 SL 写盘失败守卫**：对关键防 SL 动作（抽定 `_offered`、商店操作、休息、事件结算、终局收据），写盘失败时保留内存状态并提示重试，不静默放行离开或回滚重抽。
- **读盘状态枚举（显式区分四类异常）**：
  - `EMPTY`：主档与 `.bak` 均不存在（首次启动/空栏）；
  - `OK`：主档有效，或主档缺失/损坏时成功从 `.bak` 恢复（记录 `recovered_from_backup = true`）；
  - `FUTURE_VERSION`：主档或有效 `.bak` 可解析出合法信封但 `schema_version > SUPPORTED_VERSION`。保留原文件并锁定该栏位（禁止新建、覆盖、自动清理或回退旧备份），UI 提示「存档来自较新版本，请升级游戏」；
  - `CORRUPT`：确认无有效主档与备份且非 I/O 临时错误。局内栏位提示损坏后允许清理重开；局外存档将损坏文件重命名为 `*.corrupt.<timestamp>` 保留现场，进入**只读兜底态**（禁止以 `0` 余额覆写新建，允许查看/游玩可读局内栏位，终局收据暂存待处理，直到故障排除或由玩家明确点击二次确认重置局外存档）；
  - `IO_ERROR`：权限/文件占用等访问错误，保留现场并提示重试，不得触发自动清理。
- **显式迁移入口**：实现纯函数迁移管线 `vN -> vN+1`（阶段 3 虽为 `v1`，须留出可测的迁移注册与旧版升级/未知旧版拒绝测试接缝），迁移结果通过目标版本校验后方可使用，写入新版本前不破坏旧可读档。

### 3. 局内存档快照扩展、`resume_phase` 与路线/事件兼容

- **局内 Payload 结构**：
  - 身份与元信息：`slot_index`（`0..2`）、`run_id`（唯一非空字符串，即使同种子重开亦生成新 ID）、`route_version`（初值 `1`）、`route_digest`（或 24 条简洁节点表 `[ {floor_index, node_index, type, variant} ]`）；
  - 恢复阶段枚举 `resume_phase`（9 态）：
    - `map`：地图等待选点（含刚选种开局 `(-1, -1)` 与节点结算后）；
    - `contract_draft`：战后三选一待选，附带完整 `offered_contracts` 快照（怜悯已更新，恢复时直接展示，禁止重抽或再加怜悯）；
    - `shop`：商店驻留中（恢复 `ShopView` 与 `shop_state`、折扣/净化/刷新计数）；
    - `rest`：休息处中（含 `BENEDICTION_REST_ANY` 驻留及 `_rest_heal_used` / `_rest_enhance_used`）；
    - `event_choice`：事件已抽定、待选选项（附 `event_id`）；
    - `event_lethal_confirm`：事件致死二次确认弹窗打开中（同时保存 `lethal_choice_id` 与 `lethal_choice_index`，恢复时校验 `choice_id` 匹配）；
    - `event_result`：事件已结算、结果页尚未关闭（恢复 `_awaiting_event` 并展示收据；玩家点击关闭后再写 `map` 阶段）；
    - `weapon_reselect`：第 1/2 层 Boss 战后重选主武器界面；
    - `terminal_receipt`：终局待入账收据（含 `outcome: "victory" | "defeat"`、`meta_currency_earned`、`summary_snapshot`）。
  - 核心状态：`run_state`（复用 `RunState.snapshot()`，读盘进入 `from_snapshot()` 前先经严格结构与不变量校验，禁止把坏货架或缺失事件静默重抽）；
  - 计时状态：`timing: { total_seconds, battle_seconds, non_battle_seconds }`。
- **路线与内容兼容守卫**：`RunController` 与 `RunState` 在恢复时共用同一已验证路线；若检测到 `route_version` / 路线节点类型与当前坐标不匹配，或 `event_id` / `lethal_choice_id` 在当前目录缺失，则阻止静默重算并向玩家给出明确不可续跑提示。

### 4. 写盘时机、反 SL 与 Android 生命周期边界

- **前台同步写盘点**：
  1. 空栏选种确认开局（`map` 阶段，确保进入首场战斗前磁盘已有合法地图档）；
  2. 任意节点结算回到地图（`map` 阶段）；
  3. 战后三选一抽定 `_offered` 并更新怜悯后（`contract_draft`）；
  4. 商店进店及每次成功的购买/净化/刷新后（`shop`），离店后写 `map`；
  5. 休息处进场及 `BENEDICTION_REST_ANY` 下每次成功操作后（`rest`），结算离场后写 `map`；
  6. 事件抽定（`event_choice`）、触发或取消致死二次确认（`event_lethal_confirm` / `event_choice`）、事件结算展示结果页（`event_result`）、关闭结果页（`map`）；无效果免费离开直接写 `map`；
  7. 第 1/2 层 Boss 胜出进入重选界面（`weapon_reselect`），确认后写 `map`；
  8. 通关、败北或事件致死确认（`terminal_receipt` → 入账事务）。
- **战中不落盘与进入战斗前守卫**：
  - 严禁监听 `RunState.changed` 无条件写盘；`_on_node_selected()` 在 `advance_to()` 进入战斗节点后到 `begin_battle()` 之间的短窗口禁止写盘；
  - 战斗进行中（`_battle_in_progress == true`）不写任何瞬时血量/位置/敌人状态；战中进程被杀后，冷启读取最近一次 `map` 检查点回到战前地图态。
- **后台生命周期（Android / Windows）**：
  - 在常驻节点处理 `NOTIFICATION_APPLICATION_PAUSED`（Android）与 `NOTIFICATION_APPLICATION_RESUMED`：收到暂停时置独立后台冻结标志 `_background_paused = true` 冻结三组计时器（与结算页 `_timing_frozen` 解耦），若当前处于非战斗态且相对上次落盘有未提交增量（例如计时器增量或未落盘安全态），执行至多一次带 `revision` / 脏标记去重的同步补写；收到恢复时解除 `_background_paused`，保留内存现场；
  - 桌面端关闭窗口（`NOTIFICATION_WM_CLOSE_REQUEST`）同样在非战斗态尝试一次去重补写后正常退出；不以 `NOTIFICATION_PREDELETE` 或失焦事件作为无条件轮换触发器。

### 5. 三栏位终局结算幂等事务与清理顺序

1. **终局提交**：通关/败北/事件致死时，先将当前物理栏 `k` 原子写入 `resume_phase = "terminal_receipt"`（记录 `run_id`、终局结果与应发 `M`）。
2. **串行幂等入账**：在局外存档可用时，检查 `settled_run_ids_by_slot[k]`：
   - 若 `!= run_id`：累加 `meta_currency += meta_currency_earned`，置 `settled_run_ids_by_slot[k] = run_id`，按第 2 节协议原子写入 `meta_save.json`；
   - 若 `== run_id`：跳过加钱，直接继续步骤 3–4。
3. **局外备份世代镜像**：清理局内栏位前，将刚刚提交并校验通过的新 `meta_save.json` 字节通过 `.bak.tmp` 校验并替换 `meta_save.json.bak`，确保即使随后主档损坏也不会回退到落后一代而丢失已入账 `M`。
4. **安全清档顺序**：依次删除该局对应的 `run_slot_<k>.json.tmp`、`run_slot_<k>.json.bak.tmp`、`run_slot_<k>.json.bak`，最后删除 `run_slot_<k>.json`。
5. **启动与栏位列表自动对账**：每次打开主界面或 3 栏位选择层时扫描 3 个物理栏：
   - 若某栏处于 `terminal_receipt`：若局外可用则自动补完步骤 2–4；若局外处于 `CORRUPT` 只读兜底则保留收据并展示「待结算」；
   - 若某栏的主档或 `.bak` 命中 `settled_run_ids_by_slot[k] == run_id`（且非更高版本档）：隐藏续跑入口并按步骤 4 完成残档清理；若删除失败则标记该栏不可新建直至清理成功。
6. **主动「放弃」**：不写入 `M`，先经二次确认，再按步骤 4 删除备份与主档并验证全部移除后刷新栏位列表。

### 6. 简要主界面、3 栏位选择层与场景入口策略

- **保留 `run.tscn` 主场景入口**：保持 `project.godot` 的 `application/run/main_scene = res://scenes/run/run.tscn`，在 `RunController` 内新增 `TitleView` 与 `SaveSlotView`（含选种弹窗与放弃二次确认），不更改主场景路径以最小化对 `attack_hit_demo.gd`、`verify_android_apk.ps1` 与既有玩法测试的波及。
- **简要主界面（`TitleView`）**：仅展示游戏标题 `Qliphoth`、累计 `M` 余额（局外损坏时显示只读/待重置提示与显式重置入口）及「开始游戏」按钮。
- **3 栏位选择层（`SaveSlotView`）**：
  - 始终展示 3 个栏位卡片，排序规则：有效/待结算存档按 `saved_at_unix` 降序（同秒按物理栏号 `0 < 1 < 2` 升序），其后为高版本锁定/损坏栏位，最后为空栏位；UI 排序不移动底层物理文件，按钮始终绑定真实 `slot_index` 与 `run_id`；
  - 空栏位显示「开启一局新游戏」→ 弹出简洁种子输入（十进制 `0–2147483647`，默认 `1` 或随机，非法输入停留报错）；
  - 有效栏位显示种子、进度（层/节点）、生命与货币摘要，提供「读档」与「放弃」（二次确认）；
  - 高版本栏位锁定禁用并提示升级；损坏栏位提示损坏并提供「清理该栏位」。
- **极简中文文案与字库守卫**：沿用现有 10px/8px 字体覆盖范围内的极简常用字（G3 已实测 19 条候选文案 74 字符零缺字），新增文本全部落入 `tests/test_ui_font_coverage.gd` 扫描路径。

---

## Testing Decisions

> **G4 测试接缝确认**：本节对应的 4 条高层测试接缝及 4 项工程默认已由用户在进入 G4 前正式确认。

### 好测试的标准

- 只通过外部可观察行为、磁盘最终状态与不变式断言（读盘状态枚举、`meta_currency` 余额、冷启重实例化 `run.tscn` 后的可见界面与状态、计时累计与冻结、按钮启用/禁用态），不耦合内部私有方法。
- 所有持久化读写测试均通过依赖注入的隔离临时目录运行，严禁读写宿主机真实 `user://`；所有随机与流程测试使用固定种子与确定性物理 tick 驱动。

### 已确认的 4 条高层测试接缝

1. **持久化存储与事务协议层（纯逻辑 + 隔离临时目录，无场景树）**：
   - 覆盖原子写入（`.tmp` 校验 → 有效主档拷贝 `.bak.tmp` 校验替换 `.bak` → 替换主档）及故障注入：临时短写/截断、备份轮换失败、主档替换失败、主档损坏自动回退 `.bak`、高版本锁定禁覆写/禁回退、I/O 权限/占用错误不触发清理；
   - 覆盖局外双份损坏生成 `.corrupt.<timestamp>` 并进入只读兜底（禁止 0 余额覆写，显式重置后恢复正常）；
   - 覆盖 `schema_version` 信封与 `vN -> vN+1` 显式迁移、路线摘要与 `choice_id` 不匹配拦截；
   - 覆盖三栏位终局事务最低验收组合：`A 入账后清档前杀进程 → B 入账 → A 主档或 .bak 独存` 最终 `M` 恰好等于 `A + B` 且不复活 A；局外主档损坏后分别从镜像前/镜像后恢复均不丢 `M`。
2. **`RunController`（`run.tscn` 真实场景入口 + 隔离存档目录）全流程续跑与界面流转**：
   - 覆盖主界面（标题、累计 `M`、「开始游戏」）→ 3 栏位选择层（`saved_at_unix` 倒序与同秒平局、空栏选种校验与开局、读档、二次确认放弃不结算 `M`、高版本锁定、局外双损坏只读兜底）；
   - 覆盖 Q1=B 全部检查点冷启重建（销毁并重新实例化 `run.tscn`）：开局地图、节点结算地图、战后三选一 `_offered`（选项一致、怜悯不重加）、商店驻留（买/净化/刷新后）、休息处（常态与 `BENEDICTION_REST_ANY`）、事件（抽定、致死二次确认与取消后冷启、结果页未关闭与关闭后冷启）、Boss 后重选武器、战中强杀回战前地图态、`NOTIFICATION_APPLICATION_PAUSED` 冻结计时并去重补写、终局入账 `M` 后同种子重开与回主界面；
   - 覆盖既有 [test_run_flow.gd](../../tests/test_run_flow.gd) 玩法回归在隔离存档目录全绿。
3. **字库与离线工具静态守卫**：
   - [test_ui_font_coverage.gd](../../tests/test_ui_font_coverage.gd) 覆盖全部新增 UI 文案且零缺字；
   - `scripts/tools/test_run_android_24_nodes.py` 与 `scripts/hooks` Python 单测全绿。
4. **双端真实导出烟测（验收门禁）**：
   - Windows：[smoke_windows_export.ps1](../../scripts/smoke_windows_export.ps1) + [run_flow_smoke.gd](../../scripts/demo/run_flow_smoke.gd) 走真实「主界面 → 栏位选种（含非法输入校验）→ 24 节点 → 终局结算入账 `M` → 同种子重开」完整路径，且单 EXE `≤ 90 MB`；
   - Android：[export_android.ps1](../../scripts/export_android.ps1) / [verify_android_apk.ps1](../../scripts/verify_android_apk.ps1) + [run_android_24_nodes.py](../../scripts/tools/run_android_24_nodes.py)（及 CI `Android candidate`）适配新启动入口跑通 24 节点触屏流程并验证强杀冷启续跑恢复路径，核对同 SHA 双 ABI debug APK `≤ 55 MB` 三口径与基线增量归因。

---

## Out of Scope

- **科技树 25 节点购买界面与解锁项落盘**：留待阶段 6（届时通过 `meta_save.json` `schema_version` 升版迁移补齐解锁字段）。
- **四武器扩展与弓索敌设置项**：留待阶段 4（阶段 3 不提前扩展设置文件字段）。
- **`320×180` 逻辑分辨率下汉字清晰度改造**：用户反馈的高优跨阶段议题（如高清 UI `CanvasLayer` 或分辨率调整），单独专项评估，不混入阶段 3 持久化实施。
- **云存档、跨设备同步、人工导入历史档合并、Windows 多实例双开并发写锁**。
- **介质断电级 `fsync`/目录同步保证**：受 Godot 4.3 GDScript `FileAccess.flush()`（底层 `fflush`）能力边界限制，本阶段验收口径为进程强杀与短写截断恢复。
- **改造既有 `user://touch_settings.cfg` 与 `user://feel_parameters.json` 格式或迁移其数据**。

---

## Further Notes

- **文档先合入再切实施 worktree（路线图 §3.2 约定）**：本规格与对应的 G5 工单映射、`.tickets.json` 及路线图更新经用户全部确认后，先通过文档 PR 合入 `main`，再从同一最新 `main` 基线切出各实施 worktree 并发布 `ready-for-agent` GitHub Issues，最后以 `python scripts/sync_issue_deps.py --source docs/specs_and_tickets/stage-3-persistence.tickets.json --apply` 校验 `FAIL=0`。
- **候选包体积守卫**：涉及新增脚本、场景与 UI 文案的 PR 均须关注 `Android candidate` 输出的同 SHA 原始字节与增长条目归因，确保不触碰 `55 MB` 红线。
