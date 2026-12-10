# 阶段 3.5 步骤 1：320×180 逻辑分辨率与汉字清晰度技术调研及波及面盘点

> 创建日期：2026-12-09
> 起始基线：`main` / `origin/main` = `eaf0793d19ed331e03b8505377f7efdf211706bf`
> 任务标识：`task_e3070bc75984` · 实际执行模型：`Gemini 4 Hydrogen (High)` · 工作区：`E:\Learning Files\Codex Project\PixelGameDemo`（分支 `main`）
> 引擎与环境：Godot **4.3.stable**、GDScript、**Compatibility (`gl_compatibility`)** 渲染器；本文为只读技术调研与波及面盘点，**未修改任何代码或配置**。

---

## 1. 摘要与核心推荐

### 1.1 问题根因

当前项目在 [`project.godot`](../../project.godot#L16-L22) 中配置 `viewport_width=320`、`viewport_height=180`、`window/stretch/mode="viewport"` 与 `scale_mode="integer"`。在 `viewport` 拉伸模式下，整个根视口先光栅化为 `320×180` 离屏纹理再整数放大（例如 `960×540` 下 `3×`、`1920×1080` 下 `6×`），导致 UI 字体以原始 **`10px`（`FONT_10`）与 `8px`（`FONT_8`）** 采样后被块状放大。在 `8×8` 或 `10×10` 网格中，繁复汉字（如商店/契约/事件长句）的笔画结构被严重混叠，**物理屏幕越大反而越显模糊/马赛克化**，这是 `320×180` 逻辑视口分辨率与像素字号共同决定的物理信息量瓶颈，无法仅靠调参解决。

### 1.2 核心结论与步骤 2 候选推荐

为在**保持像素风、守住 Android 双 ABI debug APK `55,000,000` 字节硬门禁（当前余量仅 `522,699` 字节）与 `≥45 FPS / ≤250 MB PSS` 性能底线**的前提下解决汉字清晰度问题，建议步骤 2（`prototype/ui-clarity`）保留 **1 个原版对照组 + 3 个可一键切换的候选方案**并排肉眼裁定：

| 方案定位 | 候选管线 | 核心机制 | 进入步骤 2 理由 |
|---|---|---|---|
| **对照组（Baseline）** | 原版 `320×180` `viewport` + `integer` + `Fusion Pixel 10/8px` | 基线不变 | 供实机截图与 FPS/PSS 对比基准 |
| **首选推荐（方案 C1）** | **`640×360` `viewport` + `integer` + `Camera2D.zoom=Vector2(2, 2)` + 高清像素/矢量 UI 字库** | 整体逻辑视口翻倍至 `640×360`（桌面默认窗口同步提至 `1280×720`）；战斗相机放大 `2×`，世界仍占 `320×180` 坐标与 `48×48` 格网（`2×2` 整像素），UI 拥有 `640×360`（4 倍像素）空间 | **零 `SubViewport` FBO 开销**、**100% 保留纯像素风与 `48×48` 世界比例**、720p/1080p/2400×1080 均为干净整数倍；改造波及面清晰可控 |
| **备选对照（方案 B1）** | **`320×180` `canvas_items` + `integer` + `snap_2d_transforms_to_pixel` + 子集矢量 UI 字体（oversampling）** | 保持 `320×180` 逻辑坐标，改用 `canvas_items` 直接在窗口物理分辨率下光栅化 UI 与文本 | **几乎不改 UI `Rect2` 坐标与 `run_android_24_nodes.py` 探针**；但字体需换矢量/高分字库，且世界像素对齐与物理分辨率 Fillrate 开销需实机验证是否与像素风割裂 |
| **备选对照（方案 A1）** | **`640×360`（或 `1280×720`）根视口 `canvas_items` UI + `320×180` `SubViewport` 像素世界** | 像素世界隔离在 `320×180` `SubViewport` 内整数放大，UI 置于根视口高分 `CanvasLayer` | 理论上可实现「最纯像素世界 + 最锐矢量/高分 UI」；但引入额外 `SubViewport` FBO Pass、战斗内 `CanvasLayer`（`TouchControls`/`HealthHud`/`FeelPanel`）需抽离出 `room_01.tscn` 且 Android GLES3 FBO/多点触控需实测 |

> **明确排除方向**：**`480×270` 逻辑分辨率（方案 C2）** 与 `320×180` / `48×48` 美术格网呈 `1.5×` 非整数比（强行缩放产生 mixels，不缩放则角色从占屏高 `26.7%` 缩水至 `17.8%`），且在 `1280×720` 上仅能 `2×` 缩放导致 **43.75% 黑边**；**Android `allow_system_fallback` 作为主字体方案** 因 Godot 4.3 官方文档明确警示其依赖 OEM 系统配置且跨设备不可靠，仅作兜底备选，不作主方案。

---

## 2. 当前基线现状与硬约束核对

以下基线事实均直接核自仓库 `eaf0793d19ed331e03b8505377f7efdf211706bf` 现状：

| 约束维度 | 基线实测数据 / 现状 | 一手仓库证据 |
|---|---|---|
| **渲染与显示配置** | `viewport_width=320`、`viewport_height=180`、`window_width_override=960`、`window_height_override=540`；`stretch/mode="viewport"`、`aspect="keep"`、`scale_mode="integer"`；`gl_compatibility`、`default_texture_filter=0`（Nearest） | [`project.godot`](../../project.godot#L11-L22) · [`project.godot`](../../project.godot#L75-L78) |
| **触屏输入策略** | `pointing/emulate_mouse_from_touch=false`；所有自绘按钮、原生 `Button`（`RestView`）、`TouchControls` 与 `FeelPanel` 均显式处理 `InputEventScreenTouch` / `get_final_transform().affine_inverse()` | [`project.godot`](../../project.godot#L71) · [`touch_controls.gd`](../../scripts/input/touch_controls.gd#L82-L89) · [`rest_view.gd`](../../scripts/ui/rest_view.gd#L128-L137) |
| **现有字体资产与占用** | `fusion-pixel-10px-ui.ttf`：原始 `620,260` 字节、`3,891` 字形（`unitsPerEm=1000`），`.fontdata` `233,139` 字节，**APK 压缩 `232,654` 字节**；<br>`fusion-pixel-8px-ui.ttf`：原始 `481,760` 字节、`3,876` 字形（`unitsPerEm=800`），`.fontdata` `169,093` 字节，**APK 压缩 `168,520` 字节**；<br>两者合并占 APK **`401,174` 字节** | [`fusion-pixel-10px-ui.ttf.import`](https://github.com/Endercloud001/PixelGameDemo/blob/eaf0793d19ed331e03b8505377f7efdf211706bf/assets/fonts/fusion-pixel-10px-ui.ttf.import#L1-L34) · [`android-candidate.json`](../../reports/stage3-t5-evidence/android-candidate.json#L156-L165) |
| **Android APK 硬门禁** | 双 ABI（`arm64-v8a` + `x86_64`）debug APK 上限 `55,000,000` 字节；阶段 3 实测 **`54,477,301` 字节**，**剩余余量仅 `522,699` 字节（约 510.4 KiB）**；禁止删除 ABI 或用非同口径手段达标 | [ADR-0002](../ADRs/0002-package-size-metrics.md#L21-L33) · [`acceptance.md`](../../reports/stage3-t5-evidence/acceptance.md#L30-L34) |
| **Windows EXE 硬门禁** | 单 EXE 上限 `90,000,000` 字节；阶段 3 实测 `85,063,488` 字节（余量 `4,936,512` 字节） | [`acceptance.md`](../../reports/stage3-t5-evidence/acceptance.md#L29) |
| **真机性能基线** | 目标 `60 FPS`，最低完整秒 `≥ 45 FPS`，`TOTAL PSS ≤ 250 MB`；阶段 3 MuMu 12（Android 15）实测 89 完整秒最低 `53 FPS`、PSS 峰值 `235,124,736` 字节（余量约 `14.88 MB`） | [`game_development_roadmap.md`](../plans/game_development_roadmap.md#L114) · [`acceptance.md`](../../reports/stage3-t5-evidence/acceptance.md#L44) |
| **角色与世界规格** | 角色画布 `48×48`（占 `180px` 屏高 `26.7%`），Boss/NPC `64×64`；房间 `640×180`，相机水平边界 `[160, 480]`、固定 `Y=90` | [`basic_idea.md`](../plans/basic_idea.md#L47) · [`follow_camera.gd`](../../scripts/camera/follow_camera.gd#L6-L10) |
| **字体覆盖测试门禁** | `test_ui_font_coverage.gd` 静态扫描运行时非 ASCII 字符并断言 `UiFont.FONT_10` 与 `UiFont.FONT_8` 双双 `has_char(code)` | [`test_ui_font_coverage.gd`](../../tests/test_ui_font_coverage.gd#L24-L39) |

---

## 3. 三种候选管线的一手技术对比

### 3.1 渲染机制、像素锐利度与常见坑点

1. **方案 A：`320×180` `SubViewport` + `SubViewportContainer` 整数缩放 + 根视口高清 UI `CanvasLayer`**
   - **机制**：依据 Godot 4.3 `SubViewport` 与 `SubViewportContainer` 文档，`SubViewport` 作为独立离屏渲染目标（OpenGL ES 3.0 下的 FBO）将游戏世界绘制在固定 `320×180` 纹理上；根视口以高逻辑分辨率（如 `640×360` 或 `1280×720`）配合 `canvas_items` 运行，UI `CanvasLayer` 直接在高分辨率根视口渲染，而 `SubViewportContainer`（或 `TextureRect` 展示 `ViewportTexture`）按整数倍嵌入像素世界。需注意：若 `SubViewportContainer.stretch = true`，容器会强制覆盖 `SubViewport.size` 并只能按 `stretch_shrink` 整数除分（[Class Reference: `SubViewportContainer`](https://docs.godotengine.org/en/4.3/classes/class_subviewportcontainer.html)），在 `2400×1080` 等宽屏下若根视口采用 `expand`，容器尺寸可能不再是 `320×180` 的整数倍，须由脚本手动把 `SubViewportContainer` 尺寸/居中钳位到 `320×180` 的最大整数倍或使用 `SubViewport.size_2d_override`（[Class Reference: `SubViewport`](https://docs.godotengine.org/en/4.3/classes/class_subviewport.html)）。
   - **像素锐利度**：世界画面完全隔离在 `320×180` 内渲染，天然杜绝 mixels 与子像素抖动，对未来 `basic_idea.md` §4 的角色挤压拉伸动画及 Boss 缩放完全安全。
   - **FBO 与 GL Compatibility 坑点**：Godot 4.3 的 `gl_compatibility`（GLES3）下，每个活跃 `SubViewport` 都会分配独立 FBO 并在每帧执行额外渲染通道与纹理 blit（[Class Reference: `Viewport`](https://docs.godotengine.org/en/4.3/classes/class_viewport.html)）。在菜单/商店/地图等全屏 UI 界面必须将 `SubViewport.render_target_update_mode` 切至 `UPDATE_DISABLED`（或隐藏节点配合默认 `UPDATE_WHEN_VISIBLE`），否则会白白增加一倍 Pass 与带宽开销。此外 Godot 4 仓库中存在多起 `gl_compatibility` 下移动 GPU（如 Mali）中间渲染目标 FBO 缓存异常导致内存增长的报告（[#124258](https://github.com/godotengine/godot/issues/124258)），须在 MuMu 与真机上实测 PSS。
   - **输入透传坑点**：若 `SubViewportContainer` 启用 `stretch` 且 `SubViewport.handle_input_locally = true`，容器会拦截 `_gui_input` 转发给子视口；但 Godot 4 历史 issue（[#76439](https://github.com/godotengine/godot/issues/76439)、[#91320](https://github.com/godotengine/godot/issues/91320)、[#99647](https://github.com/godotengine/godot/issues/99647)）表明手动 `push_input` 或复杂多点触控穿透 `SubViewport` 时易出现悬浮态或触点索引错乱。**最佳实践**是将 `TouchControls`、`HealthHud`、`FeelPanel` 移出 `room_01.tscn` 并放在根视口 `CanvasLayer`，仅让键盘/`DeviceInputSource` 驱动房间内玩家，不让 `InputEventScreenTouch` 穿过 `SubViewport`。

2. **方案 B：`window/stretch/mode="canvas_items"`（`320×180` 逻辑坐标）+ 像素世界对齐 + 高清字体**
   - **机制**：依据 Godot 4.3 [`Multiple resolutions`](https://docs.godotengine.org/en/4.3/tutorials/rendering/multiple_resolutions.html) 与 [`Window`](https://docs.godotengine.org/en/4.3/classes/class_window.html) 文档，`canvas_items` 不再把场景先渲染到 `320×180` 离屏纹理，而是将 `canvas_transform` 缩放后**直接在窗口物理分辨率**（如 `1920×1080`）上栅格化所有 2D 图元与控件。
   - **字体表现（`oversampling` vs `MSDF` vs 像素字体）**：
     - Godot 4.3 在 `canvas_items` 模式下默认开启 `gui/fonts/dynamic_fonts/use_oversampling`（[`Using Fonts`](https://docs.godotengine.org/en/4.3/tutorials/ui/gui_using_fonts.html)），`FontFile.oversampling = 0.0` 会自动按窗口缩放系数（`3×` / `6×`）提高动态字体光栅化分辨率。**关键陷阱**：若继续使用 `fusion-pixel-10px-ui.ttf` 这类点阵轮廓字体，即使 `oversampling` 按 `6×`（`60px`）栅格化，其矢量轮廓本身仍是 `10×10` 方格台阶，**无法增加任何汉字笔画细节**；必须改用矢量轮廓字体（或高精度像素字体）才能享受 `canvas_items` 的高清收益。
     - **MSDF（`multichannel_signed_distance_field`）评估**：官方文档 [`Using Fonts`](https://docs.godotengine.org/en/4.3/tutorials/ui/gui_using_fonts.html) 指出 MSDF 适合动态缩放的 `Camera2D` 缩放或动画变形文本，但**禁用 hinting、不支持 LCD 次像素优化、对带自交轮廓的字体会出现破洞瑕疵，且在低端移动设备上着色器基线开销高于普通栅格字体**。对尺寸固定的 UI 文本，常规动态字体 + `oversampling` 比 MSDF 更锐利、更省 GPU。
   - **像素风一致性与性能坑点**：
     - `rendering/2d/snap/snap_2d_transforms_to_pixel` 与 `snap_2d_vertices_to_pixel` 均作用于**目标 `Viewport` 的像素网格**（[`Viewport`](https://docs.godotengine.org/en/4.3/classes/class_viewport.html)）。在 `canvas_items` 模式下，根视口分辨率即为物理屏幕分辨率（`1920×1080`），因此这两个开关只会对齐到**物理 `1/6` 逻辑像素**，而不是 `320×180` 虚拟像素！虽然可借助 `scale_mode="integer"` 消除比例拉伸畸变，但一旦角色/相机/粒子/挤压动画出现非整逻辑像素坐标，或者世界内 `damage_number.gd`（`font_size=9` 默认字体）在 `6×` 下被平滑放大，就会产生 **mixels（大小不一的像素颗粒）与风格割裂**（「高清圆滑文字 + 超粗 `6×` 纯色块」）。
     - **Fillrate 代价**：在 `1920×1080` 下，`canvas_items` 的片段着色器像素填充量是 `320×180` `viewport` 模式的 **`36` 倍**（`2,073,600` vs `57,600` 像素），对 Android 8 / Adreno 5xx 基线设备后续叠加粒子、描边着色器时压力明显更大。
     - **非 16:9 适配**：若配合 `aspect="keep"` + `scale_mode="integer"`，非 16:9 手机仍有黑边；若改用 `aspect="expand"` + `scale_mode="fractional"` 消除黑边，则**连像素网格本身也失去整数倍保证**，导致条纹/描边粗细不均。

3. **方案 C：提高整体逻辑分辨率（`640×360` vs `480×270`，配合 `viewport` + `integer`）**
   - **机制与 `Camera2D.zoom` 技巧（方案 C1：`640×360`）**：
     - 将 `project.godot` 的 `viewport_width=640`、`viewport_height=360`，保持 `stretch/mode="viewport"`、`aspect="keep"`、`scale_mode="integer"`，桌面默认窗口由 `960×540` 调为 `1280×720`（`2×`）。
     - **世界层**：战斗房间 `FollowCamera` 设置 `zoom = Vector2(2, 2)`。由于相机放大 2 倍，`640×360` 视口恰好覆盖 **`320×180` 世界单位**！`room_01`（`640×180`）、`FollowCamera`（`min_x=160`、`max_x=480`、`fixed_y=90`）、`48×48` 角色画布（呈现为 `96×96` 逻辑像素，仍占屏高 `26.7%`）、`16×28` 碰撞体与 `32×24` 挥砍框**全部无需重做坐标或更改美术规格**，且每个世界像素精确对应 `2×2` 视口像素，无任何 mixels 与 `SubViewport` FBO 开销。唯一注意点是玩家/敌人移动插值需保持逻辑像素取整（`player.gd` 已定义 `get_visual_anchor() -> global_position.round()`，若需杜绝 `0.5` 世界像素步进，可把 `Visual.position` 对齐取整锚点或控制相机整数对齐）。
     - **UI 层**：`CanvasLayer` 默认不受 `Camera2D.zoom` 影响，因此所有 UI 直接获得 **`640×360`（4 倍像素面积）** 的画布。可使用 `16px` / `20px` 字体（对应原 `8px` / `10px` 的完全相同物理屏占比 `4.44%` / `5.56%`，但单字像素密度从 `64/100 px` 暴增至 **`256/400 px`（4 倍清晰度）**），同时保留 `viewport` 模式统一的像素硬边缘风格（边框、矩形、按钮与世界同属 `640×360` 整数放大像素网格）。
     - **性能**：`640×360 = 230,400` 像素，虽是 `320×180` 的 4 倍，但仍仅为 `1920×1080` 的 **`1/9`**，且无额外 FBO 切换，对 Adreno 5xx 非常友好。
   - **为何否定方案 C2（`480×270`）**：
     - `480 / 320 = 1.5` 为非整数倍，无论采用 `Camera2D.zoom = 1.5` 还是重缩放 `48×48` 素材，都会破坏像素格网产生 mixels；若不放大直接按 `1×` 显示，角色占屏高会从 `26.7%` 跌至 `17.8%` 且整个战斗房间 `640×180` 高度不足 `270` 而露出黑边，全部关卡与物理/攻击范围手感必须推倒重调。

---

### 3.2 主流屏幕整数缩放与黑边占比对比（实算）

按 Godot 4.3 `viewport` / `canvas_items` + `aspect="keep"` + `scale_mode="integer"` 公式 `scale = max(1, min(W // vw, H // vh))` 计算：

| 目标屏幕分辨率（横屏） | 场景说明 | `320×180`（基线 / 方案 B） | `480×270`（方案 C2，否定） | `640×360`（方案 C1 / 方案 A 根） | `1280×720`（方案 A 高清根） |
|---|---|---|---|---|---|
| **`960×540`** | 当前桌面默认窗口 | `3×` · `960×540` · **0% 黑边** | `2×` · `960×540` · **0% 黑边** | `1×` · `640×360` · **55.6% 黑边**（需改默认窗口为 `1280×720`） | `1×` 缩不动（窗口小于基准） |
| **`1280×720`** | 720p / CI 模拟器常用 | `4×` · `1280×720` · **0% 黑边** | `2×` · `960×540` · **43.75% 黑边** | `2×` · `1280×720` · **0% 黑边** | `1×` · `1280×720` · **0% 黑边** |
| **`1600×900`** | 900p 笔记本 | `5×` · `1600×900` · **0% 黑边** | `3×` · `1440×810` · 19.0% 黑边 | `2×` · `1280×720` · **36.0% 黑边** | `1×` · `1280×720` · 36.0% 黑边 |
| **`1920×1080`** | 1080p PC / 16:9 手机 | `6×` · `1920×1080` · **0% 黑边** | `4×` · `1920×1080` · **0% 黑边** | `3×` · `1920×1080` · **0% 黑边** | `1×` · `1280×720` · **55.6% 黑边**（若用 `integer` 则 1080p 缩不满！故 1280×720 根通常需 `fractional`） |
| **`2400×1080`** | 主流 20:9 Android（如小米 22041211AC） | `6×` · `1920×1080` · 20.0% 两侧留边 | `4×` · `1920×1080` · 20.0% 两侧留边 | `3×` · `1920×1080` · 20.0% 两侧留边 | `1×` · `1280×720` · 55.6% 黑边（`fractional` 可铺满至 `1920×1080`） |
| **`2560×1440`** | 2K 桌面 / 高分平板 | `8×` · `2560×1440` · **0% 黑边** | `5×` · `2400×1350` · 12.1% 黑边 | `4×` · `2560×1440` · **0% 黑边** | `2×` · `2560×1440` · **0% 黑边** |

**关键结论**：
1. **`640×360` 是唯一在 `720p`、`1080p`、`2400×1080`、`1440p` 四类主流目标设备上与 `320×180` 达成完全一致黑边率（0% / 0% / 20% / 0%），且桌面只需将默认窗口改为 `1280×720`（2×）的高清逻辑分辨率。**
2. 若方案 A 使用 `1280×720` 根视口，不能把根视口设为 `integer`（否则 1080p 只能 `1×` 变成小窗口），根视口必须使用 `canvas_items` + `fractional`（或 `expand`），再由内部容器单独对 `320×180` `SubViewport` 做整数倍计算。

---

### 3.3 字库方案与 APK `522,699` 字节硬预算评估

基线事实（实测自 [`android-candidate.json`](../../reports/stage3-t5-evidence/android-candidate.json#L156-L165) 与 `assets/fonts/*.ttf`）：
- 当前 `fusion-pixel-10px-ui.ttf`（3,891 字形）+ `fusion-pixel-8px-ui.ttf`（3,876 字形）在 APK 中合计占用 **`401,174` 字节**；
- 当前 APK 总大小 `54,477,301` 字节，距 `55,000,000` 字节上限余 **`522,699` 字节**。

各字体替换/新增方案对 APK 净增量估算如下（均沿用 [`subset_ui_font.py`](../../scripts/tools/subset_ui_font.py) 的 `fonttools.subset` GB2312 一级 `3,755` 字 + 运行时字符集口径）：

| 字体策略 | 适用管线 | 单字像素信息量（对比当前 `8px`/`10px`） | APK 净体积变化估算 | 风险与适配评价 |
|---|---|---|---|---|
| **① 仅保留/替换单个 `Fusion Pixel 12px`（`proportional-zh_hans`）** | 方案 C1（`640×360`） | `12×12`（144 px，较 `10px` +44%，较 `8px` +125%）；但若在 `640×360` 直接用 `font_size=12`，物理高度仅为 `3.33%` 屏高（比当前 `10px` 小 40%！） | 替换 `8px`+`10px`（`-401 KB`）后预计仅占 `~280–340 KB`（**净减 `-60 ~ -120 KB`**） | 12px 像素字形极佳，但 `12/360` 物理偏小；若 `font_size=24`（2×）则字符过大且仍只有 12px 信息量 |
| **② `16px` 像素风字体 / `Ark Pixel 12px` + `16px` 点阵（如旧版 Ark Pixel 16px / 文泉驿点阵 / 像素风矢量）** | 方案 C1（`640×360`） | `16×16`（256 px，较 `8px` **4×**，较 `10px` **2.56×**）；物理高度 `16/360 = 4.44%`（与当前 `8px` 一致），主字号 `20px` 或 `16px` 均清晰易读 | 单份 `16px` 子集 `.fontdata` 约 `~320–450 KB`；若**替换**现有 `8px`+`10px`，净增量 **`-80 ~ +50 KB`** | **兼顾像素风与高辨识度的最佳甜点**；需核对候选字体开源协议（SIL OFL 1.1 / GPL 字体例外条款，优先 SIL OFL 1.1 / Apache 2.0 / MIT） |
| **③ 单份子集化紧凑无衬线矢量 TTF（如 HarmonyOS Sans SC / Noto Sans SC TrueType 子集，禁用像素网格或轻像素感）** | 方案 B / 方案 A / 方案 C1（`font_size=16~20`） | 在 `canvas_items`（`3×~6×` oversampling）或 `640×360`（`16~20px`）下呈完全平滑或微抗锯齿笔画，汉字辨识度最高 | 二次曲线 TrueType 约 `3,891` 字子集 `.fontdata` 约 **`~380–580 KB`**；替换现有两份像素字体后净增量约 **`-20 ~ +180 KB`**（远低于 `522,699` 字节红线） | **注意**：切忌保留原有 `401 KB` 再叠加新字体，且避免复杂衬线/手写体导致字形字节翻倍；需开启 `antialiasing=1`（Grayscale），关闭 `MSDF` |
| **④ 仅英文打包 + `allow_system_fallback=true`（Android/Windows 系统字体回退）** | 任意方案（极端省包兜底） | 依赖宿主系统字体（Windows 微软雅黑 / Android NotoSansCJK） | 净减 **`-380 KB`** | **不建议作主方案**：Godot 4.3 官方明确警告 Android 系统字体加载依赖解析厂商配置、跨设备不可靠，且与 [`test_ui_font_coverage.gd`](../../tests/test_ui_font_coverage.gd) 静态门禁冲突 |

> **关键包体守门原则**：无论最终选定哪种高清晰度字体，只要采用**「单字体（或多字号复用同一 `.ttf`）替换 `fusion-pixel-8px-ui.ttf` + `fusion-pixel-10px-ui.ttf`」**，401 KB 旧字库预算即可腾出，确保不突破 `522,699` 字节余量；**禁止在不移除旧字体的情况下直接叠加两份大字库**。

---

## 4. 仓库级波及面矩阵（Blast Radius）

### 4.1 按模块与文件的真实耦合盘点

| 模块 / 文件 | 当前硬编码与耦合事实（精确路径与符号） | 方案 A（`SubViewport` + 高清 UI） | 方案 B（`canvas_items` + 像素对齐） | 方案 C1（`640×360` `viewport` + `zoom=2`） |
|---|---|---|---|---|
| **全局配置**<br>[`project.godot`](../../project.godot#L16-L24) | `viewport=320×180`、`window_override=960×540`、`mode="viewport"`、`scale_mode="integer"`、`emulate_mouse_from_touch=false` | **高**：改根视口高分参数（如 `1280×720` `canvas_items`） | **低**：仅改 `mode="canvas_items"`，可开启 `snap_2d_*` | **低**：改 `640×360`、桌面默认 `1280×720`，保持 `viewport` + `integer` |
| **字体系统**<br>[`ui_font.gd`](../../scripts/ui/ui_font.gd)<br>[`subset_ui_font.py`](../../scripts/tools/subset_ui_font.py)<br>[`data/runtime_manifest.json`](../../data/runtime_manifest.json#L40-L41) | 仅暴露 `FONT_10`/`FONT_8`（`SIZE_NORMAL=10`, `SIZE_SMALL=8`）；`.import` 关抗锯齿；裁剪脚本写死 `SIZES=["10px","8px"]`；`runtime_manifest.json` 强校验两文件 | **中**：字库更换或新增高分字体；更新裁剪脚本与清单；需开启抗锯齿 | **中**：像素字体无增量细节，必须换矢量/高分 TTF 并开 `antialiasing=1` | **中**：替换为 `16px`/`20px` 清晰像素或紧凑矢量字库，同步更新 `UiFont` 常量与清单 |
| **主流程与结算**<br>[`run.tscn`](../../scenes/run/run.tscn)<br>[`run_controller.gd`](../../scripts/run/run_controller.gd#L85-L97) | `Run` 根节点 `320×180`；`RoomSlot` 直接挂在 `Run` 下；`Message`（`CanvasLayer`）内背景/按钮均硬编码 `320×180` 像素坐标 | **高**：须为 `RoomSlot` 套 `SubViewportContainer`+`SubViewport`（非战斗隐藏/停更）；`Message` 随根分辨率重排 | **低**：保持 `320×180` 坐标不变；仅检查 `Message` 长文本换行裁剪 | **中**：`Message` 与 `Run` 矩形按 `2×`（`640×360`）放大并调字号 |
| **主界面与存档**<br>[`title_view.gd`](../../scripts/ui/title_view.gd#L20-L36)<br>[`save_slot_view.gd`](../../scripts/ui/save_slot_view.gd#L28-L57)<br>[`save_menu_view.gd`](../../scripts/ui/save_menu_view.gd) | 全部通过代码 `Rect2` 写死 `320×180` 面板与卡片坐标（如 `Slot%d` `300×37`） | **中**：重算或按比例放大至根 UI 分辨率（若根为 `640×360` 则统一 `2×`） | **极低**：坐标零改动（需验证汉字在原 `Rect2` 宽度内不截断） | **中**：统一乘以 `2` 或重构为比例锚点布局 |
| **路线与局内界面（6 个视图）**<br>[`route_view.gd`](../../scripts/ui/route_view.gd) / [`.tscn`](../../scenes/ui/route_view.tscn)<br>[`shop_view.gd`](../../scripts/ui/shop_view.gd) / [`.tscn`](../../scenes/ui/shop_view.tscn)<br>[`rest_view.gd`](../../scripts/ui/rest_view.gd) / [`.tscn`](../../scenes/ui/rest_view.tscn)<br>[`event_view.gd`](../../scripts/ui/event_view.gd) / [`.tscn`](../../scenes/ui/event_view.tscn)<br>[`contract_view.gd`](../../scripts/ui/contract_view.gd) / [`.tscn`](../../scenes/ui/contract_view.tscn)<br>[`node_option_view.gd`](../../scripts/ui/node_option_view.gd) / [`weapon_reselect_view.gd`](../../scripts/ui/weapon_reselect_view.gd) | 所有 `.tscn` 与 `.gd` 常量均写死 `320×180`（如 `RouteView.NODE_SIZE=(30,36)`、`ShopView.SLOT_SIZE=(100,50)`、`ContractView.CARD_SIZE=(96,128)`、`EventView` 按钮 `300×24`）；`ShopView` 货架与 `RouteView` 节点内文本当前用 `SIZE_SMALL=8`（极易截断/糊字） | **中高**：若根 UI 为 `640×360`/`1280×720`，所有 6 套视图 `.tscn` 偏移量与 `.gd` 常量须重排；可顺带给 `ShopView` 货架与 `EventView` 描述留出更大排版呼吸感 | **低**：无需改 `Rect2`，仅调整字号或 `clip_text` / 行距防止矢量字体高度略高于 8px/10px 导致裁剪 | **中**：所有 `.tscn` 偏移与 `.gd` 常量统一 `×2` 到 `640×360`（且商店卡片从 `100×50` 变为 `200×100`，刚好容纳 `14~16px` 清晰多行描述） |
| **战中 HUD 与触控**<br>[`health_hud.tscn`](../../scenes/ui/health_hud.tscn) / [`.gd`](../../scripts/ui/health_hud.gd)<br>[`touch_controls.gd`](../../scripts/input/touch_controls.gd)<br>[`touch_settings.tscn`](../../scenes/ui/touch_settings.tscn)<br>[`touch_control_layout.tres`](../../scenes/ui/touch_control_layout.tres)<br>[`touch_direction_layout.tres`](../../scenes/ui/touch_direction_layout.tres) | 全部挂在 **`room_01.tscn` 内部**（[L133-L139](../../scenes/rooms/room_01.tscn#L133-L139)）；`TouchSettings` 使用默认字体 `font_size=11/12` 未走 `UiFont`；`TouchControls` 用 `get_final_transform().affine_inverse() * event.position` 映射触点；`.tres` 坐标写死在 `320×180` | **高**：**必须把 `TouchControls` 与 `HealthHud` 从 `room_01.tscn` 抽离到高分根视口**，否则它们被关在 `320×180` `SubViewport` 里仍旧糊字，且单开 `room_01.tscn` 调试体验会受影响 | **极低**：`TouchControls`、`TouchSettings` 原生跑在物理分辨率，直接变清晰；触点映射自动成立 | **中**：仍可留在 `room_01.tscn` 内（`CanvasLayer` 不受 `Camera2D.zoom` 影响），仅将布局 `.tres`、`HealthHud` 与 `TouchSettings` 偏移/字号 `×2` 至 `640×360` |
| **调试面板与构建标识**<br>[`feel_panel.gd`](../../scripts/debug/feel_panel.gd#L36-L44)<br>[`hitbox_overlay.gd`](../../scripts/debug/hitbox_overlay.gd#L24-L45)<br>[`room_01.tscn`](../../scenes/rooms/room_01.tscn#L115-L127) | `FeelPanel`（`CanvasLayer`）背景写死 `Vector2(320,180)`、`column.size.x=308`、`default_font_size=10`；`BuildLabel` 在 `room_01.tscn` 写死 `offset_right=316, font_size=10` | **高**：同上，挂在 `BattleRoom` 内若进 `SubViewport` 则依然模糊，须挂载到外部高分 UI 层或自适应缩放 | **低**：无需改坐标（`default_font_size=10` 自动 oversampling 变清晰） | **中**：`FeelPanel` 与 `BuildLabel` 尺寸/字号 `×2` 至 `640×360`（且 `640×360` 下 F1 调试面板信息可读性大幅提升） |
| **游戏世界、相机与伤害飘字**<br>[`room_01.tscn`](../../scenes/rooms/room_01.tscn)<br>[`follow_camera.gd`](../../scripts/camera/follow_camera.gd)<br>[`player.gd`](../../scripts/actors/player.gd)<br>[`damage_number.gd`](../../scripts/effects/damage_number.gd#L13) | 房间 `640×180`；相机边界 `[160, 480]`、`Y=90`；`48×48` 角色格网；`damage_number.gd` 世界内 `Label` `font_size=9`（无 `UiFont`） | **低**（世界原样放进 `320×180` `SubViewport`；唯需确保 `HitboxOverlay` 仍在世界层） | **中**（相机与坐标不变，但无离屏像素缓冲，未来骨骼/挤压动画与 `damage_number` 容易产生 mixels） | **低**（仅 `room_01.tscn` 中 `Camera2D` 设 `zoom = Vector2(2, 2)`；世界物理、碰撞、相机边界 `[160, 480]`、`48×48` 规格完全不变；`damage_number` 可按 `font_size=9` 经 `zoom=2` 清晰绘制或改为像素贴图） |
| **无头自动化测试（`tests/`）** | - [`test_project_config.gd`](../../tests/test_project_config.gd#L14-L28)：断言 `320×180`、`960×540`、`viewport`、`integer`；<br>- [`test_run_flow.gd`](../../tests/test_run_flow.gd#L733-L775)：断言 25+ 个 `Label` 必须为 `FONT_10/SIZE_NORMAL` 与 `FONT_8/SIZE_SMALL`；<br>- [`test_ui_font_coverage.gd`](../../tests/test_ui_font_coverage.gd)：校验 `FONT_10` 与 `FONT_8` 字形覆盖；<br>- [`test_route_view.gd`](../../tests/test_route_view.gd#L59) / [`test_contract_view.gd`](../../tests/test_contract_view.gd#L46) / [`test_feel_panel.gd`](../../tests/test_feel_panel.gd#L21)：断言控件在 `Rect2(0,0,320,180)` 内；<br>- [`test_camera_follow.gd`](../../tests/test_camera_follow.gd)：断言房间与相机 `160/480/90`；<br>- [`test_touch_controls.gd`](../../tests/test_touch_controls.gd#L47)：`_room.get_viewport().get_final_transform() * _controls.get_final_transform()` | **高**：`test_project_config`、`test_run_flow`、`test_ui_font_coverage`、`test_route_view`、`test_contract_view`、`test_feel_panel`、`test_touch_controls` 均需同步更新，且抽离 `TouchControls` 会改写房间测试固件 | **低**：仅需更新 `test_project_config.gd`（`canvas_items`）及若改字体后的 `test_run_flow.gd` / `test_ui_font_coverage.gd` | **中**：更新 `test_project_config`（`640×360`/`1280×720`）、三处 `Rect2(0,0,640,360)` 越界测试、字体覆盖测试；`test_camera_follow` 世界数值完全不用改（仅需确认视口可见范围） |
| **真机 24 节点取证链**<br>[`run_android_24_nodes.py`](../../scripts/tools/run_android_24_nodes.py)<br>[`test_run_android_24_nodes.py`](../../scripts/tools/test_run_android_24_nodes.py) | 硬编码 `VIEWPORT_W=320, VIEWPORT_H=180`、`ViewportMapping` 整数缩放与 15+ 组 UI 点击/色块探针坐标；`test_run_android_24_nodes.py` 对应全套离线像素缓冲单测 | **中高**：战斗状态探针 `is_battle_screen` 在 `320×180` 映射下，而菜单/商店/路线/重开按钮探针在根 UI 分辨率（若根非 `integer` 缩放，如 `1280×720` `fractional`，`ViewportMapping` 公式本身须重写为浮点缩放） | **极低**：`320×180` + `integer` 下 `ViewportMapping` 与全部坐标探针保持兼容（需复检抗锯齿矢量字是否擦边到按钮边缘采样点 `RESTART_FILL_INSET=3.0`） | **中**：`VIEWPORT_W=640, VIEWPORT_H=360`，`ViewportMapping` 整数缩放公式**完全复用**，只需将 UI 点击/探针常量统一 `×2`（`is_battle_screen` 地板探针也跟随 `×2`）并同步更新 `test_run_android_24_nodes.py` |

---

## 5. 步骤 2 并排对比原型（`prototype/ui-clarity`）的最小验证设计建议

遵循 `pstack/principle-exhaust-the-design-space` 与步骤 2 计划，建议在独立分支 `prototype/ui-clarity` 上构建**单个抛弃式对比场景**（不改主线逻辑，仅加载静态/代表性页面与单房间战斗），在 Windows 桌面与 MuMu 12（Android 15）上实测以下 **4 组方案一键切换**：

### 5.1 对比方案组合（4 组）

1. **`P0` 原版对照组**：`320×180` `viewport` + `integer` + `Fusion Pixel 10px/8px`（当前主线基线）。
2. **`P1`（方案 C1 + 16px 清晰像素字）**：`640×360` `viewport` + `integer` + `Camera2D.zoom=Vector2(2,2)` + `16px` 像素风字库（如 Ark Pixel 16px 或替代开源 `16px` 像素字，主正文 `16px` / 辅助 `12px` 或统一 `16px`）。
3. **`P2`（方案 C1 + 紧凑无衬线矢量字）**：`640×360` `viewport` + `integer` + `Camera2D.zoom=Vector2(2,2)` + 子集化无衬线矢量 TTF（`16px`/`20px`，测试「像素世界 + 清晰黑体 UI」在纯 `viewport` 下的观感与抗锯齿效果）。
4. **`P3`（方案 B1 `canvas_items` 对照）**：`320×180` `canvas_items` + `integer` + `snap_2d_transforms_to_pixel` + 同一紧凑无衬线矢量 TTF（`font_size=8/10`，通过 `oversampling` 在物理分辨率直接光栅化）——用于在实机上与 `P1`/`P2` 肉眼对比「`60px` 矢量字配 `6×` 色块」是否违和，以及战斗帧率与 `SubViewport`（如需追加可作为 `P4` 对比 `SubViewport` FBO FPS/PSS 开销）。

> **切换方式**：由于 `window/stretch/mode` 与根视口分辨率在运行时可通过 `get_tree().root.content_scale_mode`、`get_tree().root.content_scale_size` 与 `get_tree().root.content_scale_aspect`（对应 `Window.CONTENT_SCALE_MODE_VIEWPORT` / `CONTENT_SCALE_MODE_CANVAS_ITEMS` 与 `Window.CONTENT_SCALE_FACTOR`）在运行时动态切换，原型中用一个顶部/热键悬浮条（`1/2/3/4` 或触屏切换按钮）即可在**同一进程、同一张真机对比截图链**内瞬间切换并排审视。

### 5.2 必测典型场景与含难字测试文案

1. **战斗同屏场景**：`room_01` 玩家移动挥砍 + 敌人追击 + 左上角 `HealthHud`（「3 / 3 锁血2」）+ 右上角触屏设置按钮 + 伤害飘字 + 虚拟摇杆/按键。重点检查：角色 `48×48` 格网锐利度、相机移动是否产生 mixels 抖动。
2. **高密度中文 UI 卡片（商店 `ShopView` / 契约 `ContractView`）**：刻意选用当前最易糊成一团的复杂汉字与数字混合文案：
   - 货架卡片示例：「稀有契约」「暴击概率 +15%」「受击无敌 -15%」「数值不变」「净化 25 G」；
   - 存档栏位示例：「1层 3节点  生命 3/3  金币 99」「开启一局新游戏」；
   - 事件长文本示例：「生命代价 2\n此操作将直接致死，不触发锁血保护」「货币支出 15，获得随机负面印记净化与回复」。

### 5.3 实测与验收指标（落盘 `reports/<run-id>/`）

| 指标类别 | 采集方法 | 判定门槛 / 决策参考 |
|---|---|---|
| **双端截图（肉眼裁定）** | Windows `1280×720` / `1920×1080` + MuMu 12（`2400×1080` 或默认横屏）经 `adb exec-out screencap -p` 抓图 | 对比 4 组方案的汉字笔画粘连、背景融洽度与黑边观感 |
| **战斗帧率与内存** | `RenderingServer.frame_post_draw` 完整秒 FPS + `dumpsys meminfo` TOTAL PSS | 最低完整秒 `≥ 45 FPS`、PSS `≤ 250 MB`（对比基线 `53 FPS / 235.12 MB`） |
| **字库子集实测字节** | 运行扩展版 `subset_ui_font.py` + `godot --headless --import` 查看 `.fontdata` 字节并实测 APK 增量 | 验证替换旧字库后的实际 APK 字节必须 `< 55,000,000`（余量 `> 0`） |

---

## 6. 参考来源清单

### 6.1 一手外部文档与源码（Godot 4.3 & Font Upstream）

1. Godot Engine 4.3 Official Docs — *Multiple resolutions*（`viewport` / `canvas_items` / `integer` / `fractional`）：https://docs.godotengine.org/en/4.3/tutorials/rendering/multiple_resolutions.html
2. Godot Engine 4.3 Official Docs — *Using Fonts*（Dynamic font `oversampling`、`MSDF` 限制与渲染开销）：https://docs.godotengine.org/en/4.3/tutorials/ui/gui_using_fonts.html
3. Godot Engine 4.3 Class Reference — `FontFile`（`oversampling`、`multichannel_signed_distance_field`、`allow_system_fallback`）：https://docs.godotengine.org/en/4.3/classes/class_fontfile.html
4. Godot Engine 4.3 Class Reference — `SystemFont`（Android 系统字体配置解析限制说明）：https://docs.godotengine.org/en/4.3/classes/class_systemfont.html
5. Godot Engine 4.3 Class Reference — `Window`（`content_scale_mode`、`CONTENT_SCALE_MODE_CANVAS_ITEMS`、`CONTENT_SCALE_MODE_VIEWPORT`、`content_scale_stretch`）：https://docs.godotengine.org/en/4.3/classes/class_window.html
6. Godot Engine 4.3 Class Reference — `Viewport`（`snap_2d_transforms_to_pixel`、`snap_2d_vertices_to_pixel`、`get_final_transform`、`render_target_update_mode`）：https://docs.godotengine.org/en/4.3/classes/class_viewport.html
7. Godot Engine 4.3 Class Reference — `SubViewport` & `SubViewportContainer`（`size_2d_override`、`stretch`、`stretch_shrink`、`handle_input_locally`）：https://docs.godotengine.org/en/4.3/classes/class_subviewport.html · https://docs.godotengine.org/en/4.3/classes/class_subviewportcontainer.html
8. Godot Engine Issue Tracker（4.x `SubViewport` 输入状态与多点触控、`gl_compatibility` FBO 行为）：
   - `SubViewport` `push_input` 状态不同步：https://github.com/godotengine/godot/issues/76439 · https://github.com/godotengine/godot/issues/91320
   - `SubViewportContainer` 多点触控边界问题：https://github.com/godotengine/godot/issues/99647
   - `gl_compatibility` 移动端渲染目标/FBO 开销追踪：https://github.com/godotengine/godot/issues/124258
9. TakWolf — *Fusion Pixel Font*（8px / 10px / 12px `zh_hans`，SIL OFL 1.1）：https://github.com/TakWolf/fusion-pixel-font
10. TakWolf — *Ark Pixel Font*（10px / 12px / 历史 16px，SIL OFL 1.1）：https://github.com/TakWolf/ark-pixel-font

### 6.2 仓库内一手文件路径

- 决策与路线图：[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md) · [原决策计划（历史）](https://github.com/Endercloud001/PixelGameDemo/blob/7e38a742276758e3224182a0e94a5d5787c8ff4b/docs/plans/phase3.5-resolution-decision-plan.md) · [`docs/plans/game_development_roadmap.md`](../plans/game_development_roadmap.md) · [`docs/plans/basic_idea.md`](../plans/basic_idea.md) · [`docs/ADRs/0002-package-size-metrics.md`](../ADRs/0002-package-size-metrics.md) · [`docs/grilling/2026-12-08-stage3-grilling.md`](../grilling/2026-12-08-stage3-grilling.md)
- 基线实测证据：[`reports/stage3-t5-evidence/acceptance.md`](../../reports/stage3-t5-evidence/acceptance.md) · [`reports/stage3-t5-evidence/android-candidate.json`](../../reports/stage3-t5-evidence/android-candidate.json)
- 当前工程配置与调研基线的旧字体导入配置：[`project.godot`](../../project.godot) · [`data/runtime_manifest.json`](../../data/runtime_manifest.json) · [`scripts/ui/ui_font.gd`](../../scripts/ui/ui_font.gd) · [`scripts/tools/subset_ui_font.py`](../../scripts/tools/subset_ui_font.py) · [`assets/fonts/fusion-pixel-10px-ui.ttf.import`](https://github.com/Endercloud001/PixelGameDemo/blob/eaf0793d19ed331e03b8505377f7efdf211706bf/assets/fonts/fusion-pixel-10px-ui.ttf.import) · [`assets/fonts/fusion-pixel-8px-ui.ttf.import`](https://github.com/Endercloud001/PixelGameDemo/blob/eaf0793d19ed331e03b8505377f7efdf211706bf/assets/fonts/fusion-pixel-8px-ui.ttf.import)
- UI 视图与触屏/调试：[`scenes/run/run.tscn`](../../scenes/run/run.tscn) · [`scripts/run/run_controller.gd`](../../scripts/run/run_controller.gd) · [`scripts/ui/title_view.gd`](../../scripts/ui/title_view.gd) · [`scripts/ui/save_slot_view.gd`](../../scripts/ui/save_slot_view.gd) · [`scripts/ui/save_menu_view.gd`](../../scripts/ui/save_menu_view.gd) · [`scripts/ui/route_view.gd`](../../scripts/ui/route_view.gd) · [`scripts/ui/shop_view.gd`](../../scripts/ui/shop_view.gd) · [`scripts/ui/rest_view.gd`](../../scripts/ui/rest_view.gd) · [`scripts/ui/event_view.gd`](../../scripts/ui/event_view.gd) · [`scripts/ui/contract_view.gd`](../../scripts/ui/contract_view.gd) · [`scripts/ui/node_option_view.gd`](../../scripts/ui/node_option_view.gd) · [`scripts/ui/weapon_reselect_view.gd`](../../scripts/ui/weapon_reselect_view.gd) · [`scripts/ui/health_hud.gd`](../../scripts/ui/health_hud.gd) · [`scripts/input/touch_controls.gd`](../../scripts/input/touch_controls.gd) · [`scripts/input/touch_settings.gd`](../../scripts/input/touch_settings.gd) · [`scripts/debug/feel_panel.gd`](../../scripts/debug/feel_panel.gd) · [`scripts/debug/hitbox_overlay.gd`](../../scripts/debug/hitbox_overlay.gd)
- 房间、相机与测试取证链：[`scenes/rooms/room_01.tscn`](../../scenes/rooms/room_01.tscn) · [`scripts/camera/follow_camera.gd`](../../scripts/camera/follow_camera.gd) · [`scripts/actors/player.gd`](../../scripts/actors/player.gd) · [`scripts/effects/damage_number.gd`](../../scripts/effects/damage_number.gd) · [`scripts/demo/run_flow_smoke.gd`](../../scripts/demo/run_flow_smoke.gd) · [`scripts/tools/run_android_24_nodes.py`](../../scripts/tools/run_android_24_nodes.py) · [`scripts/tools/test_run_android_24_nodes.py`](../../scripts/tools/test_run_android_24_nodes.py) · [`tests/test_project_config.gd`](../../tests/test_project_config.gd) · [`tests/test_ui_font_coverage.gd`](../../tests/test_ui_font_coverage.gd) · [`tests/test_run_flow.gd`](../../tests/test_run_flow.gd) · [`tests/test_route_view.gd`](../../tests/test_route_view.gd) · [`tests/test_contract_view.gd`](../../tests/test_contract_view.gd) · [`tests/test_feel_panel.gd`](../../tests/test_feel_panel.gd) · [`tests/test_camera_follow.gd`](../../tests/test_camera_follow.gd) · [`tests/test_touch_controls.gd`](../../tests/test_touch_controls.gd)
