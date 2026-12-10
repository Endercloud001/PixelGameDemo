# 双端美术协作与离线烘焙管线指南

本文档定义本项目在 **Gemini 网页对话（美术导演与工具作者）** 与 **本地 Agent 体系（确定性美术工厂与引擎集成者）** 之间的分工边界、闭环协作流程、四大类资产生产规范，以及 `zoom = Vector2(1, 1)` 世界坐标 `×2` 迁移清单。

所有机器可校验的画布、锚点、动画与体积上限以 [`data/art_spec.json`](../../data/art_spec.json) 为唯一事实来源。


> **原型状态与美学定案前置闸门**：当前分支中已入库的猫娘离线图集与奇美拉 Boss 部件图集均属于**结构验证原型（`prototype_structural_only`）**，仅用于验证 `640×360 @ zoom=1` 比例、脚底锚点、武器/部件解耦、多判定框与 APK 预算，不代表最终视觉定案。所有敌人、场景主题与 UI 的正式外观，必须在后续专门的美术定案访谈中与用户逐一细化风格与形象后再进入正式生产。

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
- **身体层与 4 武器层解耦**：长剑（`longsword`）、双刀（`dual_blades`）、弓（`bow`）、法杖（`staff`）不重复烘焙 4 套全身图，而是输出独立的 `catgirl_weapons_96_sheet.png` 并通过元数据中的手部锚点叠加，彻底消除 4× 包体膨胀。
- **动作清单（27 帧）**：`idle`（3 帧含眨眼）、`run`（6 帧双骨窄胯跑姿）、`stop`（3 帧后仰急停+扬尘）、`attack`（4 帧蓄力/涂抹/残影/收招）、`jump`（6 帧含二段跳气环）、`land`（3 帧落地压低与回弹）、`hurt`（3 帧缩肩受击与控制恢复）、`knockback`（4 帧空中翻滚与接地滑停）。

### 2. 敌人与巨型 Boss
- **常规杂兵（`chaser` / `plant`，`64×64` ~ `96×96`）**：与主角同法，单张锚点图 + 轻量离线烘焙（8–12 帧），单怪图集 `≤ 18 KB`。
- **精英怪（`elite`，`128×128`）**：精简关键帧（10–14 帧）或 3 部件拼装，单怪 `≤ 28 KB`。
- **巨型怪与 Boss（`chimera_boss` 等，`192×192` ~ `256×256`）**：
  - 统一采用 **部件拆分图集 + 整数像素平移关键帧 + 局部涂抹帧**；
  - 脚底中点 `(0, 0)` 为根节点锚点；
  - 接触框（`contact_box`）、受击框（`hurtbox`，支持多部位）与攻击框（`attack_box`）独立配置；
  - 复用 `scripts/actors/enemy_visual.gdshader` 实现受击白闪、灰度冻结与二阶段描边换色（`phase2_outline_color`）。

### 3. 场景主题（`RoomTheme`：`default` / `fantasy_beast` / `robot`）
- 保持 3 套主题共享完全相同的物理碰撞布局（地板厚 `32px`，单向平台厚 `12px`）。
- 每套主题由一张紧凑的 `16×16` / `32×32` 索引色 TileSet 图集 + 2 层纯色/低饱和远景视差条带构成，单主题预算 `≤ 25 KB`。

### 4. UI 与图标（`640×360` + `ChillBitmap 16px`）
- 统一收编为 `ui_atlas.png`（九宫格边框、按钮、血条、契约卡底板，预算 `≤ 25 KB`）与 `icons_16x16.png`（武器、印记、补给品与状态图标，预算 `≤ 20 KB`）。

## 四、APK 美术字节预算分配（硬上限 ≤ 350 KB）

依据 [ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md) 实测，Android 双 ABI debug APK 距 `55,000,000 B` 硬门禁剩余约 `576 KB`。全部 PNG 须经索引色调色板压缩（`quantize` / 8-bit Palette PNG + `optimize=True`），配额如下：

| 资产分类 | 数量规划 | 单项上限 | 小计上限 |
|---|---|---|---|
| 可操作角色（主体 + 4 武器层） | 初始 1 名 + 预留 1 名 | 主体 `≤ 30 KB` + 武器 `≤ 12 KB` | `84 KB` |
| 常规杂兵与精英怪 | 6–8 种 | `15–28 KB` | `110 KB` |
| 巨型 Boss（部件图集） | 3 名（每层 1 名） | `≤ 40 KB` | `120 KB` |
| 场景主题 TileSet 与装饰 | 3 套 `RoomTheme` | `≤ 25 KB`（精简可压至 `15 KB`） | `75 KB`（可与杂兵动态调剂，总和硬顶 `350 KB`） |
| UI 九宫格图集与 16×16 图标 | 全套 | `UI ≤ 25 KB` + `图标 ≤ 20 KB` | `45 KB` |
| **全量美术硬上限** | — | — | **`≤ 350 KB`（保留 `≥ 220 KB` 安全余量）** |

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

## 五、世界坐标 `×2` 迁移清单（`zoom = 2` → `zoom = 1`）

当阶段 7 正式将呈现层切入 `96×96` 角色与 `1:1` 像素世界时，本地 Agent 按下表执行一次性原子迁移并同步更新无头测试断言：

| 模块与文件 | 现行值（`320×180` 世界，`zoom=2`） | 迁移目标值（`640×360` 世界，`zoom=1`） | 说明 |
|---|---|---|---|
| `scenes/rooms/room_01.tscn` Camera | `zoom = Vector2(2, 2)`, `pos = (160, 90)` | `zoom = Vector2(1, 1)`, `pos = (320, 180)` | 世界与视口 1:1 对齐 |
| `scenes/rooms/room_01.tscn` 房间/地板 | 背景 `640×180`，地板 `(320, 172)` 尺寸 `640×16` | 背景 `1280×360`，地板 `(640, 344)` 尺寸 `1280×32` | 净空高度 `288px`（扣 HUD `40px` 与地板 `32px`） |
| `scenes/rooms/room_01.tscn` 墙体/平台 | 墙厚 `8`，平台 `(140, 125)` 尺寸 `72×6` | 墙厚 `16`，平台 `(280, 250)` 尺寸 `144×12` | 比例完全等价 |
| `scripts/camera/follow_camera.gd` | `DEADZONE=24`, `MIN_X=160`, `MAX_X=480`, `FIXED_Y=90` | `DEADZONE=48`, `MIN_X=320`, `MAX_X=960`, `FIXED_Y=180` | Boss 房可放宽 `MAX_X` 至 `1280` |
| `scripts/actors/player.gd` 物理常量 | `MAX_SPEED=80`, `ACCEL=800`, `DECEL=1200`, `JUMP=300`, `RISE_G=900`, `FALL_G=1350`, `MAX_FALL=400`, `KB=120` | 全部空间速度与加速度 `×2`（`160 / 1600 / 2400 / 600 / 1800 / 2700 / 800 / 240`） | 滞空帧数不变，跳跃高度精确 `×2`，手感零漂移 |
| `scripts/actors/player.gd` 碰撞盒 | `BODY_BASE_BOX = Rect2(-8, -14, 16, 28)` | `Rect2(-16, -56, 32, 56)`（脚底锚点 `(0, 0)`） | 贴合 `96×96` 角色核心躯干 |
| `scripts/actors/enemy.gd` 与 `enemy_profile.gd` | 单矩形 `body_size` 兼做接触框与受击框 | 脚底锚点 + `contact_box` / `hurtbox_rects` / `attack_box` 解耦 | 防止大怪翅膀/留白误伤玩家 |
