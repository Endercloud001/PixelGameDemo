# 双端美术协作与离线烘焙管线指南

本文档定义本项目在 **Gemini 网页对话（美术导演与工具作者）** 与 **本地 Agent 体系（确定性美术工厂与引擎集成者）** 之间的分工边界、闭环协作流程、四大类资产生产规范，以及 `zoom = Vector2(1, 1)` 世界坐标 `×2` 的实现和回归入口。

所有机器可校验的画布、锚点、动画与体积上限以 [`data/art_spec.json`](../../data/art_spec.json) 为唯一事实来源。

使用 Agent Sprite Forge 时，按 [ASF 美术操作手册](asf_art_pipeline.md) 在 `art_work/` 制作和复核。第 5 步用 `scripts/tools/import_asf_clip.py` 桥接动作包，按实际来源在 [`assets/CREDITS.json`](../../assets/CREDITS.json) 登记第三方工具、素材和 AI 辅助记录。第 6 步先跑 `scripts/tools/check_art_quality.py` 和 `scripts/tools/check_art_budget.py`，再做引擎与双端验收。所有批次共用第四节的 PNG 总预算。

> **结构原型与正式制作**。已入库的猫娘、奇美拉和灰盒图集仍用于验证比例、锚点、判定框与字节预算。正式制作遵循[美术圣经](../art_bible.md)、[角色与 NPC](../characters_and_npcs.md)和[体验与交互](../game_experience_and_ux.md)。配置里的旧访谈提示记录原型交付时的状态。程序化生成结合手绘精修，AI 像素图只作参考，美术补缺限 CC0 并登记 `assets/CREDITS.json`。

## 一、双端职责分工与边界契约

不要把 Gemini 网页对话当成零散出图工具，也不要让本地 Agent 盲猜像素审美。双方通过**母版 PNG + 确定性离线烘焙脚本 + `data/art_spec.json` 契约**解耦协作：

| 维度 | Gemini 网页端（美术导演 / 工具作者） | 本地 Agent 体系（确定性工厂 / 引擎集成） |
|---|---|---|
| 核心产出 | 角色/怪物/场景母版锚点图、确定性 Python 烘焙脚本、部件拆解方案、视觉联系表 QA | 批量运行烘焙脚本、生成 Godot `.tscn`/`SpriteFrames`、接入玩法代码、维护 `CREDITS.json` |
| 质量把关 | 审阅像素轮廓、人体/生物运动力学、配色和谐度与 1:1 比例压迫感 | 运行自动化单测、Godot 无头测试（`scripts/run_tests.ps1`）、Android APK 门禁（`scripts/verify_android_apk.ps1`） |
| 禁止越界 | 不直接承诺远程 Git 推送或宣称已通过本地 Godot/Android 真机校验 | 不擅自篡改像素母版、不绕过 `art_spec.json` 预算门禁、不通过 `scale > 1` 放大低清贴图 |

## 二、双端闭环协作流程（6 步标准）

1. **契约先行**：新增或修改任何资产类别前，先更新 `data/art_spec.json` 中的画布尺寸、锚点、帧标签与 PNG 字节预算。
2. **母版与烘焙脚本设计（Gemini 网页端）**：围绕单一视觉锚点（Anchor PNG）编写离线烘焙脚本（位于 `scripts/tools/`），并输出索引色 PNG 图集、JSON 元数据与可视化联系表（Contact Sheet）。
3. **视觉与自动化预检（Gemini 网页端）**：在沙箱内运行对应 `scripts/tools/test_bake_*.py`，校验头部/部件像素完整性、帧唯一性、字节预算达标，并肉眼复核渲染出的联系表 PNG。
4. **受控交付（Git Worktree / Bundle / Zip）**：以清晰中文提交记录打包分支（`.bundle` 或文件归档），附带明确合入与验证指令交回本地仓库。
5. **本地导入与引擎接线（本地 Agent）**：在本地仓库拉取分支或开工作树，运行离线烘焙脚本复现产物，按元数据配置 `AnimatedSprite2D` / `AnimationPlayer` 与碰撞框。
6. **全链门禁验收（本地 Agent）**：依次执行 Python 离线单测、`scripts/run_tests.ps1`、`scripts/verify_android_apk.ps1` 及实机/模拟器视觉抽检；若发现动作手感或画面问题，截图回传 Gemini 网页端进入下一轮微调。

## 三、四大类美术资产生产架构

### 1. 可操作角色（以猫娘 `96×96` 为样板）
- **单锚点驱动**：以 `assets/sprites/player/catgirl_anchor_96.png`（`96×96`）为不可破坏母版，通过 `scripts/tools/bake_catgirl_sheet.py` 确定性烘焙 8 组动作 27 帧。
- **身体层与 4 武器层解耦**：长剑（`longsword`）、双刃（`dual_blades`）、弓（`bow`）、法杖（`staff`）不重复烘焙 4 套全身图，而是输出独立的 `catgirl_weapons_96_sheet.png` 并通过元数据中的手部锚点叠加，彻底消除 4× 包体膨胀。
- **动作清单（27 帧）**：`idle`（3 帧含眨眼）、`run`（6 帧双骨窄胯跑姿）、`stop`（3 帧后仰急停+扬尘）、`attack`（4 帧蓄力/涂抹/残影/收招）、`jump`（6 帧含二段跳气环）、`land`（3 帧落地压低与回弹）、`hurt`（3 帧缩肩受击与控制恢复）、`knockback`（4 帧空中翻滚与接地滑停）。

### 2. 敌人与巨型 Boss
- **常规杂兵（`chaser` / `plant`，`64×64` ~ `96×96`）**：与主角同法，单张锚点图 + 轻量离线烘焙（8–12 帧），单怪图集 `≤ 18 KB`。
- **精英怪（`elite`，`128×128`）**：精简关键帧（10–14 帧）或 3 部件拼装，单怪 `≤ 28 KB`。
- **巨型怪与 Boss（`chimera_boss` 等，`192×192` ~ `256×256`）**：
  - 统一采用 **部件拆分图集 + 整数像素平移关键帧 + 局部涂抹帧**；
  - 脚底中点 `(0, 0)` 为根节点锚点；
  - 接触框（`contact_box`）、受击框（`hurtbox`，支持多部位）与攻击框（`attack_box`）独立配置；
  - 复用 `scripts/actors/enemy_visual.gdshader` 实现受击白闪、灰度冻结与二阶段描边换色（`phase2_outline_color`）。

### 3. 场景主题
- 当前三套灰盒为 `default`、`fantasy_beast`、`robot`。正式场景分 L1 远古林海、L2A 巴洛克宫殿、L2B 封闭实验室和 L3 跨时代古城。实验室不得露天，Boss 房切换为粗野重工机房。L2A 与 L2B 共享物理碰撞布局（地板厚 `32px`，单向平台厚 `12px`）。
- 每套主题由一张紧凑的 `16×16` / `32×32` 索引色 TileSet 图集 + 2 层纯色/低饱和远景视差条带构成，单主题预算 `≤ 25 KB`。

### 4. UI 与图标（`640×360` + `ChillBitmap 16px`）
- 三套 UI 风格共用布局、九宫格尺寸和字体，仅切换 Theme、轻量图标与边框。HUD 顶部 40px 显示数字生命、古币、武器、八节点图标与暂停入口。
- 统一收编为 `ui_atlas.png`（九宫格边框、按钮、生命图标、契约卡底板，预算 `≤ 25 KB`）与 `icons_16x16.png`（武器、印记、补给品与状态图标，预算 `≤ 20 KB`）。

## 四、美术 PNG 字节预算分配

[阶段 7 G1 Q5](../grilling/2026-12-17-stage7-grilling.md) 已确定 `assets/sprites/` 下的 PNG 合计须 ≤2,000,000 B。估算计入四套默认服饰与四套完整第二服饰。

美术 PNG 预算独立校验。按 [ADR-0009](../ADRs/0009-game-content-budget.md) 另测双端游戏内容增量，旧 APK 整包余量已失效。全部 PNG 采用索引色调色板压缩。下表按正式名录列单项上限，各类资产同时受单项和总额约束。

| 资产 | 设计数量 | 单项上限 |
|---|---|---|
| 可玩角色 | 4 人共用骨架，每人两套完整服饰，武器层独立 | 主体 ≤30 KB，四武器层 ≤12 KB |
| 普通与精英 | 27 种普通、12 种精英 | 普通 ≤18 KB/种，精英 ≤28 KB/种 |
| Boss | 4 场遭遇，L3 为三人组 | 巨型部件图集 ≤40 KB/只，L2B 贴墙主机 ≤48 KB |
| 场景 | 4 套主题，另有 L2B 机房切换 | ≤25 KB/主题 |
| UI | 3 套风格共用几何尺寸 | UI 图集 ≤25 KB，图标 ≤20 KB |

仅普通与精英若全部用满就达 822 KB（27×18 + 12×28）。制作时先测共享部件、换色与差分图集的实际占用，逐批核对全量上限。

新增敌人精灵时，在 `data/art_spec.json` 的 `enemy_sprites` 下按敌人 ID 登记。ID 使用小写英文字母、数字或下划线。普通敌人的 `tier` 为 `regular_enemy`，精英怪为 `elite_enemy`。将该敌人随项目交付的所有 PNG（整张图集、分层图或部件）放在 `assets/sprites/enemies/<tier>/<id>/`，可用子目录。登记路径从仓库根目录写起，使用 `/` 与小写 `.png` 扩展名。示例中的占位 ID 与路径随实际交付替换。

```json
{
  "enemy_sprites": {
    "example_guard": {
      "tier": "elite_enemy",
      "pngs": [
        "assets/sprites/enemies/elite_enemy/example_guard/body.png",
        "assets/sprites/enemies/elite_enemy/example_guard/parts/claw.png"
      ]
    }
  }
}
```

`python -B scripts/tools/check_art_budget.py` 按敌人 ID 累加各 PNG 的原始文件字节，普通敌人每只最多 **18,432 B**，精英怪每只最多 **28,672 B**。缺件、重复登记、目录和类别不符或敌人素材目录里出现漏登记的 PNG，都会使检查失败。几何占位等没有 PNG 的敌人无需登记。Boss 图集继续登记在 `boss_prototypes`，放在普通和精英类别目录之外。精灵总额仍按 `assets/sprites/` 下的 PNG 文件计量。

## 五、2× 战斗房实现与回归

[PR #118](https://github.com/Endercloud001/PixelGameDemo/pull/118) 已将 `RunController` 的战斗房接入 [`room_01_scale2x.tscn`](../../scenes/rooms/room_01_scale2x.tscn)。该场景为 `1280×360`，相机 `zoom = Vector2(1, 1)`，地板顶面 `y = 328`。玩家主体和武器精灵以脚底对齐地面，碰撞盒相对玩家节点为 `Rect2(-16, -42, 32, 56)`，底边保持在节点下方 14 px。

[`WorldScale2x`](../../scripts/rooms/world_scale_2x.gd) 根据 1× 基准映射速度、重力、判定框和相机范围。[`room_01.tscn`](../../scenes/rooms/room_01.tscn) 保留为 1× 回归场景，可用 `python -B scripts/tools/audit_world_scale_2x.py` 核对旧基准的比例映射。实际 2× 场景、武器切换与多判定框由 [`test_room_scale_2x.gd`](../../tests/test_room_scale_2x.gd) 和 [`test_enemy_profile.gd`](../../tests/test_enemy_profile.gd) 验证。
