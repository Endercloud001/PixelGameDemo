# 引擎与技术选型调研

**项目**：2D 横版像素风动作 roguelike，cute/cozy 美术，单人或「一个人 + AI agent」团队
**硬需求**：安装体积极小、设备门槛极低、Windows + Android + iOS、流畅优先于特效、代码/配置可由 agent 从 CLI 编辑与测试
**调研日期**：2026-12-04　**方法**：官方文档 / 官方仓库 / 官方发布数据；社区实测数据单独标注

---

## 0. 结论先行

1. **Godot 4.x 是唯一一个「一个引擎同时满足三端 + 体积可压到 10MB 级 + 官方 CLI/headless」的候选**，代价是需要自编译 export template，且默认包体很大（Windows 空项目 90MB+）。
2. **Phaser 4 + TypeScript 是第二选择**，包体天然最小（引擎 min 版 1.31MB），但「移动端」是套 WebView 壳，本质上是 web 游戏 + 壳，不是原生。
3. **Defold 的运行时体积无敌**（Android arm64 空包 2.4MB、Web 1.33MB），但脚本生态与测试工具对 agent 不友好。
4. **ASTC / Basis Universal 对像素风小纹理不值得做**，理由在第 5 节给数字：一张 32×32 精灵，ASTC 4×4 占 1KB，PNG 只占 200–600B，而总 VRAM 占用对低端机根本不是瓶颈。

---

## 1. 评分维度

| 维度 | 为什么重要 | 判定方式 |
|---|---|---|
| 最小包体 | 像素小游戏的卖点之一；也是「低配手机装得下」的前提 | 官方发布物 / 官方体积数据实测值 |
| 低端性能 | 目标是 8 年前的中低端 Android 也不掉帧 | 渲染后端（GLES3 vs Vulkan）、2D 合批能力 |
| 移动支持 | iOS + Android 均为硬需求 | 官方是否提供导出目标、是否必须 macOS |
| CLI 可测 | agent 要能「改代码 → 跑测试 → 看结果」闭环 | headless 模式、单元测试框架、CI 导出 |
| 图集/合批 | 决定 draw call 数量，比压缩格式重要得多 | 是否有 atlas + 自动 batching |
| 许可 | 单人项目也要避开法务坑 | 官方 licence 原文 |

---

## 2. 对比总表

| 引擎 | Win 最小包 | Android 最小包 | Web | 许可证 | 移动端成熟度 | CLI/headless |
|---|---|---|---|---|---|---|
| **Godot 4.7** | 空项目 92.8MB → 精简编译 16.7MB → UPX 5.37MB | 空项目 AAB 约 17MB（社区实测） | 42MB → Brotli 2.7MB | MIT | 官方 iOS/Android 导出；iOS 必须 macOS | `--headless`、`-s`、`--export-release` 全部官方 |
| **Phaser 4.2.1** | 引擎 min 1.31MB + 资源 + 壳（Tauri ~2.5–10MB） | 同 JS + Capacitor 壳 | 1.31MB + 资源 | MIT | 靠 Capacitor/Cordova 壳，非原生 | `Phaser.HEADLESS` + Vitest/Playwright，TS 全链路 |
| **Defold 1.14.1** | 3.42MB | 2.41MB（arm64） | 1.26MB（wasm） | Defold License（Apache 2.0 派生） | 官方三端，含主机平台 | `bob.jar` 命令行构建；无官方单测框架 |
| **LÖVE 11.5** | 4.3MB zip | 7.3MB APK | 官方不支持 | zlib/libpng | Android APK 官方发布，iOS 需 Xcode 自建 | `love .` 可跑，无 headless |
| **Bevy** | 约 30MB（社区实测） | 需 cargo-ndk + Gradle 自建 | wasm 偏大 | MIT/Apache-2.0（[repo](https://github.com/bevyengine/bevy)） | 官方列支持，但打包文档缺失 | `cargo test` 极强，移动打包弱 |
| **raylib** | 数 MB 量级（官方无基准） | 支持 | 支持 | zlib/libpng | Android 官方列出，iOS 走 Xcode 工程 | 纯 C，无框架级测试设施 |

---

## 3. 逐项分析

### 3.1 Godot 4.x（GDScript + Compatibility renderer）

当前稳定版 4.7.2（2026-08-18 发布），[官方下载页](https://godotengine.org/download/windows/)；本文引用 stable 文档（4.7）。

**低端性能**：Compatibility 是三者中最低端的渲染后端，官方描述为「适合低端桌面与移动平台」，且**是 web 平台的默认后端**；它走 OpenGL 而非 RenderingDevice，因此在没有 Vulkan/D3D12/Metal 的机器上它是唯一选择（[renderers 文档](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html)）。对纯 2D 像素游戏来说，它没有高级 3D 特性可用（无 volumetric fog、无 SDFGI、无 compute shader），这恰好不是损失。

**设备门槛**（[system requirements](https://docs.godotengine.org/en/stable/about/system_requirements.html)）：导出项目（非编辑器）官方给出的基线是 **1GB RAM、Android 7.0–9.0、iOS 12.0、桌面 2GB RAM / 150MB 磁盘**，并明确说这是「简单 2D 或 3D 项目」的基线。Compatibility 的 GPU 门槛是 OpenGL 3.3（桌面）/ OpenGL ES 3.0（移动），示例设备是 Adreno 306、Mali-T628 —— 这是 2014–2015 年的中端 SoC，符合「极低设备要求」。

**体积**：这是 Godot 最大的短板，也是唯一需要专门做功的项。

- 官方文档只给相对值，不给绝对值：`disable_3d` 约 −15%，`disable_2d` 约 −10%，strip 是 5–10 倍量级且官方构建已默认开启（[optimizing for size](https://docs.godotengine.org/en/latest/engine_details/development/compiling/optimizing_for_size.html)）。
- 社区实测（Godot 4.4 起，逐项裁剪 + 自编译模板）：Windows 空项目 **92.8MB → 21.0MB（未压缩）/ 7.25MB（zip）**，再加 UPX 到 6.36MB；Godot 4.5 换 `optimize=size_extra` 后 **16.7MB → 5.37MB（UPX）**，Web **15.6MB → 3.69MB（zip）**（[popcar 实测](https://popcar.bearblog.dev/how-to-minify-godots-build-size/)）。注意作者自己说明 UPX 会被部分杀软误报，正经项目不建议。
- Android：官方无公开基准，社区测得默认模板 AAB 约 **16.9MB**（[r/godot 实测帖](https://www.reddit.com/r/godot/comments/11qf5gi/exported_aab_file_size_lets_talk_about_it/)）；官方文档说明默认同时打包 `armeabi-v7a` 与 `arm64-v8a`，只留一个 ABI 可再降（[exporting for android](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html)）。
- 社区正在推动「模块化 export template」，正是为了免去自编译（[godot-proposals #10689](https://github.com/godotengine/godot-proposals/issues/10689)）。

结论：**默认 90MB 不是「极小」，但经过一次性模板编译可稳定进 5–10MB 级别**；这一步是 CI 里跑 `scons` 的事，agent 可以做，但出错时排查成本高（作者报告同一套流程重编了约 30 次）。

**CLI / 可测性（Godot 最强项）**：`--headless`（等价 `--display-driver headless --audio-driver Dummy`）、`-s <script>` 跑继承 `SceneTree`/`MainLoop` 的脚本、`--check-only` 只做语法检查、`--export-release` 直接出包，官方明确说是为 CI 准备（[command line tutorial](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)）。单测用 gdUnit4：支持 GDScript + C#、有命令行工具跑 CI、输出 JUnit XML，且有配套 GitHub Action，MIT 许可（[gdUnit4](https://github.com/MikeSchulze/gdUnit4)）。

**iOS 的现实约束**：官方原文「You must export for iOS from a computer running macOS with Xcode installed」（[exporting for iOS](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html)）。这对所有原生引擎（Defold、LÖVE、Bevy）同样成立，不是 Godot 独有。

### 3.2 Phaser 4 + TypeScript

现状：npm `latest` 为 **4.2.1**，仓库 package.json 已是 4.3.0（[jsDelivr 元数据](https://data.jsdelivr.com/v1/package/npm/phaser)、[package.json](https://raw.githubusercontent.com/phaserjs/phaser/master/package.json)）。**MIT 许可**（[LICENSE.md](https://raw.githubusercontent.com/phaserjs/phaser/master/LICENSE.md)），商业化无附加条款。

**体积**：`dist/phaser.min.js` = **1,375,976 B（1.31MB）**，`phaser.esm.min.js` = 1.38MB，arcade-physics 专用构建 1.27MB（[jsDelivr flat 列表](https://data.jsdelivr.com/v1/package/npm/phaser@4.2.1/flat)）。这是全部引擎开销，资源另算。桌面壳用 Tauri（走系统 WebView，社区实测成品二进制多在 2.5–10MB；官方只讲优化手段、不给基准：[Tauri App Size](https://v2.tauri.app/concept/size/)），Android/iOS 用 Capacitor。

**性能**：Phaser 4 重写了渲染器，官方宣称「单 draw call 渲染超过 100 万个动画精灵」（[phaser.io/phaser4](https://phaser.io/phaser4)）。合批规则写得比 Godot 清楚得多：同 shader 家族（quad 家族含 Sprite/Image/BitmapText/粒子）、同 blend、同 filter、同光照配置才会进同一批，默认上限 16384 个 quad（16-bit index 限制），纹理单元通常 8 或 16（[Phaser 4 Rendering Concepts](https://github.com/phaserjs/phaser/blob/master/docs/Phaser%204%20Rendering%20Concepts/Phaser%204%20Rendering%20Concepts.md)）。文档直接给经验值：「draw call 很贵，不要超过几百个」。

**移动端**：没有原生运行时，靠 WebView。好处是 iOS/Android 一套代码 + 一套资源；坏处是低端 Android WebView 的 JS/GPU 表现不稳定，且首次加载要下载、解析 1.3MB JS。

**CLI 可测性（Phaser 最强项）**：`type: Phaser.HEADLESS` 不创建 canvas 也不创建 WebGL，逻辑与主循环照跑，[官方示例](https://phaser.io/oss/examples/v4.1.0/game%20config/view/headless-renderer)；配合 Vitest 做纯逻辑测试、Playwright 做端到端，整套都是 node/npm 生态，agent 改配置、跑测试、看 diff 都最顺手。

### 3.3 Defold

**体积是全场冠军**：官方 `build-size` 仓库直接给出各版本 bundle 实测值（[CSV](https://raw.githubusercontent.com/defold/build-size/master/bundle_report.csv)）。1.14.1：iOS arm64 **1.63MB**、Android arm64 **2.41MB**、Web wasm **1.26MB**、Win64 **3.42MB**。这是空包，但已经把「极小」做到了极致。

**体积优化手段**：官方文档列出可裁剪的模块（Box2D、GUI、粒子、tilemap、LiveUpdate、BasisU 等），并给出各平台的体积门槛：Android AAB 上限 200MB、HTML5 首包建议 ≤5MB、playable ads 2–5MB（[optimization-size](https://defold.com/manuals/optimization-size/)）。文档还给了一条很好的经验：**APK 每增大 6MB，安装转化率下降 1%**。

**图集/合批**：atlas 会自动打包，支持 margin / inner padding / extrude borders 防出血；页面尺寸自动向上取 2 的幂；超大图集可用 `Max Page Size` 分页且「仍然只用一个 draw call」（[atlas 手册](https://defold.com/manuals/atlas/)）。纹理压缩支持 `COMPRESSION_TYPE_BASIS_UASTC`（[optimization-size](https://defold.com/manuals/optimization-size/)）。

**移动端**：官方支持 iOS/Android/HTML5 及主机平台（[defold.com](https://defold.com/)）。

**许可**：Defold License 1.0，源自 Apache 2.0，可商用、可改、可分发，但**不得把引擎/编辑器本身再商业化**，且需随作品附许可证（[licence 页](https://defold.com/license/)）。

**CLI**：`bob.jar` 是官方命令行构建工具，可无编辑器构建与打包（[bob 手册](https://defold.com/manuals/bob/)）。但脚本是 Lua，缺乏像 gdUnit4 那样成熟的官方单测 + CI 方案，agent 写测试要自己搭。

### 3.4 LÖVE（Love2D）

**体积**：官方发布物实测（[GitHub Release API](https://api.github.com/repos/love2d/love/releases/latest)）：`love-11.5-win64.zip` **4.3MB**、win64 exe 4.0MB、Android APK 7.4MB、macOS 9.9MB。Android 另有 embed 版 APK 7.3MB（[love-android releases](https://api.github.com/repos/love2d/love-android/releases/latest)）。

**平台**：官方提供 Windows / macOS / Linux / Android / iOS 包，**Web 不在官方列表内**（[love2d.org](https://love2d.org/)）。许可 zlib/libpng，可商用无限制。

**风险**：最新发布仍是 11.5（2023-12 发布，Windows 包 2024-04 热修），迭代节奏慢；没有 headless 模式，单测只能走纯 Lua（busted 之类），场景/物理相关逻辑很难自动验证。移动端工具链（love-android / Xcode 工程）偏手工。

### 3.5 Bevy / raylib（简评）

- **Bevy**：ECS 设计对 agent 友好、`cargo test` 是全场最强测试体验，但移动端是软肋——官方 issue 指出 `examples/mobile` **没有 Android/iOS 构建说明**（[#19021](https://github.com/bevyengine/bevy/issues/19021)），社区讨论仍在问「何时支持导出」（[#20998](https://github.com/bevyengine/bevy/discussions/20998)）；`cargo-apk` 已弃用，需 cargo-ndk + Gradle 手工接。体积上，社区实测典型 release 构建约 **30.7MB**（[StackOverflow](https://stackoverflow.com/questions/79585343/what-should-the-size-of-a-game-build-be-on-bevy)）。对一个「极小体积 + 移动优先」的项目，这两条都不合格。
- **raylib**：C99、zlib 许可、**零外部依赖**（所有依赖 vendored 在 `src/external`），README 明列 Windows/Linux/macOS/Raspberry Pi/Android/HTML5（[raylib](https://github.com/raysan5/raylib)）。适合原型与工具，但它是「库」不是「引擎」：场景、资源管线、UI、音频流、热重载全要自己写，单人 + agent 的维护成本反而更高。

---

## 4. 领先候选的功能可行性核查

以下以 **Godot（首选）** 与 **Phaser（次选）** 为对象。

### 4.1 Sprite Atlas / draw-call batching

**Godot**：`AtlasTexture` 是官方方案——把一个 `Texture2D` 作为 `atlas`，用 `region` 取子区域，文档明写其价值是「把许多小图塞进一张大图可降低显存开销与渲染调用」（[AtlasTexture](https://docs.godotengine.org/en/stable/classes/class_atlastexture.html)）。注意 `filter_clip` 用于防止邻居像素渗色，像素风必须开。

但**官方没有 4.x 的 2D 合批说明页**（只有 3.5 的旧页面），且存在已知断批问题：`CanvasItem.draw_mesh` 会打断 2D 合批（[godot #117312](https://github.com/godotengine/godot/issues/117312)）。实操建议：**同类精灵共用一张图集 + 不用自定义 `draw_*` 混排 + 用 `CanvasLayer` 分层**，然后用 `--debug` 的 2D draw call 计数验证，不要凭直觉。

**Phaser**：规则完全公开（见 3.2），核心结论是「纹理选择是合批的主要手段」，图集内每个条目至少留 1px padding（[Rendering Concepts](https://github.com/phaserjs/phaser/blob/master/docs/Phaser%204%20Rendering%20Concepts/Phaser%204%20Rendering%20Concepts.md)）。对 2D 像素游戏，这一套比 Godot 更透明、更容易被 agent 推理。

### 4.2 ASTC

只有「移动端 + Forward+/Mobile 渲染器」路径才会用到 ASTC：Godot 的 `Compress > High Quality` 开启后，桌面用 BPTC、移动端用 ASTC；**该开关在 Compatibility 渲染器下实际上不生效**，移动端退回 ETC2（[importing images](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html)）。Android 导出还需要项目设置里打开 `Import ETC2 ASTC`，否则导出会报错并提示 Fix Import（社区记录：[godot #89910](https://github.com/godotengine/godot/issues/89910)、[#106992](https://github.com/godotengine/godot/issues/106992)）。

也就是说：**选了 Compatibility（低端机的正确选择），就等于放弃 ASTC，只剩 ETC2**。这一点很多调研会漏掉。

### 4.3 Basis Universal / KTX2

Godot 在导入面板里提供 `Basis Universal` 模式：加载时转码，磁盘极小、显存小、质量中等（[importing images](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html)）。Defold 也提供 `COMPRESSION_TYPE_BASIS_UASTC`（[optimization-size](https://defold.com/manuals/optimization-size/)）。Basis 的定位是「一份文件，运行时转成各 GPU 的原生格式」，规范与工具在 [basis_universal](https://github.com/BinomialLLC/basis_universal)。

Phaser/浏览器侧没有等价的官方转码管线：浏览器只能通过 `WEBGL_compressed_texture_astc` / `s3tc` 等扩展探测支持的格式（[MDN ASTC 扩展](https://developer.mozilla.org/en-US/docs/Web/API/WEBGL_compressed_texture_astc)），要多份资源 + 运行时探测，复杂度明显更高。

### 4.4 程序化纹理

- **Godot**：`Image.create()` 生成像素 → `ImageTexture.create_from_image()` 上传；另有 `NoiseTexture2D` 直接产出噪声纹理（[ImageTexture](https://docs.godotengine.org/en/stable/classes/class_imagetexture.html)、[NoiseTexture2D](https://docs.godotengine.org/en/stable/classes/class_noisetexture2d.html)）。对像素风，最适合做的是「程序化生成颜色渐变/噪声底纹 + 调色板索引着色」，而不是生成整张图。
- **Phaser**：`DynamicTexture` 支持在运行时向纹理绘制并批量提交命令，可用作实时更新的底图，且「无需 GPU 重上传」（[DynamicTexture.js](https://github.com/phaserjs/phaser/blob/master/src/textures/DynamicTexture.js)）。

两者都够用；Godot 的 `Image` API 更底层、更适合 agent 直接写像素循环。

### 4.5 「Texture Carving」——诚实核查结果

**这个词不是通用术语，我没能找到权威定义，因此不做「发明式」解释。** 检索到的唯一学术来源是：

- Knodt & Gao, *Texture Size Reduction Through Symmetric Overlap and Texture Carving*, ACM TOG 44(1), 2025，[DOI 10.1145/3714408](https://dl.acm.org/doi/10.1145/3714408)。ACM 页面返回 403，正文未能读取，因此**不对其算法细节下结论**。
- 交叉验证：一篇 2026 年的图集打包论文只在参考文献标题里出现该词，并把该工作当作 **UV-unwrapped chart 数据集来源**使用，未给定义（[TABI, arXiv 2602.07782](https://arxiv.org/html/2602.07782v1)）。

从标题与引用方式可合理推断：它是**面向 3D UV 展开网格的贴图尺寸压缩**方向（与 seam carving 同族），**不是** 2D 像素游戏的技术。另一种常见误解是把它当成「图集裁剪/打包（trimming & packing）」——那是另一件事，Defold 的 atlas 文档里叫 **Sprite Trim Mode**（[atlas](https://defold.com/manuals/atlas/)、Godot 里对应 import 的 trim/crop 设置）。

**对本项目的结论**：不适用，不要写进技术方案。

### 4.6 程序化音频 / jsfxr 风格 / chiptune sequencer

- **Godot**：`AudioStreamGenerator` + `AudioStreamGeneratorPlayback.push_frame(Vector2)` 可实时合成；`buffer_length` 默认 0.5s，短则延迟低但易爆音；官方明确说**该类最好从 C# 或 GDExtension 调用，GDScript 下建议用 11025/22050Hz**（[AudioStreamGenerator](https://docs.godotengine.org/en/stable/classes/class_audiostreamgenerator.html)）。这是关键约束：GDScript 实时合成高采样率音频会吃 CPU。
- **jsfxr**：sfxr 的 JS 移植，`sfxr.play()` 走 WebAudio 实时播放，`sfxr.toBuffer()` 出 44100Hz 采样数组，`sfxr.toWave()` 出 WAV dataURI，预设含 pickupCoin/laserShoot/jump 等，**Unlicense（公有领域）**（[jsfxr](https://github.com/chr15m/jsfxr)）。在 Phaser 里几乎零成本接入。
- **chiptune sequencer**：两者都要自己写调度器。Phaser 侧用 WebAudio 的 `OscillatorNode` + `AudioContext.currentTime` 排程最自然；Godot 侧更稳的做法是**离线预生成** `AudioStreamWAV`（把音符渲染成 PCM 一次性塞进 `data`），而不是实时 push —— 这样 8-bit 方波/三角波音序器在低端机上几乎零 CPU 开销。

**判断**：Phaser 在音频上明显更省事（jsfxr 可直接用）；Godot 需要「离线烘焙 + 少量实时合成」的混合策略。

### 4.7 对象池

- **Phaser**：`Group` 内建对象池语义——文档原文「recycled by toggling their `active` and `visible` states, avoiding the overhead of repeated construction and garbage collection」，`maxSize` 为池上限，配合 `get()` / `kill()` / `killAndHide()` 复用子弹与敌人（[Phaser.GameObjects.Group](https://docs.phaser.io/api-documentation/class/gameobjects-group)）。
- **Godot**：没有内置池节点，常规做法是自己维护 `Array` + `PackedScene.instantiate()`，或用社区插件。对几百个实体的规模，GDScript 的对象创建开销可以接受，不需要过度设计。

---

## 5. ASTC / Basis vs 调色板 PNG：给数字

先给一张 512×512 图集（262,144 px）的体积账。显存按 GPU 实际占用算，磁盘按导出文件算：

| 格式 | 位深 | 显存占用 | 备注 |
|---|---|---|---|
| RGBA8888 | 32bpp | **1,024 KB** | Godot Lossless 导入后的显存形态 |
| ASTC 4×4 | 8bpp | 256 KB | 4× 压缩，块内量化 |
| ASTC 6×6 | 3.56bpp | 114 KB | 9× 压缩，像素边缘明显劣化 |
| ASTC 8×8 | 2bpp | 64 KB | 16× 压缩，像素风不可用 |
| ETC2 RGBA8 | 8bpp | 256 KB | Compatibility 移动端的实际选项 |
| ETC2 RGB8 | 4bpp | 128 KB | 无 alpha |
| Basis UASTC | 8bpp | 256 KB + 头部 | 加载时转码，多一次解码成本 |
| Basis ETC1S | ~0.5–1bpp | 32–64 KB | 质量最差，像素风不可用 |

换算依据：ASTC 每 4×4/6×6/8×8 块固定 128 bit（[astc-encoder](https://github.com/ARM-software/astc-encoder)）；ETC2/S3TC 的 4bpp/8bpp 同理；RGBA8888 是 4 B/px。

再看**真实项目规模**。一个 cozy roguelike 假设有 1,500 个唯一的 32×32 精灵/图块：1,500 × 1,024 px = 1,536,000 px ≈ **6.0MB RGBA8888**。而 Godot 导出项目的最低内存基线是 **1GB RAM**（[system requirements](https://docs.godotengine.org/en/stable/about/system_requirements.html)）——6MB 占 0.6%。就算再翻三倍到 18MB，也仍然不是瓶颈。

**关键反直觉点：对「小纹理」，压缩格式在磁盘上是亏的。**

- 一张 32×32 精灵 = 1,024 px。ASTC 4×4 块对齐后仍是 1KB，KTX2 还要加容器头（十几到上百字节）。
- 同样一张 16 色调色板像素图，PNG 8-bit indexed 一般 **200–600B**（PNG 规范支持 1/2/4/8 位索引色，[W3C PNG 3rd Ed.](https://www.w3.org/TR/png-3/)）。
- 也就是说：**磁盘上 PNG 比 ASTC 小 2–5 倍**，只有在显存上 ASTC 才赢 4×。

而 Godot 的导入模型恰好把两者分开了：**Lossless 模式磁盘存 PNG/无损 WebP（很小），运行时解成 RGBA8 显存（较大）**；VRAM Compressed 才是双降但要付质量代价（[importing images](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html)）。官方对像素风的原话是：Lossless 是 pixel art 的推荐设置；VRAM 压缩「应避免用于 2D，尤其是低分辨率纹理，瑕疵明显」。

**所以答案是：不值得。** 具体理由按重要性排序：

1. **收益错位**：压缩省的是显存，而低端机的瓶颈是 CPU/GPU 填充率与 draw call，不是这 6MB。
2. **画质代价最大**：像素风的特征是硬边 + 有限调色板，正是块压缩最不擅长的内容；6×6/8×8 会把 1px 描边糊掉。
3. **磁盘反而变大**：小图被块对齐与容器头吃掉收益；Godot 若要同时支持多平台还得烘焙多套变体（`Import ETC2 ASTC`），`.pck` 直接膨胀。
4. **工程复杂度**：多一套导入规则、多种格式的分支、导入耗时上升，对「一个人 + agent」是纯负担。
5. **Compatibility 渲染器下 ASTC 本来就不可用**（见 4.2），这条直接终结讨论。

**唯一值得考虑 Basis 的场景**：Web 构建要在「首包 ≤5MB」内塞进大量**大尺寸**贴图（背景层、视差层），且愿意接受质量损失。本项目的美术是小图 + 重复图块，用图集 + 复用比压缩有效得多。

---

## 6. 工程约束与风险

| 约束 | 影响 | 出处 |
|---|---|---|
| iOS 构建必须 macOS + Xcode | 纯 Windows 环境无法出 iOS 包，需租 Mac 或云 CI | [Godot iOS 导出](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html) |
| Android 需要 JDK 17 + SDK 35 + NDK | 一次性配置成本，CI 里可固化 | [exporting for android](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html) |
| Godot 精简模板需自编译（SCons/LTO，5–15 分钟一次） | 首次设置重，之后可缓存 | [popcar 实测](https://popcar.bearblog.dev/how-to-minify-godots-build-size/) |
| Godot 官方 2D 合批文档缺失 | 只能靠 profile 验证，不能靠文档推理 | [godot #117312](https://github.com/godotengine/godot/issues/117312) |
| Phaser 移动端依赖 WebView 质量 | 低端 Android 的 WebView 版本碎片化，需要真机矩阵测试 | — |
| Defold/LÖVE 缺少成熟单测生态 | agent 的「改-测」闭环要自己搭 | [bob 手册](https://defold.com/manuals/bob/) |

---

## 7. 推荐

1. **首选：Godot 4.7 + GDScript + Compatibility renderer。** 唯一同时满足三端、官方 CLI/headless、单测框架（gdUnit4）与 5MB 级精简包的方案；2D 玩法逻辑用 GDScript 足够快，热点再上 GDExtension。
2. **首选的主要风险**：默认包体 90MB 级，必须自编译 export template 才能达标；这条链路是 C++/SCons，agent 出错时排查成本高，且上游尚未提供模块化模板（[#10689](https://github.com/godotengine/godot-proposals/issues/10689)）。建议第一周就做一次「空项目 → 5MB」的打通验证。
3. **次选：Phaser 4 + TypeScript + Vite。** 包体天然 1.3MB、合批规则透明、`Phaser.HEADLESS` + Vitest 让 agent 的测试闭环最顺；PWA 先行，Tauri 补桌面、Capacitor 补移动。
4. **次选的主要风险**：移动端是 WebView 壳而非原生，低端 Android 的帧稳定性不可控；且 1.3MB JS 的解析启动时间在旧机上会明显拖慢冷启动。
5. **不建议作为主选**：Defold（体积最优但 Lua/测试生态弱，agent 不友好）、LÖVE（移动工具链老化，无 headless）、Bevy/raylib（移动端打包要自建，违背「单人 + agent」的约束）。
