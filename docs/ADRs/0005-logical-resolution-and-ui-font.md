# ADR-0005：逻辑分辨率升级至 640×360 与单字库 16px 点阵中文方案

- 状态：已采纳（经阶段 3.5 一手调研、双端并排原型 `prototype/ui-clarity@0615e82` 实测及用户拍板定稿）
- 影响范围：`project.godot` 显示与缩放配置、`FollowCamera` 世界缩放、全局 UI 字体与裁剪工具链、全部 UI 视图/HUD/触控/调试面板布局、战中伤害飘字、`run_android_24_nodes.py` 坐标映射与离线/无头测试
- 关联：[ADR-0001 引擎选型](0001-engine-choice.md)、[ADR-0002 包体大小的分口径目标](0002-package-size-metrics.md)、[阶段 3.5 技术调研](../research/ui_resolution_and_clarity_survey.md)、[阶段 3.5 访谈拍板纪要](../grilling/2026-12-09-phase3.5-resolution-grilling.md)、原型分支 `prototype/ui-clarity@0615e82e775a8ac8ab749f1665af1e060cc03d55`（`docs/prototypes/ui_clarity_findings.md`）

## 背景

项目早期在 `project.godot` 中采用 `320×180` 逻辑视口、`viewport` 拉伸与 `integer` 整数缩放，搭配 `Fusion Pixel 10px / 8px` 子集字库（合计占 APK `401,174 B`）。在阶段 3 实机体验中，用户在 `8px`/`10px` 像素网格下观察到商店、契约、事件与触屏设置中的复杂汉字笔画严重粘连成块，难以辨认。

按路线图 §10 规则，重开 §5 已定分辨率规则须先具备实测证据并经用户明确同意。阶段 3.5 先后完成 Godot 4.3 `gl_compatibility` 一手技术调研与仓库级波及面盘点，并在独立原型分支 `prototype/ui-clarity@0615e82` 上构建了四组可一键切换的并排对照原型（`P0` 原版、`P1` `640×360`+寒蝉点阵体 16px、`P2` `640×360`+Noto Sans SC、`P3` `320×180` `canvas_items`+Noto Sans SC），在 Windows（`1280×720`）与 MuMu 12 Android（`1920×1080`）完成双端截图、FPS/PSS 与 `.fontdata`/APK 字节实测。用户审阅四张 2×2 拼图后正式拍板采纳 **P1 方案**。

## 决策

1. **逻辑视口与缩放管线**：
   - 将 `project.godot` 逻辑分辨率由 `320×180` 升级为 **`640×360`**，桌面默认窗口由 `960×540` 升级为 **`1280×720`**（`2×` 整数倍）；
   - 保持 `window/stretch/mode="viewport"`、`aspect="keep"`、`scale_mode="integer"` 与 `default_texture_filter=0`（Nearest）不变，确保 `720p`（`2×`）、`1080p`（`3×`）、`2400×1080`（`3×`）与 `1440p`（`4×`）均维持与原版一致的整数倍缩放与黑边率，且不引入 `SubViewport` 离屏 FBO 开销。

2. **像素世界与美术比例保持不变（`Camera2D.zoom = Vector2(2, 2)`）**：
   - 战斗房间相机 `FollowCamera` 设置 `zoom = Vector2(2, 2)`，使 `640×360` 视口精确覆盖原有的 `320×180` 世界空间；
   - 现有房间尺寸（`640×180`）、相机边界（`[160, 480]`、`Y=90`）、`48×48` 角色画布（呈 `96×96` 逻辑像素，占屏高仍为 `26.7%`）、碰撞体与攻击判定框全部保持原规格不变，每个世界像素严格对应 `2×2` 视口像素。

3. **单字库 16px 点阵中文替换旧字库**：
   - 彻底移除旧 `fusion-pixel-10px-ui.ttf` 与 `fusion-pixel-8px-ui.ttf`（共占 APK `401,174 B`）；
   - 统一采用开源 **寒蝉点阵体 16px（ChillBitmap `v2.502`，SIL OFL 1.1）**，按 `subset_ui_font.py` 同口径（GB2312 一级 `3,755` 字 + 运行时字符集，共 `3,873` 字符）子集化并随库保留完整 `OFL` 许可文本；导入设置关闭抗锯齿（`antialiasing=0`）、关闭 `MSDF`、关闭次像素定位与系统字体回退；
   - 原型实测该单字库在 APK 中压缩占用 `347,587 B`，替换旧字库后预计**净减约 `53,587 B`**，将双 ABI debug APK 距 `55,000,000 B` 硬门禁的余量从 `522,699 B` 扩大至约 `576,286 B`。

4. **视觉层级、UI 迁移与边缘文字全量收口**：
   - **字号与层级**：正文与卡片统一使用 `ChillBitmap 16px`（`font_size=16`），标题与重点文案通过配色配合 `1px` 像素投影或描边增强层次感，不额外引入第二份字体；
   - **UI 迁移策略**：现有 UI 视图（`TitleView`、`SaveSlotView`、`SaveMenuView`、`RouteView`、`ShopView`、`RestView`、`EventView`、`ContractView`、`NodeOptionView`、`WeaponReselectView`、`RunController` 结算/消息层）、`HealthHud`、`TouchControls` 布局（`.tres`）均按 `640×360` 等比 `2×` 迁移，并顺带微调商店、事件、存档等卡片的内边距与文字留白，消除截断；
   - **边缘文字一并收编**：战中伤害飘字（`damage_number.gd`）、`TouchSettings`、`BuildLabel` 与 `FeelPanel` 一并收编至 `ChillBitmap` 体系并保持整数像素对齐，消除世界与 UI 之间的字体风格割裂。

5. **测试与取证链同步演进**：
   - 更新 `test_project_config.gd`、`test_ui_font_coverage.gd`、`test_run_flow.gd` 及 UI 越界测试至 `640×360` 与单字库口径；
   - 复用 `scripts/tools/run_android_24_nodes.py` 的 `ViewportMapping` 整数缩放公式，将逻辑视口常量更新为 `640×360` 并同步更新探针/点击坐标及离线单测 `test_run_android_24_nodes.py`。

## 理由

1. **清晰度与像素风的平衡最优**：原型双端 2×2 拼图证实，寒蝉点阵体 16px 将原版粘连成块的复杂汉字（「暴击概率」「锁血保护」「受击无敌」「触屏设置」）全部拆清，且硬像素边缘与 `48×48` 像素角色及 UI 边框风格高度统一。
2. **包体更省而非更紧**：单字库替换预计净省约 `53.6 KB`，反观 `Noto Sans SC`（`P2/P3`）会额外消耗约 `492 KB`，把 APK 余量压到仅剩约 `30 KB` 的危险边缘。
3. **性能与架构改动可控**：原型在 MuMu 12（`1920×1080`）上实测 `60 / 60 / 60 FPS`、PSS `197.4 MB`，无 `SubViewport` FBO 开销与多点触控透传风险，也不破坏 `room_01.tscn` 独立启动手感调试。

## 代价与风险

- **UI 与测试迁移面较广**：全部 UI 场景/脚本的硬编码 `320×180` 坐标、触控 `.tres` 布局及 24 节点取证探针需整体迁至 `640×360`，必须在步骤 4 通过全套无头测试、Windows 导出烟测、Android APK `≤ 55 MB` 门禁与 24 节点实测闭环验证。
- **动态 mixels 与异形屏复核**：原型验证了 16:9 定格画面，战斗中相机/角色移动的逐帧整数对齐以及 20:9 异形屏下的触控布局需在步骤 4 实机验证中复查。
- **900p 屏幕留边率**：`1600×900` 屏幕下 `640×360` 整数缩放为 `2×`（`1280×720`，留边 `36%`），属于 `viewport + integer` 模式下的已知取舍；主流 `720p`/`1080p`/`2400×1080`/`1440p` 均无新增留边。

## 被否决的方案

| 方案 | 否决理由 |
|---|---|
| `P0`：维持 `320×180` + `Fusion Pixel 8/10px` | 复杂汉字笔画粘连，肉眼辨识度不达标 |
| `P2`：`640×360` `viewport` + `Noto Sans SC` | 灰阶抗锯齿被 `viewport` 整数放大成 `2×2`/`3×3` 块显虚，且单字库替换后 APK 余量仅剩约 `30.6 KB` |
| `P3`：`320×180` `canvas_items` + `Noto Sans SC` | 平滑矢量字与硬边像素角色风格割裂，同样仅剩约 `30.6 KB` APK 余量，且 `1080p` Fillrate 为基线 `36×` |
| 方案 A：`320×180` `SubViewport` + 高清根视口 `CanvasLayer` | 引入额外 FBO Pass 与 Android GLES3 内存风险，且需将 `TouchControls`/`HealthHud`/`FeelPanel` 从 `room_01.tscn` 抽离，改动最重 |
| 方案 C2：`480×270` 逻辑分辨率 | 与 `320×180`/`48×48` 呈 `1.5×` 非整数比，破坏像素网格并在 `720p` 下产生 `43.75%` 黑边 |

## 相关决策

- 修订 [路线图 §5 已定规则索引](../plans/game_development_roadmap.md#5-已定规则索引decisions-so-far) 中的逻辑分辨率与桌面默认窗口规则（按 §10 追加「变更」行，保留原文）。
- 同步更新 [GLOSSARY.md](../../GLOSSARY.md) 中「逻辑分辨率」词条。
- 严格满足 [ADR-0002](0002-package-size-metrics.md) 双 ABI debug APK `≤ 55,000,000 B` 同口径硬门禁。
