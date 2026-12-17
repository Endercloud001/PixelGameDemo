# 阶段 7 前必须澄清的文档与前提冲突

本文整理自 `Endercloud001/PixelGameDemo`（`main@6c8d620`）的文档与脚本交叉核对。这些冲突不能靠程序单方面假设解决，建议在阶段 7 G1 访谈（`/grill-with-docs`）中逐项拍板并同步更新对应 ADR、规格或 JSON 契约。

## 冲突 1：`data/art_spec.json` 350 KB 总预算与阶段 7 全名录算术矛盾

### 证据与算术核验

- **现行硬门禁**：`data/art_spec.json:103` 规定 `apk_art_budget.total_art_budget_bytes = 358400`（350 KB），`scripts/tools/check_art_budget.py:139-149` 会累加 `assets/sprites/` 下全部 `.png` 字节数，超过 1 字节即返回退出码 1。
- **历史来源**：`docs/ADRs/0008-art-pipeline-96px-and-modular-boss.md:11` 记录该 350 KB 上限制定于旧整包 55 MB 门禁仅剩 576 KB 余量的时期。此后 `docs/ADRs/0009-game-content-budget.md` 已废止旧整包门禁，改为按游戏内容计量（Windows `≤ 90,000,000 B`，Android `≤ 55,000,000 B`），且音频总预算已放宽至 `≤ 10,000,000 B`（10 MB）。
- **当前已用与阶段 7 估算对比**：

| 资产类别 | 阶段 7 目标数量（`docs/art_bible.md`） | 单项上限（`data/art_spec.json`） | 当前实测样本 | 保守估算合计 |
| :--- | :--- | :--- | :--- | :--- |
| 可玩角色（主体 + 武器） | 4 角色主体 + 4 武器层 | 主体 `≤ 30 KB` / 武器 `≤ 12 KB` | 单猫娘主体 `20.1 KB` + 武器 `12.3 KB` + 锚点 `7.9 KB` | `90 KB` 至 `140 KB` |
| 普通敌人 | 27 种（7+7+7+6） | `≤ 18 KB` / 只 | 2 帧占位 `fern_beetle` 占 `1.3 KB`（完整动作约 10 至 20 帧） | `160 KB` 至 `280 KB` |
| 精英敌人 | 12 种（3+3+3+3） | `≤ 28 KB` / 只 | 暂无正式样本 | `120 KB` 至 `220 KB` |
| 巨型与贴墙 Boss | 4 场（含 L2B 主机与 L3 三人组） | 巨型 `≤ 40 KB` / 贴墙 `≤ 48 KB` | 灰盒 `chimera_boss` 占 `4.9 KB` | `80 KB` 至 `160 KB` |
| 场景瓦片与远景背景 | 5 套主题（L1/L2A/L2B/L2B Boss/L3） | 瓦片 `≤ 25 KB` / 主题 | 3 套灰盒瓦片各 `1.1 KB` | `80 KB` 至 `180 KB` |
| **合计** | **全量精灵与场景** | **现行总上限 `350 KB`** | **当前 8 文件已占 `49.8 KB`（13.88%）** | **`530 KB` 至 `980 KB+`** |

此外，`assets/sprites/player/catgirl_anchor_96.png`（`7.9 KB`）目前放在运行时目录 `assets/sprites/` 下，也会被 `check_art_budget.py` 计入总预算；正式生产时应明确母版锚点图是否只留 `art_work/` 不进随包目录。

### 需要 G1 拍板的选项

- **选项 A（推荐）**：基于 `ADR-0009` 修订 `ADR-0008` 与 `data/art_spec.json`，保留单资产上限（防止单个图集失控），将 `total_art_budget_bytes` 上调至与全名录匹配的现实区间（例如 `1,500,000 B` 或 `2,000,000 B`），同时把纯参考母版锚点图移出 `assets/sprites/`。
- **选项 B**：坚持 350 KB 总上限，但必须同步缩减阶段 7 资产规模（例如同家族敌人共用骨架/换色板、压缩帧数或延后部分敌群至后续版本）。

## 冲突 2：39 种敌群与 4 Boss 名录同现有行为骨架的映射边界未明确

### 证据与现状

- `docs/plans/game_development_roadmap.md:269` 已将此列为阶段 7 迷雾。
- `scripts/actors/enemy_wave_catalog.gd:46-288` 当前仅实现了 3 家族 × 3 角色（`chase` / `ranged` / `elite`）+ 2 个直接战斗 Boss，均复用 `Enemy.KIND_CHASER`、`KIND_PLANT`、`KIND_ELITE`、`KIND_CHIMERA_BOSS` 四种行为骨架；`data/meta/codex_entries.json` 当前也只有 16 条敌人图鉴。
- `docs/art_bible.md` 定案的正式敌群为 27 普通 + 12 精英 + 4 Boss（含 L1 兽孔奇美拉、L2A 羽蛇神、L2B 粗野重工中央主机三批召唤战、L3 守望者三人组协同考校），且明确要求“攻击方式与阶位完全解耦”。

### 需要 G1 拍板的事项

1. **建立 43 个敌人/Boss 的最小映射表**：逐一标明哪些敌人直接复用既有 4 种 `Enemy.KIND_*`（仅换 `sprite_meta` 与参数），哪些需要在阶段 7 新增独立攻击模式/弹幕脚本。
2. **锁定 L3「守望者」三人组的工程形态**：
   - **方案 1（多实体复用）**：参考 `robot_boss_encounter.gd` 的多实体编排模式，同时或轮换生成剑士、法师、游侠 3 个 `Enemy` 实例共享 Boss 血条/阶段切换。
   - **方案 2（单 Boss 状态机）**：单主体切换三组部件或轮替招式。
   - 需在制作 L3 Boss 美术前确定方案，因为两种方案对图集规格（3 套 `96×96` 或 `128×128` 精灵表 vs 1 套 `ModularRigController` 图集）完全不同。
3. **明确图鉴 `codex_entries.json` 扩容范围**：确认阶段 7 是否将图鉴从现有 16 条同步扩充至全量 43 条，以及新增文本对 `ChillBitmap 16px` 字库子集与存档兼容性的影响。

## 冲突 3：多角色与异色皮肤的资产口径未在 `art_spec.json` 对齐

### 证据与现状

- `docs/characters_and_npcs.md` 与 `docs/plans/game_development_roadmap.md:204` 要求 4 名主角（赫默、莉娜、诺希斯、露米）共用 `96×96` 躯干骨架，用耳尾、饰件和 10 到 14 色调色板区分，科技树节点 23 解锁各角色的异色皮肤（`alternate`）。
- 现有 `scripts/art/character_skin_catalog.gd:4-20` 仅通过 `self_modulate` 实现临时染色，而 `data/art_spec.json` 仍只有单个 `player_catgirl` 条目。

### 需要 G1 拍板的事项

1. 4 名主角的 `alternate` 皮肤在阶段 7 采用“独立烘焙索引色 PNG（不同调色板，零运行时 Shader 复杂度）”还是“着色器调色板映射（Palette Swap Shader，省包体但需 Compatibility 渲染器验证）”。
2. 四把武器叠层图集（`catgirl_weapons_96_sheet.png`）是否为 4 名主角完全复用同一张武器表（依赖统一握持锚点），还是按角色单独出图。

## 冲突 4：BGM 外部来源与 `bgm_registry` 验收边界

### 证据与现状

- `data/audio_spec.json:103` 中 `bgm_registry` 目前为空数组 `[]`。
- `AGENTS.md` 明确红线：`earshot` 不用于生成 BGM，BGM 由外部作曲、DAW 或 CC0 曲库产出，`earshot measure` 仅负责响度、频谱与循环缝质检；`scripts/tools/check_audio_budget.py:82-85` 按 IMA ADPCM 1/4 压缩比估算 BGM 预算（`≤ 8,000,000 B`）。

### 需要 G1 拍板的事项

1. 10 首核心循环 BGM 与节点 24 解锁的 2 到 3 首变奏曲目，采用“先接入 CC0 合规过渡曲库跑通切歌与包体实测，再逐首替换定制曲”还是“一次性等全曲目就绪”。
2. 明确每首外部 BGM 写入 `assets/CREDITS.json` 的许可校验字段，避免带入非 CC0 或商用受限曲目。

## 冲突 5：阶段 7 验收口径中的真机与小屏 UI 基准

- `docs/retro/retro_#124-#133_stage6_meta_progression.md:26,108` 记录阶段 6 未连接物理 Android 真机，`surfaceflinger_fps` 与 `TOTAL PSS` 为空（`R6-5`）。
- 进入阶段 7 前需确认：三套 UI 主题（羊皮星图手记、清透暖木绘本、极简暗夜金线）的默认主题是否锁定为 `theme_c`（`scripts/ui/ui_theme_catalog.gd:6`），以及阶段 7 签收时是否将“物理 Android 真机实测 + 三套主题 640×360 可读性截图复核”列为硬门禁。
