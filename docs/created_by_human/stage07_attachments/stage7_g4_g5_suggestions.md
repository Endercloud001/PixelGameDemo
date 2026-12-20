# 阶段 7：G4 Spec 微调与 G5 拆分 Tickets（`/to-tickets`）指导建议

本文基于 `Endercloud001/PixelGameDemo` 的 `main@85f981c`（PR `#148`）与 `docs/specs_and_tickets/stage-7-presentation.spec.md`（244 行）整理，用于直接交给本地 Agent 在进入 G5 拆分与 G6 实施前完成 Spec 口径收口与 Ticket 编排。

## 一、对 G4 Spec（`stage-7-presentation.spec.md`）的 3 条微调建议

当前 G4 Spec 已经固定了 36 条用户故事、43 个规范敌人 ID 与 16 对 16 旧图鉴迁移映射、5 套房间主题、13 首 BGM 槽位及 S1 到 S4 四个测试接缝，不需要推倒重写。建议在冻结 G5 Ticket 前补齐以下 3 处边界口径，避免并行实施时不同 worker 理解分歧。

### 1. 将 Ogg Vorbis 门禁升级写成硬前置契约，补齐 `.ogg.import` 机器断言
- **现状**：Spec §7（第 194 行）与 Further Notes（第 243 行）已说明 `data/audio_spec.json` 和 `scripts/tools/check_audio_budget.py` 将在首批 BGM 落地前切到 Ogg Vorbis，但尚未把切换后的机器校验细则写成阻塞前置。
- **建议补充**：
  - 明确将 `data/audio_spec.json` 与 `scripts/tools/check_audio_budget.py` 的 Ogg Vorbis 升级锁定在 Wave 0，作为所有 BGM 烘焙与入库 Ticket 的硬前置依赖。
  - 在门禁断言中显式校验两项指标：`.ogg.import` 必须开启 `loop=true` 且采样率与声道符合 `32,000 Hz` 单声道口径；将 G3 调研定下的 `7,600,000 B`（保留 `400 KB` 缓冲）写入 `check_audio_budget.py` 作为导入后 BGM 体积的生产预警阈值，防止后续曲目延长时逼近 `8,000,000 B` 上限。

### 2. 消除 `catgirl_anchor_96.png` 与 Spec §8 预算规则的字面冲突，并升级 `data/art_spec.json` schema
- **现状**：Spec §8 第 211 行规定中间参考图不得留在运行时包内，第 203 行又规定不得通过把文件移出目录来规避美术预算；目前 `assets/sprites/player/catgirl_anchor_96.png`（`7,932 B`）仍在运行时目录且被 `data/art_spec.json` 引用，且 `data/art_spec.json` 仍使用单角色键 `player_catgirl`。
- **建议补充**：
  - 明确在 Wave 0 将 `data/art_spec.json` 升级为 `playable_characters` 多角色表（覆盖赫默、莉娜、诺希斯、露米四名角色）。
  - 明确将各角色用于风格锚定的 `anchor` 参考图统一迁往非运行时导出目录（例如 `docs/images/anchors/`），并在 `check_art_budget.py` 与 `check_art_quality.py` 中写明“参考图仅供离线风格比对、不打入运行包”，消除“禁留运行包”与“禁移出目录避预算”的字面矛盾。

### 3. 将节点 23 换装（`alternate`）拆分为“机制必达”与“素材条件解锁”
- **现状**：Spec §2（第 73 行）与 Further Notes（第 243 行）已注明第二套服饰（`alternate`）需等待手绘参考图，但在总验收视角下，后续执行 Agent 容易将 4 套 `alternate` 图集当成阶段 7 关单的硬阻塞。
- **建议补充**：
  - 将“完整的 `outfit_id` 切换逻辑、存档持久化，以及某角色缺少 `alternate` 图集时自动隐藏入口或安全回退至默认外观”列为阶段 7 G6 必达验收项。
  - 将 4 名角色的 `alternate` 实装图集绘制与入库拆为外部参考图到位后触发的独立条件 Ticket，不阻塞阶段 7 主线验收与合入。

## 二、对 G5 拆分 Tickets（`/to-tickets`）的指导性建议

阶段 7 涵盖 39 种敌人独立招式、4 个 Boss（含 L3 守望者三人组）、4 名主角、5 套房间主题、3 套 UI 主题、13 首 Ogg BGM 与 40 到 60 条 SFX，是全项目体量最集中的阶段。拆分核心目标是**把并行 Worktree 冲突消灭在架构层**，并在大规模量产前通过标杆切片锁定视听风格。

### 1. 推荐波次编排（Wave 0 到 Wave 5，约 14 到 16 张垂直切片 Ticket）

| 波次 | 建议 Ticket 划分 | 前置依赖 | 绑定测试接缝 | 并行策略与闸门 |
| :--- | :--- | :--- | :--- | :--- |
| **Wave 0：接缝与门禁底座** | **T0-1** 音频底座：`AudioManager`、`default_bus_layout.tres`（主总线 Limiter）、`data/audio_spec.json` 与 `check_audio_budget.py` 切至 Ogg Vorbis（含 `loop=true` 与 `7.6 MB` 预警）；<br>**T0-2** 美术与数据接缝：`data/art_spec.json` 升 `playable_characters`、迁出 `anchor` 参考图、补齐 `EnemyProfile.sprite_meta`、`player.gd` 多角色/外观切换骨架、`RoomTheme` 5 主题注册接口，并完成敌人按层分文件解耦；<br>**T0-3** 存档迁移与图鉴骨架：局外存档 `meta v2 -> v3`、16 对 16 既有图鉴继承、43 条规范 ID 注册与未知 key 隔离。 | 无 | S2 / S4 | 3 张可并行（写文件互不重叠）；顺带在 Wave 0 解决 `R6-3`（`dispatch_worker.py` `.git/index.lock` 保护） |
| **Wave 1：垂直切片标杆** | **T1-1** 首个主角完整垂直切片（如赫默 `hermo` 96x96 动作 + 4 武器分层挂载）；<br>**T1-2** L1 主题视觉 + 3 套 UI 主题落地 + 触控热区外方向箭头实机验证（验证不遮挡 `(417, 258)` 弹幕核心）；<br>**T1-3** 首批 3 首 Ogg BGM（`default` / `forest` / `boss`）+ 核心战斗 SFX 池（约 20 条）混音标杆。 | Wave 0 | S1 / S3 / S4 | 3 张可并行；**合并后设置强制人工签收闸门**（实机看图、试听、触控复核） |
| **Wave 2：主角与场景量产** | **T2-1** 其余 3 名主角（莉娜、诺希斯、露米）默认外观图集与角色选择联动；<br>**T2-2** 其余 4 套房间主题（`l2a_baroque`、`l2b_lab`、`l2b_boss_industrial`、`l3_ancient_city`）与黑场过渡。 | T1-1, T1-2 | S1 / S3 | 2 张可并行 |
| **Wave 3：敌群与 Boss 分层量产** | **T3-1** L1 敌群（7+3 古生物）招式/图集/图鉴 + L1 Boss（兽孔类奇美拉）；<br>**T3-2** L2A 敌群（7+3 神话 UMA）+ L2A Boss（羽蛇神）；<br>**T3-3** L2B 敌群（7+3 实验室机器人）+ L2B Boss（中央主机三批召唤与破墙换景）；<br>**T3-4** L3 敌群（6+3 跨时代类人）+ L3 Boss（守望者三人组，按 8 帧错峰 36/44/52 帧合入）。 | T0-2, T1-1 | S1 / S2 | 4 张按层并行；**T3-4 合入前设置守望者实机体感人工复核闸门** |
| **Wave 4：全量音频与 UX 收口** | **T4-1** 其余 10 首 Ogg BGM（含 3 首动机变奏）+ 其余 SFX 补齐与全量 10 MB 预算验收；<br>**T4-2** 局内外 UX 收口：主界面纯景观画框、失败 5 秒归返锚石动画、通关/结算自动滚动、Boss 后三步渐进重选武器、图鉴书本目录与 43 条实装文案。 | Wave 2, Wave 3 | S2 / S3 / S4 | 2 张可并行 |
| **Wave 5：全链路回归与条件收尾** | **T5-1** 阶段 7 全量回归与打包验真：S1 到 S4 全跑、18 份旧档升级实测、Windows `<= 90 MB` 与 Android `<= 55 MB` APK 体积实测、无头退出资源泄漏检查（`R6-4`）；<br>**T5-2（条件项）** 节点 23 四角色 `alternate` 换装图集（参考草图到位后启动）。 | Wave 4 | S1 到 S4 | T5-1 串行关单；T5-2 条件触发 |

### 2. G5 必须写进 Ticket 的 4 条硬规则

1. **热点文件写所有权隔离（防止 Worktree 合并冲突）**
   - 严禁让 Wave 3 的 4 个并行 Ticket 同时修改同一个 `enemy.gd` 大 `match` 分支或同一个 `enemy_wave_catalog.gd`。必须在 `T0-2` 中先将敌人行为配置与波次定义按层拆分为独立模块（如 `l1`、`l2a`、`l2b`、`l3` 四个注册表/策略文件），Wave 3 每张 Ticket 仅写入本层文件。
   - 对于 `codex_entries.json`、`data/art_spec.json`、`data/audio_spec.json` 等全局清单文件，要么在 Wave 0 一次性预埋全部 43 敌人与 13 首 BGM 的结构化条目（标记 `implemented: false`）或拆分子文件脚本合表，要么在 Ticket 依赖图中明确标注修改同一清单文件的任务为串行合入。
2. **每张 Ticket 强制绑定对应的 S1 到 S4 最小验收命令**
   - Wave 3 每张敌人 Ticket 必须绑定 **S1 战斗房间** 自动化测试：验证本层全部敌人可正常实例化、出招不报错、命中受击有反馈、死亡后无残留节点或孤立计时器。
   - `T0-3` 与 `T5-1` 必须绑定 **S2 完整对局** 与 G3 确定的 18 份合成旧档升级用例，确保 `meta v2 -> v3` 迁移与旧局续跑零回归。
   - `T1-2` 与 `T2-2` 必须绑定 **S3 UI 与输入** 检查：在 `640x360` 截图下验证三套主题对比度及触控热区外方向箭头不遮挡 `(417, 258)` 弹幕核心。
   - `T0-1`、`T1-3`、`T4-1` 必须绑定 **S4 音频与资源交付** 检查：验证 Ogg/WAV 预算门禁、`audio_manifest.json` 完整性及高并发 SFX 不削波。
3. **把人工验收闸门显式写入 DoD（Definition of Done）**
   - 自动化脚本可以拦截尺寸、色板、对比度、循环标记与体积，但无法替代实机审美与手感判断。
   - 必须在 **Wave 1 收口后**（1 角色 + 1 房间主题 + 3 套 UI + 首批 3 首 BGM）与 **T3-4 合入前**（守望者三人组 8 帧错峰实机体感）设置显式人工签收步骤，确认视听与手感口径后再放开后续大批量量产。
4. **前置清理两项历史遗留项（`R6-3` 与 `R6-4`）**
   - **`R6-3`**（`dispatch_worker.py` 的 `.git/index.lock` 并发保护）：必须在进入 Wave 3 四路并行 worktree 之前完成，建议直接纳入 Wave 0。
   - **`R6-4`**（Godot 无头退出时的 4 处既有资源残留告警）：Spec Testing Decisions 第 4 条已纳入跟踪，建议在 `T0-2` 或首批资源大量入库前查清，避免后续新增 43 个图集与 13 路音频流后，真正的内存泄漏被既有退出告警掩盖。
