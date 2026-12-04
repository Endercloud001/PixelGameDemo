# 美术管线调研

> 调研日期：2026-12-04
> 范围：横版 2D 像素风动作 Roguelike（Godot 4.x + GDScript，Compatibility 渲染器，Windows + Android，包体极小），开发者为一人加 AI agent，管线必须可由命令行或脚本驱动。
> 方法：每条事实性结论附一手来源链接（官方文档、官方仓库、许可证原文）。未能取得一手来源的内容明确标注「未验证」，不作为结论使用。
> 说明：本文不涉及任何素材下载，只调研来源与许可；也不复制任何参照作品的资产。

## 0. 结论摘要

- 程序化路线可稳定覆盖地形、道具、UI、特效与整体换色；角色表情与多帧动作难以纯算法达到「可爱」水准。
- 素材补缺只取 CC0；BY-SA、GPL、许可不明一律排除；Aseprite 不可随仓库分发，仅作本机后处理。
- AI 像素画工具未找到能稳定产出风格一致动画帧的方案，不进入主管线。
- 音效可由 jsfxr 的 npm 包批量烘焙；音乐可自写合成或用 Furnace 导出，质量需人工把关。
- 参照作品的调色板、抗锯齿、帧数多数未查到一手资料，已逐项标注。

## 1. 程序化像素美术方案

说明：「画质上限」与「可爱适配」是基于来源能力的综合判断，不是来源直接结论；标注「未验证」的项需在项目里做最小实测。

### 1.1 脚本生成精灵 (Pillow / Godot Image API)

- **Godot Image**：`create_empty`（旧 `create()` 已弃用）、`set_pixel`、`fill_rect`、`blit_rect`、`blend_rect`、`save_png` 足以拼合精灵表；`blit_rect` 的源 alpha 覆盖目标，需混合用 `blend_rect`；没有索引色格式，调色板约束须自行强制；`get_pixel` 比较用 `Color.is_equal_approx()`；放大须传 `INTERPOLATE_NEAREST`。来源：[Image 类文档](https://docs.godotengine.org/en/stable/classes/class_image.html)
- **命令行驱动**：`--headless` 加 `-s <script>` 可运行继承 `SceneTree` 或 `MainLoop` 的脚本，`--check-only` 只做语法检查。来源：[Godot 命令行教程](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)。Image 文档未说明 headless 行为，「headless 下稳定保存 PNG」**未验证**。
- **Pillow**：MIT-CMU 许可，允许任何目的免费使用、复制、修改、分发，须保留版权与许可声明。来源：[Pillow LICENSE](https://raw.githubusercontent.com/python-pillow/Pillow/main/LICENSE)。具体 API 名称本次**未核对官方文档**。
- **评估**：画质上限低到中，适合几何形、道具、UI 图标、特效帧，有机形状难达手绘质感；圆润几何体（史莱姆、星星、气泡）适合可爱风；输入是代码与参数、输出是 PNG，agent 可完全自动化并可 diff。

### 1.2 调色板索引与换色着色器 (palette swap shader)

- **做法**：精灵画成索引图（像素值代表调色板序号），着色器用 `sampler2D` 调色板纹理查表还原；换一张调色板即可做敌人变体、受击闪白、昼夜，包体几乎为零。
- **写法依据**：`uniform sampler2D palette : source_color, filter_nearest, repeat_disable;`，`source_color` 在 Forward+ 与 Mobile 下用于 sRGB 纹理，`filter_nearest` 避免条目间插值。正确名称是 `source_color` 而非 `hint_source_color`；该页未文档化 `texelFetch()`，`texture()` 完整签名在「内置函数」页，**未抓取**。来源：[着色语言参考](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shading_language.html)
- **导入**：索引图须用 Lossless，2D 下避免 VRAM Compressed（低分辨率纹理有明显瑕疵）；过滤与重复模式不再是导入选项，由 CanvasItem 属性设置。来源：[导入图像文档](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html)。引擎无索引色格式，「索引图」实为普通 RGBA8 或 L8 纹理，约定需自己维护。
- **调色板来源**：Lospec 提供 JSON（`name`、`author`、`colors`）与 CSV，如 `https://Lospec.com/palette-list/greyt-bit.json`；该页未给出调色板许可，使用前须确认，自建调色板无此问题。来源：[Lospec API](https://lospec.com/palettes/api)
- **评估**：不决定画质，只保证颜色一致与低成本变体；低饱和暖色调色板很适合可爱温馨风；调色板是文本或几像素 PNG，agent 可自动化。

### 1.3 程序化图块与地形 (WFC / 噪声加规则)

- **WFC**：输出格子起初可为任意图案，反复「观察」（选香农熵最低区域，按输入频率加权坍缩）与「传播」，直到全部确定；出现矛盾则该轮失败，仓库称矛盾在实践中很少见，但判定非平凡输出是否存在是 NP 难。**简单图块模型**由图块列表与邻接关系初始化，无需样例图；**重叠模型**从样例位图提取 N×N 图案（通常 N=3）。来源：[mxgmn/WaveFunctionCollapse](https://github.com/mxgmn/WaveFunctionCollapse)
- **许可**：参考实现为 MIT（Maxim Gumin, 2016），样例图像与图块不属于软件部分，不能默认可用。来源：[WFC LICENSE](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/LICENSE)。WFC 只管「怎么摆」，图块仍需来源；可用 GDScript 自行实现，该仓库的语言与 Godot 集成方式**未核实**。
- **噪声加规则**：`FastNoiseLite` 提供 simplex、simplex smooth、cellular、Perlin、value cubic、value，含 `seed`（默认 0）、`frequency`（默认 0.01）与 fractal 参数。来源：[FastNoiseLite 文档](https://docs.godotengine.org/en/stable/classes/class_fastnoiselite.html)。文档未明说同 seed 必得同输出，**确定性须用固定种子回归测试确认**。典型做法是噪声连续场按阈值映射图块类别，再用邻接规则与 autotile 修补边界（经验判断）。
- **评估**：画质取决于图块本身；圆润、色块大的可爱地形适合规则拼接；纯代码与数据，固定种子可复现，agent 完全可自动化。

### 1.4 程序化角色 (部件拼装 / 骨骼动画加像素化)

- **部件拼装**：身体、头、耳、尾、表情、配饰拆成小图，脚本按锚点叠加输出精灵表，用 `blit_rect` 或 `blend_rect`（或 Pillow）合成，换色用 1.2 节着色器；动画用固定偏移表（呼吸、弹跳、挤压拉伸），帧数少且天然可爱。局限：部件本身仍需来源，只解决变体数量，不解决单个部件好不好看（经验判断）。
- **骨骼加像素化**：Godot 用 `Skeleton2D`、`Bone2D` 与 `Polygon2D` 蒙皮，在 UV 编辑器勾勒轮廓、指派骨架、绘制权重，弯曲处须加内部顶点。来源：[2D 骨骼动画文档](https://docs.godotengine.org/en/stable/tutorials/animation/2d_skeletons.html)。文档所述每步都在编辑器界面完成，**脚本化搭建骨架与蒙皮未验证**，类参考未抓取。
- **像素化**：Godot 推荐像素画用 `viewport` 拉伸加 `integer` 缩放模式，640×360 基准可整除缩放到 720p 至 4K。来源：[多分辨率文档](https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html)。该页未讨论把骨骼动画实时降采样为像素风，其画质与性能**未验证**；骨骼变形易产生像素大小不一致（mixels），须降采样加调色板量化（经验判断）。
- **评估**：部件拼装画质中、风格适合、完全可自动化；骨骼加像素化画质中到高，但像素一致性需额外处理，脚本化搭建未验证。

### 1.5 Aseprite 命令行、脚本与许可证

- **命令行**：`--batch` 无界面运行，`--save-as` 另存，`--preview` 仅预览；`--sheet`、`--sheet-type`（horizontal、vertical、rows、columns、packed）、`--split-layers`、`--split-tags`、`--tag`、`--trim`、`--scale` 导出精灵表；`--data` 配 `--format json-hash|json-array` 输出元数据；`--palette`（需 v1.2-beta2）、`--color-mode rgb|grayscale|indexed`、`--dithering-algorithm`、`--dithering-matrix` 管调色板与索引色；`--script`、`--script-param name=value` 运行 Lua。部分选项有版本要求（`--split-grid`、`--export-tileset` 需 v1.3-beta21）。该页示例有写作单横线的，以所用版本 `--help` 为准。来源：[Aseprite CLI 文档](https://www.aseprite.org/docs/cli/)
- **Lua API**：自 v1.2.10 提供 Image、Sprite、Palette、Cel，`Sprite:saveCopyAs()` 可直接写盘；概览页无逐方法说明，CLI 页给出 `aseprite -b --script ...` 示例，说明批处理下运行脚本受支持；`os.execute`、`io.open` 会弹权限确认，对无人值守流水线可能是障碍，**未实测**。来源：[Lua API 概览](https://www.aseprite.org/api/)
- **许可（重点）**：2016 年 8 月起 GPLv2 被 EULA 取代，不能再分发编译版；可下载源码自行编译并个人使用，可用其制作商业游戏素材，自己创作的精灵与动画可用于任何产品。来源：[Aseprite FAQ](https://www.aseprite.org/faq/)。EULA 禁止向第三方分发副本、出租、反向工程，评估版可自由分发，没有关于用户作品归属的条款。来源：[Aseprite EULA](https://github.com/aseprite/aseprite/blob/main/EULA.txt)。源码 `LICENSE.md` 两次抓取均 404，结论以 FAQ 与 EULA 为准。
- **含义**：Aseprite 不能随仓库分发，也不能让 CI 镜像取得副本，每台使用机器须各自购买或自行编译，只作开发者本机工具；EULA 与 FAQ 对 agent 在本机调用未发现限制，但这是未发现而非明确允许。
- **评估**：画质上限最高、很适合可爱风；导出、换调色板、转索引色、打包精灵表均可命令行完成，作画仍靠人工或脚本逐像素生成。适合作后处理与打包工具，不适合作程序化生成核心。

### 1.6 方案对比

| 方案 | 画质上限 | 可爱适配 | agent 自动化 | 主要风险 |
|---|---|---|---|---|
| Pillow / Godot Image 脚本 | 低到中 | 中，圆润几何体可行 | 完全可行，headless 未验证 | 有机形状难达手绘质感；无索引色格式 |
| 调色板着色器 | 不决定画质 | 高 | 可行 | 索引图约定需维护，导入须 Lossless |
| WFC / 噪声加规则 | 取决于图块 | 高 | 完全可行 | 噪声确定性需回归测试 |
| 部件拼装 | 中 | 高 | 完全可行 | 部件仍需来源，动作偏僵 |
| 骨骼加像素化 | 中到高 | 中到高 | 脚本化搭建未验证 | 像素大小不一致 |
| Aseprite CLI | 最高 | 高 | 后处理可行，作画靠人工 | EULA 禁分发，权限弹窗未实测 |

小结：纯程序化可稳定覆盖地形图块、特效、UI、道具与整体换色；角色主体的可爱表情与动作难达手绘水准，折中是程序化生成大部分资源，角色用部件拼装加少量人工修整，素材库补缺，取舍见第 6 节。

## 2. 免费素材来源与许可证

### 2.1 许可证对照

以下来自许可证官方 deed（摘要，具法律效力的是完整法律文本），不构成法律意见。

| 许可证 | 商用 | 改作 | 署名 | 其他义务 | 来源 |
|---|---|---|---|---|---|
| CC0 1.0 | 允许 | 允许 | 不要求 | 不含专利与商标权；肖像权、隐私权仍有效 | [CC0 deed](https://creativecommons.org/publicdomain/zero/1.0/) |
| CC BY 4.0 | 允许 | 允许 | 要求 | 署名含作者、版权与许可声明、素材链接；链接许可证并标明修改；不得加 DRM 等限制 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| CC BY-SA 4.0 | 允许 | 允许 | 要求 | 同 CC BY，另要求你的贡献以相同或兼容许可证发布 | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| OGA-BY 3.0 | 允许（含销售） | 允许，须标明修改 | 要求 | 附许可证副本或链接；不得暗示背书；第 8(g) 条允许按 CC-BY 3.0 共享 | [OGA-BY 3.0](https://static.opengameart.org/OGA-BY-3.0.txt) |

对本项目的含义（经验判断）：
- CC0 可直接使用，仍建议登记来源。
- CC BY 与 OGA-BY 须在游戏内致谢并标明修改，Windows 与 Android 版都要有展示位置。
- CC BY-SA 的传染范围在 deed 中表述为「你的贡献」，整个游戏是否被视为改作没有明确答案，建议默认不用。
- GPL 素材未取得一手来源，仅见论坛说法，建议直接排除。
- OpenGameArt 官方 FAQ 两次抓取均 403，只有论坛二手讨论（[示例](https://opengameart.org/comment/45093)），其对 DRM 平台限制与 BY-SA 范围的说法存在争议，落地前需自行读官方 FAQ 与素材页。
- OpenGameArt 上的 CC-BY 多为 3.0 版，本次核验的是 4.0 deed，使用 3.0 素材应读对应版本。

### 2.2 来源

- **Kenney**：支持页称全部资产页素材为 CC0，可商用，不要求署名，署名自愿，不要单独使用站点标志；每个下载包内有许可证文件，需核对。来源：[Kenney 支持页](https://kenney.nl/support)。风格偏简洁，是最稳妥的补缺来源，可爱程度须逐包目视挑选（经验判断）。
- **itch.io CC0 分类**：约 2,966 条，可按类型、风格、引擎与「AI 辅助」筛选；CC0 不等于免费，部分素材标价；该页未说明单个素材页如何展示许可证，每件须在素材页与下载包内确认。来源：[itch.io CC0 素材](https://itch.io/game-assets/assets-cc0)
- **OpenGameArt**：接受 CC0、CC-BY、CC-BY-SA、OGA-BY、GPL 等，许可混杂；只筛 CC0，其次 OGA-BY 与 CC-BY，逐件核对标注。
- 未调研：Lospec 素材站、其他合集站、AI 生成素材站。

### 2.3 署名管理建议（工程实践判断）

1. **台账**：维护机器可读的 `assets/CREDITS.json`，由脚本在引入素材时追加，字段含 `id`、`title`、`author`、`source_url`、`license`（标准标识）、`license_url`、`retrieved`、`modified`（修改说明）、`files`。
2. **许可闸门**：允许 CC0、CC BY、OGA-BY；默认拒绝 CC BY-SA、GPL、非商业、许可不明；脚本校验 `license` 不在名单内则拒绝写入。
3. **自动致谢**：构建时由台账生成游戏内致谢文本与随包的 `THIRD_PARTY_LICENSES.md`；CC BY 与 OGA-BY 条目必须含作者、标题、来源、许可证名称与链接及修改说明。
4. **保留证据**：素材页许可证标注存档到 `assets/license_evidence/`，下载包内许可证文件原样保留（可追溯性建议，非明文要求）。
5. **自制素材也登记**：程序化素材记录生成脚本与种子，便于重现。
6. **发版前复核**：校验文件存在、许可仍在名单内、致谢与台账同步。

## 3. 开源或本地运行的像素画 AI 工具

说明：未做任何生成实验，画质与一致性判断全部来自模型卡、作者自述和搜索摘要（二手信息），已标注。

- **nerijs/pixel-art-xl**：SDXL 1.0 上的 LoRA，模型卡声明 `creativeml-openrail-m`，建议用最近邻缩小 8 倍得到像素级精确结果，并用修正版 VAE，无需触发词，无单独局限性章节。来源：[模型卡](https://huggingface.co/nerijs/pixel-art-xl)
- **SDXL 基础模型**：CreativeML Open RAIL++-M；局限包括无法渲染可读文字、组合任务差、人物面部可能不当、自编码有损。来源：[SDXL base 1.0](https://huggingface.co/stabilityai/stable-diffusion-xl-base-1.0)。LoRA 与基础模型许可标注不同，稳妥做法是同时满足两者；其他像素画 LoRA（如 [thliang01/pixel-art-sdxl-dora-v0-9](https://huggingface.co/thliang01/pixel-art-sdxl-dora-v0-9/blob/main/README.md)）须逐个核对模型卡。
- **输出许可（OpenRAIL 系）**：许可方不对输出主张权利，但使用者对输出及后续使用负责；无禁止商用条款，附件 A 列出使用限制（违法、伤害未成年人、骚扰诽谤、医疗建议、司法执法预测等）；限制须随模型或衍生物再分发而传递，本项目只分发输出图片，通常不触发（对摘要的解读，非法律意见）。来源：[CompVis LICENSE](https://raw.githubusercontent.com/CompVis/stable-diffusion/main/LICENSE)、[SDXL 1.0 LICENSE](https://raw.githubusercontent.com/Stability-AI/generative-models/main/model_licenses/LICENSE-SDXL1.0)
- **Retro Diffusion**：付费闭源的 Aseprite 扩展（搜索摘要称完整版 65 美元、Lite 20 美元，需 Python 3.10 或 3.11），非开源；商用条款**未确认**；作者自述无动画工具、做不出精灵表。来源：[商店页](https://astropulse.itch.io/retrodiffusion)（摘要转述）
- **动画帧一致性：不能稳定产出**。依据：Retro Diffusion 作者自述不支持动画；开源工作流 [Animyth](https://github.com/Cospero/Animyth) 自评一致性 4.5/5、仍需手工修整 3.9/5，且依赖 GPT-4 接口与 CivitAI 模型，并非纯本地；通用 SD 模型卡称无原生时间一致性（[InkNoir Core](https://huggingface.co/YunusTAS13/InkNoir-Core)，旁证）。固定种子、ControlNet、img2img 等补救手段对少调色板整数网格像素画是否有效**未验证**。
- **未调研**：AI 生成图像的版权归属、Steam 与 Google Play 的 AI 披露要求，发行前需单独确认。
- **评估**：静态单图中等，需降采样与调色板量化；动画帧一致性低；推理需 GPU 与大模型文件，不符合包体极小、一人开发的约束。
- **建议**：AI 生成不进入主管线，最多用于概念参考或静态图标草稿，且经后处理与人工筛选。

## 4. 参照作品的像素风特征（仅风格分析）

说明：只做风格分析，不复制资产。三部作品的一手技术资料很少，「未查到」表示本次没有找到可靠来源，不用记忆填补。Sephiria 的搜索与 Steam 页面均无分辨率、调色板、帧数。

| 维度 | Celeste | Isaac (Rebirth) | Sephiria |
|---|---|---|---|
| 逻辑分辨率 | 320×180 | 480×272 | 未查到 |
| 调色板规模 | 单角色约 12 色（含透明，第三方教程计数） | 未查到 | 未查到 |
| 抗锯齿处理 | 未查到 | 固定内部分辨率后整体放大（玩家帖） | 未查到 |
| 动画帧数 | 未查到 | 未查到 | 未查到 |
| 画风 | 无黑色描边、少阴影的扁平色块 | 手绘像素风，与原版 Flash 矢量风不同 | Steam 标签：Pixel Graphics、Cute、2D |

来源（均为二手或搜索摘要转述，未逐篇核对）：
- Celeste 分辨率：开发者表述见 [Gigazine](https://gigazine.net/gsc_news/en/20200317-celeste-action-feel-things)；12 色见 [Adafruit 教程](https://learn.adafruit.com/makecode-arcade-pixel-art-sprites/pixel-art-fundamentals)；无描边与分区配色来自论坛评论。
- Isaac 480×272：[PlayStation LifeStyle](https://www.playstationlifestyle.net/?p=329527)；固定内部分辨率见 [Steam 社区帖](https://steamcommunity.com/app/250900/discussions/0/613941122537309138)。
- Sephiria：[Steam 商店页](https://store.steampowered.com/app/2436940)，仅有标签与描述。

可归纳的特征（经验判断）：低逻辑分辨率加整数倍放大；有限调色板加扁平色块更易保持可爱与一致，也更适合程序化与换色。Godot 文档称 640×360 可整除缩放到 720p 至 4K，来源：[多分辨率文档](https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html)。建议在 320×180 与 480×270 中各做小样后冻结。

未完成项：三部作品的调色板、抗锯齿与各动作帧数，需人工看预告片与截图统计，或查开发者访谈。

## 5. 程序化音乐与音效

说明：jsfxr、Godot 音频类、Furnace 有来源；自写合成与离线烘焙流程为综合判断，已标注。

- **jsfxr**：Dr. Petter 的 sfxr 的 HTML5 移植，预设含 `pickupCoin`、`laserShoot`、`explosion`、`jump`、`random`，许可证为 The Unlicense。npm 包 `jsfxr` 可给出采样数组（`sfxr.toBuffer`，默认 44100 Hz）与 WAV data URI（`sfxr.toWave(sound).dataURI`）；README 没有写文件步骤，需自行解码写出 `.wav`，也没有记载命令行接口（`sfxr-to-wav` 条目用法未核实）。来源：[chr15m/jsfxr](https://github.com/chr15m/jsfxr)
- **可行性判断（综合判断，未实测）**：Node 脚本批量调用预设或固定参数，解码 data URI 写成 WAV 后导入 Godot，agent 可完全自动化；参数 JSON 入库以保证可复现。
- **Godot 烘焙**：`AudioStreamWAV` 可由 `PackedByteArray` 构建（`data`、`format`、`mix_rate`、`stereo`，可设循环点，8 位须为有符号字节）；`save_to_wav(path)` 只支持 8 位与 16 位 PCM，不支持 IMA ADPCM 与 QOA。来源：[AudioStreamWAV 文档](https://docs.godotengine.org/en/stable/classes/class_audiostreamwav.html)。该方法在 `--headless` 下是否可用**未验证**。
- **AudioStreamGenerator**：面向实时推送（`push_frame()`，缓冲默认 0.5 秒），文档称 GDScript 只在较低 mix rate 下可行，且没有讨论离线渲染，因此只适合运行时合成，不适合作烘焙工具。来源：[AudioStreamGenerator 文档](https://docs.godotengine.org/en/stable/classes/class_audiostreamgenerator.html)
- **包体**：16 位、44100 Hz、单声道约每秒 88 KB（算术：44100×2 字节）。音效应极短或降采样（文档称低频内容可用 22050 或 32000）；音乐用短循环段，不烘焙长曲。
- **Chiptune 音乐**：Furnace 为 GPL（2 或更高）tracker，支持整曲、按芯片、按声道导出音频，`BUILD_GUI=OFF` 可只构建无界面播放器；渲染 WAV 的命令行参数**未查到**，需查官方文档。来源：[tildearrow/furnace](https://github.com/tildearrow/furnace)（搜索摘要转述，该页未直接打开）。其导出音频是否受 GPL 约束**未确认**；作为开发机工具而非随游戏分发，通常不引入 GPL 义务（经验判断，非法律意见）。
- **自写合成**：方波、三角波、噪声通道加简单包络与音序，生成短循环 PCM 是可行的小工程，无对应一手来源，工作量需实测。
- **评估**：音效程序化可行性高，适合「可爱」风格（选高音域、柔和包络预设）；音乐可行但调性与「温馨」感需人工试听把关。两者都在台账登记脚本与种子（见 2.3 节）。

## 6. 推荐管线与最大风险

以下为基于第 1 至 5 节的综合判断，不是来源的直接结论。

1. 分辨率：先在 320×180 与 480×270 中各做一张小样，选定后冻结；Godot 使用 `viewport` 拉伸加 `integer` 缩放，导入一律 Lossless。
2. 调色板：自建一套低饱和暖色调色板（约 16 至 32 色），精灵画成索引图，用调色板着色器换色；Lospec 调色板须先确认使用条款。
3. 主体资源：用 Pillow 或 Godot Image 脚本生成圆润几何体、道具、UI、特效帧，固定种子，脚本与种子入库。
4. 地形：噪声加规则，辅以简单图块模型的 WFC，自行用 GDScript 实现，图块自绘或来自 CC0。
5. 角色：部件拼装加偏移表动画（挤压拉伸、弹跳），少量关键帧人工修整；骨骼加像素化暂不采用，原因是脚本化搭建骨架未验证。
6. 补缺素材：只取 CC0（Kenney、itch.io CC0 分类），经许可闸门写入 `assets/CREDITS.json`，由脚本生成致谢；排除 BY-SA、GPL 与许可不明素材。
7. Aseprite：仅作开发者本机的后处理与打包工具（索引色转换、精灵表与 JSON 导出），不随仓库分发，不作为必需依赖。
8. 音频：音效用 jsfxr 的 npm 包经 Node 脚本批量生成 WAV；音乐用自写方波、三角波、噪声合成短循环，或用 Furnace 在开发机导出；AI 像素画不进入主管线。
9. 开工前先做四项最小实测：headless 下 Image 保存 PNG、FastNoiseLite 固定种子的确定性、`save_to_wav` 的 headless 可用性、Aseprite 无人值守脚本是否弹权限框。
10. **最大风险**：纯程序化难以稳定产出「可爱」的角色表情与多帧动作，画面可能偏几何而缺少温度；其次是上述四项未验证假设一旦失败，需要回退到人工作画或素材库。


## 附录：来源核验状态

本节列出未取得一手来源或来源不完整的项目。

- 抓取失败：Aseprite `LICENSE.md`（404，改以 FAQ 与 EULA 为准）；OpenGameArt 官方 FAQ（403，仅有论坛二手讨论）；OpenRAIL-M 的 Hugging Face Space 页（无正文，改用 CompVis 仓库 LICENSE 摘要）。
- 只有搜索摘要、未逐篇打开：Isaac Rebirth 的 480×272、Celeste 的 12 色与 starMorph 帧、Retro Diffusion 的价格与能力、Animyth 自评分数、Furnace 的许可证与导出能力、OpenGameArt 论坛许可证讨论。
- 文档页未给出：Godot 的 `Image` 在 headless 下的行为、`FastNoiseLite` 的确定性、`Skeleton2D` 脚本化搭建、`save_to_wav` 在 headless 下的可用性、`texelFetch()` 语法；Aseprite 无人值守脚本的权限提示；Lospec 调色板许可；itch.io 单素材页的许可展示。
- 本次未调研：Pillow 官方 API、AI 生成图像的版权与商店披露要求、CC BY 3.0 deed、GPL 素材一手条款、Sephiria 与 Isaac 的调色板和帧数。
- 约定：「未验证」表示需最小实测；「未查到」表示没有可靠来源；「经验判断」「综合判断」表示不是来源的直接结论。
