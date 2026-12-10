# 阶段 5（内容广度，Issues `#93–#104`）G8 复盘

- **阶段起点基线**：`90c2d5e8b4f566fe4410e8ad8bc29ffc56738e62`
- **收口验收候选**：`baf10ffa5bdbd8c0b968c4dffc1699c64bdc96ff`（`#93–#103` 共 11 张切片全经 Standards + Spec 双轴评审与 CI 合入，`#104` 随本收口 PR 关单）
- **归档入口**：[`../archived/stage-5/`](../archived/stage-5/) · **架构决策**：[ADR-0007](../ADRs/0007-stage5-content-breadth-architecture.md)

## 1. 本阶段核心交付与关键事实

- **类别 A（敌人、二层变体与三 Boss，`#93–#96`）**：落地 `EnemyProfile` 配置接缝、`RoomTheme` 二层 `route.variant` 共享地形主题切换、A+B 组合冲锋预警、二/三层三大家族（`fantasy_beast`、`robot`、`humanoid`）波次、二层机器人无敌电脑三批召唤 Boss（110 HP + 刷批 96 px 玩家安全距离）、二层幻想 Boss 与三层类人 Boss。
- **类别 B（分层事件与首批 5 款小游戏，`#97–#99`）**：保留 12 条旧共享事件与 `schema_version = 2` 原子提交，落地 `O(N)` 6 区间可达历史防卡校验、40 G 现金双限预显与独立种子 36 G 契约三选一，交付记忆翻牌、21 点、扫雷、三列堆叠排序、4×5 华容道全部 5 款小游戏。
- **类别 C（四武器印记池扩充，`#100–#102`）**：冻结阶段 4 96 行对位与 `0.8` / `[16, 24]` 折算规则，扩充 6 条通用契约与 8 条四武器机制（每武器至少两条可区分构筑路线，含 4 武器稀有范围对位组与史诗 `null` 盈余单屏转换）。
- **类别 D（平衡复查与双端收口，`#103–#104`）**：`tests/balance_runner.gd` 代理升级至 22 个生产指纹并覆盖阶段 5 波次/三 Boss/八机制；500 样本复查证实 **36/36 套利全通过（最高 `0.987096`）**，但 **72 方向仍有 47/72 越出 `0.90–1.10`**（单因素对照证实源于基础武器 DPS 与转换结构），按诚实口径 **`#88` 保持打开**。
- **双端与真机实测（候选 `baf10ffa`）**：
  - 干净工作树全量测试通过（69 套件 / 797 用例 / 0 失败，`evidence_guard.py --verify-manifest` PASS）。
  - Windows 正式导出与烟测 PASS（85.32 MB ≤ 90 MB）；Android debug APK 导出与校验 PASS（54.66 MB ≤ 55 MB，余量 336 KB）。
  - CI Android API 34 模拟器 24 节点全通（12/12 战斗 + 双次 `am force-stop` + 三武器切换，PSS 峰值 220.2 MB）。
  - 真机 Redmi K50（`22041211AC`，Android 14 API 34，同候选 APK `ac5fb36d...`）：实机战斗 `surfaceflinger_fps` **min 58 / avg 60.46 FPS**（33 完整秒，≥ 45 FPS PASS）；`--heavy-load` 满负载 **PASS**（61 FPS，`max_in_window_pss = 213.6 MB ≤ 250 MB`）。

---

## 2. 重复踩坑与固化改进（从阶段 6 起生效）

| 编号 | 本阶段反复出现的问题 | 根因 | 固化为检查 / 规则 / 下阶段动作 |
| --- | --- | --- | --- |
| **R5-1** | **Android 触屏按钮/手势缺口**（`#99` 放弃按钮不响应 `InputEventScreenTouch`、`canceled` 事件先走松手分支） | `project.godot` 设置 `pointing/emulate_mouse_from_touch=false`，仅绑 `Button.pressed` 或未在 `not event.pressed` 前拦截 `event.canceled` 会在真机失效 | 凡新增 UI 面板或交互控件，单测必须显式注入 `InputEventScreenTouch`（按下 + `canceled`）验证，并列为 Standards 轴评审必查项 |
| **R5-2** | **新战斗内容破坏 24 节点 Android 烟测**（`#93` 二层地板主题色误判、`#94` 冲锋精英未跳躲、`#95` 机器人召唤物复用野外 192 HP + 第 2 批固定坐标贴脸瞬杀 + 烟测弓射程 84 px 与起跳带 96 px 冲突） | ① 烟测脚本硬编码单一地板色与旧近距站桩阈值；② 多批召唤 Boss 未考虑玩家当前站位与总血量梯度 | ① 多批刷怪必须做玩家水平安全距离守卫（`≥ 96 px`）并加贴脸回归测试；② 修改战场视觉/敌群/Boss 时同步核对 `run_android_24_nodes.py` 探针与离线单测（已沉淀至 `test_run_android_24_nodes.py`） |
| **R5-3** | **2400×1080 真机 debug 包 `run.tscn` PSS 峰值 253.9 MB 略超 250 MB**（高出 3.9 MB） | Redmi K50 高分辨率 GL surface（66 MB）+ `libgodot_android.so` debug 符号（56 MB）+ `run.tscn` 常驻全套 UI 视图使 Native Heap 达 105 MB；而独立重负载战斗场景仅 213.6 MB | 登记为**阶段 6/7 内存治理事项**：后续新增科技树/收藏/角色资产时优先按需实例化/释放非活跃视图并复测高分真机 PSS；阶段 8 发布前核对 release 符号裁剪后的实机 PSS |
| **R5-4** | **Android APK 原始体积余量收窄至 336 KB**（54.66 MB / 55.00 MB） | 双 ABI（`arm64-v8a` + `x86_64`）官方导出模板占绝对大头，新增场景/字体/数据逐步挤压剩余空间 | 阶段 6–7 新增内容前须先评估二进制/纹理增量；阶段 7 接入正式猫角色素材与音频时提前启动路线图 D3（AAB / 分 ABI 交付或模板裁剪）评估 |
| **R5-5** | **真机无键盘通道下自动化 `adb input tap` 无法打通 24 节点战斗** | `adb shell input` 每次调用 ~300 ms 延迟无法支撑 60 Hz 实时战斗躲弹 | 明确分列口径：CI 模拟器（uinput 键盘）负责 24 节点全流程与双冷启回归，真机负责 `surfaceflinger_fps`、`--heavy-load` 满负载与手工触屏手感复验，互不替代、不混算 |
| **R5-6** | **阶段 5 新机制未导致 `#88` 换武器失衡，根因在既有基础武器 DPS 与转换结构** | 4 组单因素对照证实关掉阶段 5 全部 8 条新机制后仍有 46/72 方向越界（阶段 4 120 条子池为 41/72） | `#88` 保持打开并留作专门的武器基础数值/转换定价校准工单，不再在功能扩充阶段用局部微调强行关单 |
| **R5-7** | **并行子代理配额耗尽（DeepSeek `Insufficient Balance`）与本地工作区权限差异** | 主力模型中途余额耗尽触发 2 次 escalation | 已验证按交接优先级自动降级至 `codex / gpt-6.2-sol / medium` 并以 `--task <id> --retry-of <ctx>` 无损接续同一 worktree；后续阶段沿用该自动切换与中断接续机制 |

---

## 3. 遗留与后续入口

- **开放 Issue**：仅 `#88`（跨阶段武器平衡复查，已沉淀完整 500 样本证据）。
- **只读原型分支（`merged_into_mainline=false`）**：`origin/prototype/t5-5-telegraph@e3e296a`、`origin/prototype/d4-cat@fad574e`（以及本地 `prototype/d4-cat-v2@7f1732de` 参考图版）。
- **下一阶段入口**：阶段 6（科技树与局外成长）启动时按 `pixelgame-stage-start` 从本收口合入后的 `origin/main` 检出，并直接继承本复盘的 R5-1 至 R5-6 约束。
