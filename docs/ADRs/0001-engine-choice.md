# ADR-0001：游戏引擎选型

- 状态：已采纳
- 影响范围：全部代码、构建链、测试方式、美术与音频管线

## 背景

项目是横版 2D 像素风动作 Roguelike，硬需求为：安装体积极小、设备门槛极低、同时支持 Windows 与 Android / iOS、流畅优先于特效。开发方式是「一个人 + AI agent」，因此引擎必须支持从命令行编辑、构建和测试，而不依赖只能在图形界面里完成的操作。

## 决策

采用 **Godot 4.x + GDScript**，渲染后端固定为 **Compatibility**。

## 理由

1. 是候选里唯一同时满足「三端官方导出 + 官方 CLI/headless + 有成熟单元测试框架」的方案。headless 模式、脚本模式、命令行导出均为官方支持，单测可用 gdUnit4 并输出 JUnit XML。
2. Compatibility 渲染器面向低端桌面与移动平台，走 OpenGL ES 3.0 级别的特性集，官方给出的导出项目基线约 1GB 内存、Android 7.0 起，符合「极低设备要求」。
3. 纯 2D 像素游戏用不到 Compatibility 缺失的那些高级特性（体积雾、SDFGI、compute shader），所以没有实际损失。
4. MIT 许可，无商业化附加条款。

## 代价与风险

- **默认包体大。** 空项目在 Windows 上接近 90MB，必须自编译精简 export template 才能压到 5–10MB 级别（该数字为未验证估计；包体目标口径见 [ADR-0002](0002-package-size-metrics.md)）。这条链路是 C++ / SCons，出错时排查成本高。**缓解措施：在第一周就完成一次「空项目 → 5MB」的打通验证，而不是等玩法做完再处理。**
- **2D 合批缺少官方 4.x 文档**，且自定义 `draw_mesh` 会打断合批。缓解措施：同类精灵共用图集、避免混排自定义绘制、用 profiler 的 2D draw call 计数验证，不靠直觉。
- **iOS 构建必须 macOS + Xcode**，这是所有原生引擎的共同约束。需要一个 Mac 或云 CI 才能出 iOS 包。

## 被否决的方案

| 方案 | 否决原因 |
|---|---|
| Phaser 4 + TypeScript | 合批规则透明、测试闭环最顺、包体仅 1.3MB，但移动端是 WebView 壳而非原生，低端 Android 帧稳定性不可控，旧机冷启动受 1.3MB JS 解析拖累。保留为次选，若 Godot 模板编译链验证失败则改投。 |
| Defold | 运行时体积最优（Android arm64 空包约 2.4MB），但 Lua 生态缺少成熟的单测与 CI 方案，agent 的「改-测」闭环要自己搭。 |
| LÖVE | 体积可接受，但无 headless 模式，移动端工具链偏手工，迭代节奏慢。 |
| Bevy | `cargo test` 体验最好，但移动端打包需自建且文档缺失，release 体积约 30MB，与目标冲突。 |
| raylib | 是库而非引擎，场景、资源管线、UI、音频都要自己写，单人维护成本反而更高。 |

## 相关决策

- 包体大小的分口径目标见 [ADR-0002](0002-package-size-metrics.md)。本 ADR 只保留引擎选型与「模板需自编译」的风险；包体数字以后者为准。

技术清单中已明确排除 **ASTC**、**Basis Universal** 与 **Texture Carving**，理由见 `docs/research/engine_and_tech_survey.md` 第 5 节与 4.5 节。核心结论：对像素风小图，块压缩在磁盘上反而更大，而显存占用对 1GB 基线不构成瓶颈；且 Compatibility 渲染器下高质量压缩开关不生效。
