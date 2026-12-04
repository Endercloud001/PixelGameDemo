# Web 构建方案调研

**项目**：2D 横版像素风动作 roguelike（Godot 4.x + GDScript，后端固定 Compatibility）　**要回答**：Web 版仅作开发与试玩用途，成本多少、值不值得
**调研日期**：2026-12-05　**Godot 稳定版本**：4.7.2（[官方下载页](https://godotengine.org/download/windows/)，2026-08-18）　**方法**：官方文档 / 发布说明 / 仓库源码为一手，社区数据单独标注

## 0. 结论先行

1. **可行，且是配置最省的一条导出链**：只需 export template；4.3 起单线程为默认，不需要 COOP/COEP 响应头，也不需要 SharedArrayBuffer（[官方文档](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html)）。
2. **体积不小，但比原生安装包小**：官方公布 4.3 Web `.wasm` 约 40MB 未压缩、Brotli 后约 5MB（[官方发布说明](https://godotengine.org/article/progress-report-web-export-in-4-3/)）。首屏约 5MB（wasm）+ 1MB 级（pck），仍小于 Windows 空包 82MB。
3. **手机浏览器上只能算「能跑」**：官方原文说原生导出「will always perform better by a significant margin」；4.5 起官方模板只为支持 WebAssembly SIMD 的浏览器构建，iOS 侧这条线是 16.4。Web 版不能作为手机端验收依据，这与项目定位一致。
4. **收益只集中在一件事**：把「让别人试玩」从「传 exe / apk + 教安装」降成「发链接」。对一人 + agent 的团队，这是唯一值得付的代价。
5. **建议做，但按「可选产物」做**：不进主 CI 的必过门禁，只加一条导出脚本 + 一个本地静态服务命令，不做 PWA、不做自动部署。

## 1. 官方支持状态与前置条件

| 项 | 事实 | 证据 |
|---|---|---|
| 支持状态 | 官方导出目标；**C# 项目不能导出 Web**（「Projects written in C# using Godot 4 currently cannot be exported to the web」） | 官方 |
| 渲染后端 | 「Godot 4 can only target WebGL 2.0 (using the Compatibility rendering method)」；Forward+ / Mobile 在 web 不支持 | 官方 |
| WebGPU | 「Godot currently does not support WebGPU」，而它是 Forward+/Mobile 上浏览器的前置 | 官方 |
| 导出模板 | 必须安装与引擎版本匹配的 export template；`--export-release` 要求 `godot` 是编辑器二进制 | 官方 |
| Thread Support | 导出选项，**默认关闭**。「Since Godot 4.3, Godot supports exporting your game on a single thread」，单线程是「the preferred and now default way」 | 官方 |
| 开线程的代价 | 多线程构建依赖 **SharedArrayBuffer**，需 secure context + `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: require-corp`；缺头且无 workaround 则「the project will not run」 | 官方 |
| 替代 workaround | PWA > Enable 用 service worker 模拟这两个头，仍需 secure context；itch.io / Poki / CrazyGames 因此更适配单线程 | 官方 |
| MIME | `.wasm` 必须为 `application/wasm`，否则「can prevent some start-up optimizations」 | 官方 |

**本项目取单线程、不开 PWA**，前置条件退化为「装了模板 + MIME 正确」。

## 2. 产物体积

| 构件 | 数字 | 证据 |
|---|---|---|
| 官方 Web `.wasm`（4.3） | 约 **40MB 未压缩**，Brotli 后约 **5MB** | 官方发布说明（2024-05） |
| gzip 压缩比 | 「down to around a quarter of its original size with gzip compression」 | 官方文档 |
| 官方指引 | 不给 MB 级目标，只说 `.wasm` / `.pck`「usually large in size」，建议服务器端压缩，Brotli 优于 gzip | 官方 |
| 自编译精简模板 | Web **15.6MB → 3.69MB（zip）** | 二手（[popcar 实测](https://popcar.bearblog.dev/how-to-minify-godots-build-size/)，4.5 + 逐项裁剪 + `optimize=size_extra`） |
| 典型拆解 | `index.wasm` 37.68MB / `index.pck` 0.70MB，体积 98% 是引擎 | 二手（[obstudio](https://obstudio.org/blog/godot-web-export-size/)） |
| Windows 对照 | 4.3 模板 **81MB**（4.2.2 为 67MB）；内嵌 pck 的 exe 实测 **82,151 KB** vs **67,984 KB** | 官方仓库 [issue #96088](https://github.com/godotengine/godot/issues/96088) |
| Android 对照 | 官方空包数字**未查到**；社区实测空项目 AAB 约 17MB；走 Build Template 自建可膨胀到 300MB+ | 二手 / [issue #104137](https://github.com/godotengine/godot/issues/104137) |

Web 产物与 25MB / 30MB 两条预算无关，不应计入移动端指标；但首屏 6–8MB（推算）意味着「打开链接到可玩」要几秒，不适合当验收环境。

## 3. 移动端浏览器的实际表现

| 问题 | 可查事实 | 证据等级 |
|---|---|---|
| WebGL2 覆盖率 | 全球 **97.26%**；Chrome for Android 支持，iOS Safari 15+，Opera Mini 全版本不支持 | 一手统计（[caniuse WebGL2](https://caniuse.com/webgl2)） |
| WASM SIMD 覆盖率 | 全球 **96.75%**；iOS Safari **16.4+** | 一手统计（[caniuse wasm-simd](https://caniuse.com/wasm-simd)） |
| 隐性门槛 | 4.5+ 官方模板只为 SIMD 浏览器构建 → **iOS < 16.4 跑不起来**（由前两行推出，官方未逐版本声明） | 推论 |
| 地址空间 | 源码只允许 `wasm32`（`supported_arches = ["wasm32"]`），无 MEMORY64；理论上限 4GiB（2³² 字节 / 64KiB 页） | 一手（[detect.py](https://github.com/godotengine/godot/blob/master/platform/web/detect.py)、[MDN](https://developer.mozilla.org/en-US/docs/WebAssembly/Guides/Understanding_the_text_format)） |
| 初始内存 | `-sINITIAL_MEMORY=32MB`（编辑器构建强制 64MB），`-sSTACK_SIZE=5120KB`，`-sALLOW_MEMORY_GROWTH=1` | 一手（同上源码） |
| 上限 | 开线程时显式 `-sMAXIMUM_MEMORY=2048MB`；单线程不设，走 Emscripten 默认 | 一手（同上源码） |
| iOS 实际内存上限 | 无官方数字；社区报告 200–500MB，超限时 WebContent 进程被杀、表现为标签页重载而非可 catch 的异常 | 社区经验 |
| Safari 的 WebGL2 | 「Safari has several issues with WebGL 2.0 support that other browsers don't have」，官方建议 Chromium 或 Firefox；4.3 发布说明承认 Safari 会因「using significant memory」重载官方 demo | 一手 |
| 低端 Android 帧率 | 无官方基准；社区反映 2D web 导出在低端机掉帧，主因是 stretch 按原生分辨率渲染 | 社区经验 |

「能打开、能操作」是可查的（WebGL2 + SIMD 覆盖到位）；「稳定 60fps」查不到任何权威数字，只能真机测。

## 4. 渲染后端与音频

**渲染**：Compatibility 在 web 上即 WebGL2，而 WebGL2 是 OpenGL ES 3.0 的浏览器绑定（[MDN](https://developer.mozilla.org/en-US/docs/Web/API/WebGL2RenderingContext)）。与桌面 OpenGL 的实质差异：

- 没有 compute shader、SSBO、image load/store（ES 3.1/3.2 一律没有）；没有 buffer mapping 与 primitive restart；浮点渲染目标要 `EXT_color_buffer_float` 类扩展。
- 上限（纹理尺寸、varying 数量）随 GPU 浮动，不是 ES 3.0 最低值；**上下文可能随时丢失**（`webglcontextlost`），原生 GL 不会遇到。
- Godot 侧不受影响：Compatibility 缺失的 SDFGI、volumetric fog、compute、MSAA 2D、TAA/FXAA/SMAA 对纯 2D 像素游戏本就用不上；2D 与核心 3D 特性「fully present」，需留意的是 RGBA8 精度与 low dynamic range（[renderers](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html)）。

**音频**：4.3 起 web 默认 **Sample** 播放类型（`audio/general/default_playback_type` 在 web 解析为 Sample）。官方限制很具体：

- 不支持 AudioEffects、混响、多普勒、程序化音频生成；定位音频「may not always work correctly」；只有 WAV / Ogg Vorbis / MP3 可注册为 sample。
- 换 **Stream** 可拿回全部特性，代价是更高延迟，「especially when thread support is disabled」。
- **自动播放策略**：浏览器阻止有声自动播放，需一次点击/按键/触摸（建议加 splash 屏）。Chrome 规则是「muted autoplay is always allowed」，有声需用户已与域名交互、MEI 达标或站点已装为 PWA；`AudioContext` 在交互前为 `suspended`（[Chrome 官方博客](https://developer.chrome.com/blog/autoplay)）。具体延迟毫秒数**未查到**。

## 5. 维护成本

| 环节 | 需要做什么 | 评价 |
|---|---|---|
| 一次性 | 装匹配版本模板；写 `Web` preset 并勾 Runnable | 与 Windows/Android 同量级 |
| 每次发版 | `godot --headless --path . --export-release "Web" build/web/index.html`；产物 html/js/wasm/pck，**不能改名** | 一条命令，可脚本化 |
| 托管 | 任意静态服务器 + 正确 MIME；官方 `serve.py` 仅供测试 | `npx serve` 即可 |
| CI | 官方**无** CI 镜像（[提案 #1411](https://github.com/godotengine/godot-proposals/issues/1411) 未落地），事实标准是社区 `abarichello/godot-ci`；导出本身 `--headless` 可用 | 可自动化，需接受社区镜像 |
| 调试 | 一键部署起本地服务器（端口 8060，仅 localhost）；「Deploy with Remote Debug」**只在本机 localhost 可用**（[issue #87547](https://github.com/godotengine/godot/issues/87547)）；断点靠浏览器 DevTools，无原生 profiler | 比原生弱一档 |
| 与原生差距 | 无法复现 GPU 驱动差异、无法用 RenderDoc 类工具、没有 OS 级性能计数器；性能数字不可迁移到手机 | 本质限制 |

## 6. 替代方案对比

先澄清：**itch.io 不是构建方式，是托管渠道**。真正的选项是「只做原生」与「做 Web 构建」，itch.io 只是 Web 产物的一种分发方式。

| 方案 | 一次性成本 | 每次发版 | 试玩体验 | 风险 |
|---|---|---|---|---|
| 只做原生 | 0 | 已有流程 | 传 30MB exe 或 apk；Windows 有 SmartScreen，Android 要开「未知来源」 | 反馈转化率最低 |
| Web + 自建静态服务 | 装模板 + 脚本，约半天 | 1 条命令 + 起服务 | 局域网发 IP；外网要开端口或隧道 | MIME 配错就白屏 |
| Web + itch.io | 同上 + 注册 + butler 登录，约一天 | `butler push build/web user/game:html5` | 一个链接，可设私有页给指定人 | 免费额度：解压后共 500MB、单文件 200MB、1000 文件；只对 html/js/css/svg/wasm/pck 自动 gzip，Brotli 需以 `.br` 后缀上传（[HTML5 规则](https://itch.io/docs/creators/html5)、[butler](https://itch.io/docs/butler/)） |

两者增量都在 1 人日以内，远小于一次美术返工。

## 7. 结论

**利**

1. 试玩分发从「传包 + 指导安装」降到「发链接」，对招募外部反馈是数量级改善。
2. 构建链与现有 CLI 同构：`--headless --export-release` 就是已有命令换个 preset，agent 不需学新工具。
3. 不需 COOP/COEP、不需 SharedArrayBuffer、不需 PWA，部署门槛降到「一个静态目录 + 正确 MIME」。
4. 不侵占移动端包体预算；顺带获得一个浏览器回归环境，UI 缩放、输入映射类问题能更早暴露。

**弊**

1. 性能数字不可迁移：Web 帧率既不代表 Android 也不代表 Windows，容易产生虚假信心。
2. 平台行为分叉：全屏与鼠标捕获须由真实输入事件触发、切后台暂停 `_process`、`user://` 依赖 IndexedDB、低级网络 API 不可用。
3. 音频要额外处理：Sample 模式砍掉 AudioEffects 与程序化音频，需要 splash 解锁，与原生不一致。
4. 多一处版本对齐与移动端门槛：模板须随引擎升级；iOS < 16.4 不支持，iOS 内存阈值无官方数字。

**判断：值得做，但要限定范围。** 收益（分发）明确且一次性，成本（半天到一天）可估；风险（性能误判、平台分支）靠「Web 版不作为验收依据」这条纪律挡住——这正是项目已定的定位。一旦把它当第二验收目标，它立刻变成负担。

**最小做法**：① 只加一个 `Web` preset（单线程、无 PWA、无 GDExtension），与原生 preset 并列写入 `export_presets.cfg`；② 一个脚本：`godot --headless --path . --export-release "Web" build/web/index.html` 后接 `npx serve build/web`，不写自定义 HTML shell；③ 只在需要外部试玩时手动跑，不进 CI 必过门禁，首次跑通后记录 wasm/pck 实测大小与首屏时间作基线；④ 显式记录：Web 构建不参与帧率、包体、输入延迟的任何验收判断。

## 8. 未查到的项

| 项 | 状态 |
|---|---|
| Godot Android 空包官方体积 | 未查到；只有社区实测约 17MB AAB |
| Web Audio 实际端到端延迟（ms） | 未查到官方或可靠第三方数字 |
| 低端 Android 上 Godot 4 Web 导出的具体帧率 | 未查到；只有定性描述与零散论坛报告 |
| iOS Safari 的 WebAssembly 内存硬上限 | 未查到；社区区间 200–500MB，随设备与系统版本浮动 |
| 官方 CI 镜像 / 官方首屏秒数 | 明确不存在 / 未查到，文档只有「更小的 wasm 初始化更快」这类定性表述 |

## 9. 来源

**一手**：[Exporting for the Web](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html)、[Web Export in 4.3](https://godotengine.org/article/progress-report-web-export-in-4-3/)、[Web performance boost（SIMD）](https://godotengine.org/article/upcoming-serious-web-performance-boost/)、[renderers](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html)、[command line tutorial](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)、[one-click deploy](https://docs.godotengine.org/en/stable/tutorials/export/one-click_deploy.html)、[platform/web/detect.py](https://github.com/godotengine/godot/blob/master/platform/web/detect.py)、[issue #96088](https://github.com/godotengine/godot/issues/96088)、[issue #87547](https://github.com/godotengine/godot/issues/87547)、[proposal #1411](https://github.com/godotengine/godot-proposals/issues/1411)、[MDN WebGL2](https://developer.mozilla.org/en-US/docs/Web/API/WebGL2RenderingContext)、[MDN wasm 内存](https://developer.mozilla.org/en-US/docs/WebAssembly/Guides/Understanding_the_text_format)、[Chrome 自动播放策略](https://developer.chrome.com/blog/autoplay)、[caniuse WebGL2](https://caniuse.com/webgl2)、[caniuse wasm-simd](https://caniuse.com/wasm-simd)、[itch.io HTML5](https://itch.io/docs/creators/html5)、[butler](https://itch.io/docs/butler/)

**二手 / 社区**：[popcar 实测](https://popcar.bearblog.dev/how-to-minify-godots-build-size/)、[obstudio 拆解](https://obstudio.org/blog/godot-web-export-size/)、[abarichello/godot-ci](https://github.com/abarichello/godot-ci)（社区镜像，非官方）。iOS 内存阈值与低端 Android 帧率为散见论坛/issue 报告，无统一数字，按「社区经验」对待。
