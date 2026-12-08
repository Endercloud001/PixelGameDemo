# 阶段 3（持久化）`/grill-with-docs` 访谈与领域建模记录

- 日期：2026-12-08
- 基线：`main@a5ff6e3`（`a5ff6e34148308ab261e89c44734c67d4b99da9b`）
- 适用技能：`grill-with-docs`（`grilling` + `domain-modeling`）
- 闸门范围：已完成 **G1（`/grill-with-docs`）** 与 **G3 二次可行性调研回传复核**（见 [首轮调研](../research/persistence_and_android_lifecycle_survey.md)、[二次可行性复核](../research/stage3_feasibility_review.md)）；未进入 `/to-spec`、`/to-tickets`，未改动任何游戏代码或 `docs/archived/` 归档文件。
- 历史沿革：Q1–Q55（[2026-12-04 访谈记录](2026-12-04-grilling-session.md)）、阶段 1 结论（[2026-12-07 阶段 1 记录](2026-12-07-stage1-grilling.md)）与阶段 2 结论（[2026-12-08 阶段 2 记录](2026-12-08-stage2-grilling.md)）继续有效。

---

## 1. 领域模型与 ADR 收口（`domain-modeling`）

### 1.1 `GLOSSARY.md` 更新清单

按第 1–2 轮访谈裁决，[GLOSSARY.md](../../GLOSSARY.md) 已新增「持久化」小节，补充 3 个核心术语：

1. **局内存档 (run save)**：单局进行中的持久化快照（含路线种子、游标、构筑、商店/事件中间态、战后待选契约及整局计时），支持多栏位独立存储；在节点结算、非战斗关键节点及切后台时自动写盘，终局结算后清理。
2. **局外存档 (meta save)**：跨局永久保留的持久化数据，阶段 3 仅存储局外货币 `M` 余额与按物理栏记录的防重结算标识（遵守 ADR-0003 不预留未启用字段），与局内存档及玩家设置分文件隔离。
3. **原子写入 (atomic write)**：先写入临时文件（`.tmp`）并字节校验，再将有效主文件拷贝校验为备份（`.bak.tmp` → `.bak`），最后重命名替换目标文件的写盘方式，防止进程强杀与短写截断导致存档损坏（GDScript `flush()` 不保证介质断电耐久）。

### 1.2 ADR 补立

- 新增 [ADR-0004：持久化分区、多栏位局内存档与原子写入损坏回退策略](../ADRs/0004-persistence-partition-and-atomic-save.md)，固化文件分区、JSON 信封与 `schema_version`、反 SL 写盘边界、`run_id` 幂等入账及 `.tmp` / `.bak` / `.corrupt` 损坏回退策略。

---

## 2. 基线事实核查（`main@a5ff6e3`）

1. **内存快照基础**（[run_state.gd](../../scripts/run/run_state.gd)、[run_controller.gd](../../scripts/run/run_controller.gd)）：`RunState.snapshot()` / `from_snapshot()` 已覆盖种子、层与节点游标、生命、局内货币、锁血次数、赐福、净化次数、商店货架 `shop_state`、已见事件与 `current_event_state`、补给物、正负印记、怜悯偏移、精英胜场、已通过层数与各类流程状态位；但 `RunController` 中的战后待选契约 `_offered`、整局计时器（`_total_run_seconds` / `_battle_seconds` / `_non_battle_seconds`）及单局唯一 `run_id` 尚未纳入快照。
2. **现有 `user://` 持久化**（[touch_settings.gd](../../scripts/input/touch_settings.gd)、[feel_panel.gd](../../scripts/debug/feel_panel.gd)）：当前仅有 `user://touch_settings.cfg`（`ConfigFile`）与调试预设 `user://feel_parameters.json`；游戏启动 `run.tscn` 直接调用 `start_run(start_seed)` 进入 `RouteView`，尚无主界面与局内/局外存档读写器。
3. **包体与字库现状**（[ADR-0002](../ADRs/0002-package-size-metrics.md)、[ADR-0003](../ADRs/0003-json-data-and-validation.md)、[路线图 §7 D3](../plans/game_development_roadmap.md)）：`55 MB` Android 双 ABI debug APK 门禁与 `90 MB` Windows EXE 门禁均**包含 Godot 引擎**（Android 双 ABI 原生库约占 95.3%，资源+脚本+字库占不到 5%）；阶段 2 后 Android APK 距 `55 MB` 上限余量收窄至约 `580 KB` 级。

---

## 3. 全量访谈记录（第 1–2 轮，Q1–Q10）

### 第 1 轮：持久化核心边界（Q1–Q6）

- **Q1 每节点自动存档范围与战斗强杀恢复粒度**：**选择 B** —— 在节点结算完成、非战斗关键状态（战后三选一抽定 `_offered` 后、进店生成 `shop_state` 后、店内每次操作后、抽定事件后、Boss 后重选武器界面前）及 `NOTIFICATION_APPLICATION_PAUSED` 切后台时自动写盘；**战斗进行中不保存战中瞬时状态**，战中被强杀或切后台被杀后读档回到**进入本场战斗前的地图态**（需重新进入并打完该场战斗，兼顾断点续跑与防 SL）。
- **Q2 整局计时器持久化**：**选择 A** —— 将 `_total_run_seconds`、`_battle_seconds`、`_non_battle_seconds` 纳入局内存档快照，恢复后连续累计（切后台期间冻结不计入）。
- **Q3 续跑入口、简要主界面与 3 栏位存档（用户定案）**：**在阶段 3 实现简要主界面 + 3 栏位存档选择层** —— 点击主界面「开始游戏」后弹出简洁选择层，包含 **3 个存档栏位**，**时间最新的存档保存在第一个栏位，依次类推**；空栏位显示「开启一局新游戏」，已保存存档显示「读档」和「放弃」按钮供玩家选择。
- **Q4 局外货币 `M` 结算入账与防重**：**选择 A** —— 新开局生成唯一 `run_id`；通关或败北进入终局结算时，先校验局外存档 `last_settled_run_id != run_id`，未结算则累加 `M` 并原子写入局外存档，随后立即清理该局对应的局内续跑栏位。
- **Q5 局外存档与设置分区、最小 Schema**：**赞同** —— `user://run_slot_<0..2>.json`、`user://meta_save.json`、`user://touch_settings.cfg`、`user://feel_parameters.json` 按职责分文件解耦；`meta_save.json` 遵守 ADR-0003 不预留阶段 6 科技树字段，阶段 3 仅存 `schema_version`、`meta_currency` 与 `last_settled_run_id`，并在主界面/结算页极简展示累计 `M` 余额。
- **Q6 存档版本号、原子写入与损坏回退**：**赞同** —— 局内与局外存档均采用带 `schema_version` 的 JSON 信封；写盘走 `.tmp` → 轮转 `.bak` → 重命名替换；读盘损坏自动回退 `.bak`；双份均损坏或版本不兼容时，局内存档提示后清档，局外存档保留 `.corrupt` 副本并提示后以安全空状态运行；补立 `ADR-0004` 并更新 `GLOSSARY.md`。

### 第 2 轮：多栏位主界面细节与跨阶段反馈（Q7–Q10）

- **Q7 3 栏位存储隔离、排序与「放弃」保护**：**确认 1、2，3 增加二次确认** —— 3 栏位各自独立存储（`user://run_slot_0.json` ~ `2.json`，各自配 `.tmp`/`.bak`）；打开选择层时按 `saved_at_unix` 倒序排列（最新排第 1 栏，空栏位排在后面）；点击「放弃」弹出简洁二次确认防误触（明确提示进度将清空且不结算 `M`）。
- **Q8 简要主界面、选种开局与结算流转**：**采纳** ——
  1. 简要主界面仅含标题（`Qliphoth`）、累计 `M` 余额展示与「开始游戏」按钮；
  2. 点击空栏位「开启一局新游戏」弹出简洁种子输入与开始确认（支持十进制 `0–2147483647`），确认后写入该栏位初始存档并进入地图；
  3. 终局结算入账并清理当前栏位后，结算页提供「同种子重开」（直接在刚释放的栏位以同种子开新局）与「返回主界面」。
- **Q9 Q1=B 写盘时机与恢复边界细化**：**采纳** —— 战后抽定 `_offered` 立即写盘防 SL；商店/休息/事件进入及店内每次操作写盘；战中不写瞬时态（强杀回战前地图态）；`NOTIFICATION_APPLICATION_PAUSED` 冻结计时并在非战斗态触发原子写盘。
- **Q10 文档收口与用户补充反馈**：**基本采纳**，并补充以下 3 项关键反馈与指令：
  1. **关于 55 MB 门禁的澄清记录**：用户询问 `55 MB` 门禁是否包含引擎及是否应调整。核查 `ADR-0002`：90 MB（Windows EXE）与 55 MB（Android 双 ABI debug APK）均为**包含引擎**的原始导出产物硬门禁（引擎原生库占 Android APK 约 95.3%）。阶段 3 暂不调整门禁数值，新增 UI 文案须严格精简以控制子集字库增量；若后续内容或字库确实逼近红线，再按 `ADR-0002` 与路线图 §10 评估模板裁剪或 Android AAB 交付变更。
  2. **跨阶段重大体验反馈——`320×180` 逻辑分辨率下汉字清晰度问题（待主控/用户立项处理）**：用户反馈实机游玩中因逻辑分辨率过低（`320×180`），汉字像素过低导致基本难以辨认，要求在保持像素风的基础上至少保证字体与场景清晰可见，否则后续加入正式美术将造成严重负面后果。**说明**：该议题涉及逻辑视口 / 高分 UI 混合管线改造及美术规格联动，已超出阶段 3（持久化）范围；作为高优先级的跨阶段架构待议题记录于此，需提请主控与用户在阶段 3 之后或独立专项中正式评估（如「保持 320×180 像素世界 + 高清 UI CanvasLayer」或调整逻辑分辨率）。
  3. **G3 二次可行性调研联动指令**：文档落盘后，需告知主控：**根据 `2026-12-08-stage3-grilling.md` 与相关 ADR 文档，令同一 `research` 子代理再次进行可行性调研，并把调研后的结果文档一并回传至此 `grilling` 子代理中，再次判断是否有需要询问用户的事项。**

---

### 第 3 轮：G3 二次可行性调研复核与异常边界定稿（Q11–Q13）

- **Q11 高版本（未来版本）存档策略（细化 Q6）**：**选择 A** —— 若主档或有效备份为格式合法但 `schema_version` 高于当前支持版本的未来版本存档，**保留原文件并锁定该栏位**（禁止新建、覆盖、自动清档或回退旧备份），提示「存档来自较新版本，请升级游戏」；仅确认文件损坏且无有效备份时才按原策略清档。
- **Q12 局外存档双份损坏时的「安全空状态」边界（细化 Q6）**：**选择 A** —— `meta_save.json` 主档与 `.bak` 均损坏（且非首次启动）时，进入**暂不可用 / 只读兜底态**：保留 `.corrupt` 副本并提示，允许查看和游玩可读的局内栏位，**禁止以 `0` 余额自动覆盖新建 `meta_save.json`**；终局结算暂存待入账收据并提示待处理/重试，直到 I/O 恢复或由玩家明确点击确认重置后才初始化新档。
- **Q13 工程加固微调采纳**：**采纳并批准更新文档** ——
  1. 局外防重由单一 `last_settled_run_id` 升级为按 3 个物理栏固定记录 `settled_run_ids_by_slot`（修复 `A→B→A` 重复入账漏洞），终局先写局内终局收据，入账后将新局外世代镜像更新至局外 `.bak` 再清局内档；
  2. 原子写入顺序修正为「写 `.tmp` 并字节校验 → 拷贝有效主档到 `.bak.tmp` 校验替换 `.bak` → 替换主档」（规避 Godot 4.3 Windows 先删目标再 `_wrename()` 双空窗），并将「防断电」表述写实为「防进程强杀与短写截断」；
  3. 补齐事件选择/取消致死确认与结果页关闭写盘检查点；`NOTIFICATION_APPLICATION_PAUSED` 与节点结算共用修订号/脏标记。
  4. **字库实测结果记录**：G3 实测阶段 3 拟新增的 19 条候选 UI 文案（74 个唯一字符）在现有 10px/8px TTF `cmap` 中均零缺字（新增字形数为 `0`），不额外消耗 `55 MB` APK 包体预算。

---

## 4. 阶段 3 规格化收口清单（供 `/to-spec` 直接消费）

1. **文件分区与格式（ADR-0004）**：
   - 局内 3 栏位：`user://run_slot_0.json`..`2.json`（各配 `.tmp` / `.bak.tmp` / `.bak`）；
   - 局外存档：`user://meta_save.json`（配 `.tmp` / `.bak.tmp` / `.bak`，含 `schema_version`、`meta_currency`、`settled_run_ids_by_slot`）；
   - 玩家设置与调试预设保持 `user://touch_settings.cfg` 与 `user://feel_parameters.json` 独立不变。
2. **主界面与 3 栏位选择层流转**：
   - 简要主界面展示 `Qliphoth` 标题、累计 `M` 余额与「开始游戏」；
   - 点击「开始游戏」打开 3 栏位选择层，按 `saved_at_unix` 倒序排列已有存档（UI 排序不移动物理栏位），空栏位排在后面；
   - 空栏位「开启一局新游戏」→ 简洁选种（`0–2147483647`）→ 创建栏位存档进地图；
   - 已有存档显示进度摘要与「读档」/「放弃」（「放弃」需二次确认，不结算 `M`）；高版本存档锁定并提示升级。
3. **局内存档快照扩展与写盘边界**：
   - 快照新增 `run_id`、`_offered`、`_total_run_seconds`、`_battle_seconds`、`_non_battle_seconds`；
   - 节点结算、非战斗关键节点（含事件致死确认/取消及结果页关闭）与非战斗态 `NOTIFICATION_APPLICATION_PAUSED`（共用修订号/脏标记）触发原子写盘；战斗中不保存瞬时态（强杀回战前地图态）；切后台冻结计时器。
4. **终局结算与防重**：
   - 通关/败北结算先提交局内终局收据，再在串行化下按 `settled_run_ids_by_slot[slot] != run_id` 幂等累加 `M` 并原子写入 `meta_save.json`，镜像更新局外 `.bak` 后再清理当前局内存档栏位；
   - 局外双份损坏进入只读兜底态（暂存收据，不自动清零）；
   - 结算页提供「同种子重开」（占用刚释放栏位）与「返回主界面」。
5. **原子写入、损坏回退与字库约束**：
   - 写盘统一「`.tmp` 校验 → 有效主档拷贝至 `.bak.tmp` 校验替换 `.bak` → 替换主档」；读盘损坏自动回退 `.bak`；I/O 错误允许重试；
   - 新增 UI 文案保持极简常用字，同步通过 `test_ui_font_coverage.gd` 与 `subset_ui_font.py` 守住 `55 MB` APK 门禁。
6. **G4 进入前必做**：正式测试接缝、存档阶段枚举、排序平局规则、旧路线兼容策略及烟测接缝须在 `/to-spec` 阶段向用户确认。
