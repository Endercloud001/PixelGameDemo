# 包体减重调研：Windows 单 EXE 与 Android 双 ABI APK

> 历史测量。本文讨论的整包限制与下载目标已废止，现行规则见 [ADR-0009](../ADRs/0009-game-content-budget.md)。

**项目**：PixelGameDemo，2D 横版像素动作游戏，Godot 4.3.stable + GDScript + Compatibility 渲染器
**基线**：`origin/main` 的 `607c4cc033d20e19bfa73c6fac3b7508545632e1`；工作树 `package-size-research`，分支 `Endercloud001/package-size-research`
**用途**：启动垂直切片 2 之前，为已验收的 Windows 与 Android 包确定无功能回退的减重路径
**方法**：本机只读测量既有产物 + Godot 4.3 官方文档/4.3-stable 源码 + Android 官方交付文档；**本调研没有自编译、没有导出、没有修改任何源码、预设、依赖或设备配置**
**实测环境**：Godot `4.3.stable.official.77dcf97d8`（仅执行 `--version`，未构建）

---

## 0. 结论先行

1. **1/100 目标在现有约束下不可达。** Windows 1/100 是 843,680 字节，只有官方 Windows 发布模板（84,214,784 字节）的 1.0%；Android 1/100 是 538,120 字节，仅为 APK 里单独一个压缩后 `classes.dex`（2,296,998 字节）的 23.4%。两者都低于 Godot 运行时的任何可想象下限，不是“再压一压”能解决的量级。
2. **现有包体几乎全是引擎，不是游戏内容。** Windows EXE 的 99.82% 是官方模板，内嵌 PCK 只有 153,232 字节（0.18%）；Android APK 的 95.3%（压缩后）是两套 ABI 的 Godot 原生库，游戏资源只占 0.20%。因此资源排除/压缩对达成任何预算都基本无效。
3. **当前 Windows ≤30 MB 是有条件可达、但未经证实的构建目标。** 原始 EXE 需要再减 64.4%；官方文档给出的 `optimize=size`、`disable_3d`、`disable_advanced_gui`、文本服务替换与模块裁剪是仅有的杠杆，必须自编译模板实测。ADR-0001 的“5–10 MB”只是估计，本报告不把它当作已证事实。
4. **当前 Android ≤25 MB（双 ABI 单 APK）在官方模板下不可达。** 双 ABI 原生库压缩后合计 51,270,164 字节；即使把 dex、assets、res 全部删光，也仍有 51.3 MB。要进 25 MB，必须让原生库压缩体积至少下降 56%，也就是自编译模板把引擎砍掉一半以上；仅删除 ABI 或改分发形态不属于同口径达标。
5. **按 ABI 分发或改 AAB 是有效但有取舍的方案。** 用 4.3-stable 官方 release 模板反推：arm64 单 ABI 约 23.3 MB（估算，可低于 25 MB），x86_64 单 ABI 约 25.7 MB；双 ABI release 约 46.5 MB。它改变“单个 APK、debug、双 ABI”的既有交付，必须作为可审批变更，而不是减重成果。
6. **Windows 应先行验证，Android 随后。** Windows 构建链只需 MSVC + SCons，单产物、无 Gradle/NDK，验证成本最低；Android 需要两套 ABI 模板 + Gradle + 签名校验，且预算缺口更大。建议先做 Windows 空项目消融，再决定 Android 走“自编译模板”还是“分发形态变更”。
7. **30/25 MB 不是同类市场的门槛。** 对标的 2D 像素/动作 roguelike 在 Windows 上要 200 MB–2.5 GB 存储、1–4 GB 内存；Android 包在 0.3–1.2 GB 量级。本项目当前 84.4 MB / 53.8 MB 已显著小于它们，30/25 MB 是“极小下载”的差异化目标，不应在没有口径与实测的情况下当作 VS2 的阻塞门禁；详见第 9 节。

---

## 1. 口径与证据级别

包体讨论必须先说清分母，否则会把“压缩下载”“安装后解压”“删 ABI”混成一个数字。

| 口径 | 定义 | 本文取值方式 |
|---|---|---|
| 原始产物 | 导出得到的 EXE / APK 文件字节数 | 文件系统实测 |
| 下载压缩后 | 分发时网络传输的字节数 | Windows 用 Deflate 实测；APK 本身是 ZIP，下载体积≈文件体积（未再压缩） |
| 解压/安装后 | 安装到磁盘或运行时展开的字节数 | Windows 无安装器，等于 EXE；Android 按 APK 条目未压缩总和，并用二进制清单确认 `extractNativeLibs` |

证据级别在正文中逐条标注：

- **【已测】**：本机对既有产物或官方模板做的只读测量。
- **【官方】**：Godot 4.3 文档或 4.3-stable 源码、Android 官方文档。
- **【估算】**：由已测数据按可复现算式推算，未构建。
- **【待验证】**：必须自编译/导出后才能确认。

### 1.1 包体不是运行时内存

本报告的“大小”全部指**磁盘/分发字节**，不是运行时 RAM；两者没有可换算关系。当前证据：

- **Windows 实测样本**：启动已验收 EXE，进入 `room_01` 后 5 秒采样，Working Set 228,192,256 字节（217.6 MiB），Private Bytes 268,922,880 字节（256.5 MiB），Peak Working Set 同 228,192,256 字节。这是单次空闲样本，**不是内存下限**，也未覆盖战斗峰值。
- **Android 未测**：本机 `adb` 可见 `emulator-5556`，但 `pm list packages` 中没有 `org.pixelgamedemo.vs1`，`dumpsys meminfo` 返回 “No process found”；不安装、不启动，因此没有 Android 运行内存样本。
- **官方基线**：Godot 4.3 文档给出“简单 2D/3D 项目”的导出门槛——桌面原生 2 GB RAM、Android 原生 1 GB RAM；Compatibility 的 Android 最低版本为 6.0（[System requirements](https://docs.godotengine.org/en/4.3/about/system_requirements.html)）。本项目 minSdk 26 高于该门槛。
- **结论**：包体下限（第 3 节）已有实测；**运行时内存下限没有实测，也不能从包体推算**。要得到内存下限，需要固定场景（空闲房间 / 连续战斗 / 低端真机）分别采 PSS 峰值，属于另一条测量线。

---

## 2. 基线复测与 1/100 换算

### 2.1 已验收产物

| 平台 | 路径 | 字节数 | SHA-256 |
|---|---|---|---|
| Windows x86_64 | `C:/Users/Endercloud/AppData/Roaming/orca/chat-scratch/1772a1089618de4bb2f2cee246b893db/vertical-slice-13-21/ci-windows-7395c44-5670af/build/p0-windows-smoke/release-recheck-7395c44/export/PixelGameDemo.exe` | 84,368,016 | `2D235C767B7E66AE4D2214B28C5A2288566601A9ECA0CD5E815ADEAE8A827B30` |
| Android debug（arm64-v8a + x86_64） | `E:/Learning Files/Codex Project/PixelGameDemo/build/baselines/android-vs1/PixelGameDemo-debug.apk` | 53,812,032 | `33B3538E428113C0533F9B31097B10B4424BA59F49759063D5F73F67B8A92F2D` |

Android APK 原位于 `vs1-integration` 工作树；该工作树回收前已复制到主仓库 `build/baselines/android-vs1/`，字节数与 SHA-256 不变。

两个文件均可读，实测值与任务给出的基线一致。README 里较早记录的 `84,255,856` 字节是上一次导出结果，PCK 内容变化后与本次验收值相差 112,160 字节；**以本次 84,368,016 为基线**。

### 2.2 1/100 对应的字节数

| 平台 | 基线字节 | 1/100 | 换算 | 直观对照 |
|---|---:|---:|---|---|
| Windows | 84,368,016 | **843,680.16**（向上取整 843,681） | 823.9 KiB / 0.805 MiB | 官方 Windows release 模板的 **1.0016%** |
| Android | 53,812,032 | **538,120.32**（向上取整 538,121） | 525.5 KiB / 0.513 MiB | 压缩后 `classes.dex` 的 **23.4%**；arm64 `libgodot_android.so` 压缩体积的 **2.43%** |

【已测】算式可复现：

```powershell
84368016 / 100   # 843680.16
53812032 / 100   # 538120.32
84214784 / 843680.16   # ≈ 99.82，即 1/100 只有官方模板的 1.0%
```

### 2.3 当前预算与 1/100 的可达性判断

| 目标 | Windows 单 EXE | Android 双 ABI APK |
|---|---|---|
| 当前预算 | ≤30 MB | ≤25 MB |
| 按十进制 MB 需要的降幅 | 30,000,000 / 84,368,016 = 35.56%，即 **−64.44%** | 25,000,000 / 53,812,032 = 46.46%，即 **−53.54%** |
| 若按 MiB 计 | 31,457,280 → **−62.71%** | 26,214,400 → **−51.28%** |
| 结论 | **未实测；有条件可达但高风险。** 需模板 ≤29,846,768 字节（30 MB 减去 PCK），官方文档没有给出 Windows 精简模板的绝对值，必须构建消融 | **官方模板下不可达。** 仅双 ABI 原生库压缩后就有 51,270,164 字节；要进 25 MB，库体积须 ≤22,493,179 字节，即再降 **56.1%** |
| 1/100 | **不可达。** 0.84 MB 约为 ADR-0001 估计的精简模板下限 5 MB 的 1/6；官方文档所有单项开关都是百分比级收益 | **不可达。** 0.538 MB 小于 `classes.dex`（2.30 MB）与 arm64 `libc++_shared.so`（1.93 MB）之和，任何 Godot Android 包都不可能低于这个门槛 |

【估算】“1/100 不可达”不是构建失败推断，而是由已测的固定构件下界直接得出：Android 目标不到一个 dex 的四分之一；Windows 目标的 99% 削减超出文档所列任何机械性裁剪的能力。要把结论变成“实测不可达”，仍需按第 7 节做一次空项目裁剪模板；但即便把模板减到 ADR 估计的 5 MB，距 0.84 MB 仍有约 6 倍差距。

---

## 3. 产物构成拆解

### 3.1 Windows 单 EXE：99.82% 是官方模板

| 构件 | 字节 | 占 EXE | 证据 |
|---|---:|---:|---|
| 官方 `windows_release_x86_64.exe` 模板 | 84,214,784 | 99.82% | 【已测】`%APPDATA%/Godot/export_templates/4.3.stable/` |
| 内嵌 PCK（脚本、场景、图标、项目设置） | 153,232 | 0.18% | 【已测】EXE 末尾 `GDPC` 魔数位于偏移 84,214,784，尾部长度恰为 153,232 |
| 合计 | 84,368,016 | 100% | 【已测】 |

补充：

- 预设 `binary_format/embed_pck=true`，所以 PCK 直接追加在 EXE 尾部；`application/modify_resources=false`，没有图标资源注入，故 EXE − 模板 = PCK 可精确对上。
- 官方文档明确不推荐内嵌 PCK：会阻止代码签名，且在 Windows 上“known to cause false positives in antivirus programs”（[Exporting for Windows](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_windows.html)）。当前预设已经接受了这个取舍，减重调研不重复讨论，但签名/误报风险需保留在案。
- 游戏内容即使全部删掉，EXE 仍有 84.2 MB。**任何“排除资源/压缩资源”的方案对 Windows 预算的上限贡献是 0.18%。**

### 3.2 Android 双 ABI APK：原生库占 95.3%

APK 共 189 个条目，文件 53,812,032 字节；条目压缩后总和 53,776,985 字节，其余约 35 KB 是 ZIP 中央目录等开销。

| 组 | 条目数 | 压缩后字节 | 占 APK | 未压缩字节 | 占解压后 |
|---|---:|---:|---:|---:|---:|
| `lib/arm64-v8a` | 2 | 24,052,864 | 44.70% | 72,428,024 | 46.40% |
| `lib/x86_64` | 2 | 27,217,300 | 50.58% | 77,415,464 | 49.59% |
| `classes*.dex` | 3 | 2,296,998 | 4.27% | 5,968,556 | 3.82% |
| `assets/*`（PCK 内容） | 86 | 107,023 | 0.20% | 152,458 | 0.10% |
| `res/*` | 61 | 37,325 | 0.07% | 54,323 | 0.03% |
| 其他（清单、kotlin 元数据等） | 10 | 64,842 | 0.12% | 90,330 | 0.06% |
| `META-INF/*` 签名 | 25 | 633 | 0.001% | 705 | 0.0005% |
| 合计 | 189 | 53,776,985 | 100% | 156,109,860 | 100% |

【已测】逐项：

- `lib/x86_64/libgodot_android.so`：70,699,400 未压缩 → 25,258,387 压缩；
- `lib/arm64-v8a/libgodot_android.so`：65,494,072 → 22,122,006；
- `libc++_shared.so`：arm64 6,933,952 → 1,930,858；x86_64 6,716,064 → 1,958,913；
- `classes.dex`：5,926,692 → 2,283,196。

**安装后大小**：预设 `gradle_build/compress_native_libraries=true`，APK 内 `.so` 是 deflate 压缩的；二进制清单解析确认 `android:extractNativeLibs` 为 `true`（`0xFFFFFFFF`）。因此安装时会把 `.so` 解压到文件系统，**安装后占用约为未压缩总和 156.1 MB**（不含 dex 优化产物，如 VDEX/OAT，未测）。这解释了“APK 53.8 MB、装完却一百多 MB”的差异。

【已测】清单证据：APK 的 `AndroidManifest.xml` 字符串池含 `extractNativeLibs`，对应属性 `dataType=0x12`（INT_BOOLEAN）、`data=0xFFFFFFFF`。

### 3.3 官方模板对照与单 ABI 反推

`%APPDATA%/Godot/export_templates/4.3.stable/` 实测：

| 模板 | 字节 |
|---|---:|
| `windows_release_x86_64.exe` | 84,214,784 |
| `windows_debug_x86_64.exe` | 84,108,800 |
| `android_debug.apk`（4 ABI） | 108,805,475 |
| `android_release.apk`（4 ABI） | 92,175,886 |

Android 模板内各 ABI 的原生库压缩后合计：

| ABI | debug 模板 | release 模板 |
|---|---:|---:|
| arm64-v8a | 24,052,864 | 20,816,454 |
| armeabi-v7a | 26,669,450 | 22,660,124 |
| x86 | 28,365,227 | 23,585,013 |
| x86_64 | 27,217,300 | 23,173,697 |

用“单个 ABI 的库 + 与 ABI 无关的 dex/assets/res/签名”反推单个 APK（【估算】，假设资源与 dex 不变，release 也未改变清单内容）：

| 组合 | 压缩后估算 | 与 25 MB 的关系 |
|---|---:|---|
| debug arm64 单 ABI | 26,559,685（25.33 MiB） | 超出约 1.56 MB |
| debug x86_64 单 ABI | 29,724,121（28.35 MiB） | 超出约 4.72 MB |
| release arm64 单 ABI | 23,323,275（22.24 MiB） | 低于 25 MB |
| release x86_64 单 ABI | 25,680,518（24.49 MiB） | 超出约 0.68 MB |
| release 双 ABI | 46,496,972（44.34 MiB） | 超出约 21.5 MB |
| debug 双 ABI（实测） | 53,812,032 | 超出约 28.8 MB |

这张表说明：**“release”能省下约 13.6% 的双 ABI 体积，但单靠 debug→release 仍到不了 25 MB；ABI 拆分能到 25 MB 附近，但它改变了交付形态。**

### 3.4 对减重路径的直接含义

1. 资源排除、纹理压缩、脚本压缩的收益上限是 PCK/assets 的 0.1%–0.2%，**不可能单独支撑任何预算**。
2. Windows 的唯一有效杠杆是替换 84.2 MB 的引擎模板；Android 的唯一有效杠杆是缩小两套 `.so`（或减少交付的 ABI 数）。
3. APK 已经是 ZIP 压缩，下载压缩口径与原始文件口径接近；Windows 的“下载压缩”则明显更小（见 6.1）。报告达标时必须写明用的是哪一口径。

---

## 4. 约束：不能裁掉什么

减重必须保持与已验收切片相同的游戏逻辑、渲染、触屏、测试与调试能力，以及 Windows 离线可运行、Android 最低 API 26、横屏、可安装、覆盖原有设备架构。

| 能力 | 现有实现证据 | 减重时必须保留的引擎能力 |
|---|---|---|
| 游戏逻辑 | GDScript 54 个文件，导出为 `.gdc`（`script_export_mode=2`） | GDScript 模块、核心对象/场景系统、资源加载 |
| 2D 物理 | `CharacterBody2D`、`move_and_slide`、静态碰撞体 | 2D 物理服务器与碰撞检测；不能裁掉 2D 物理 |
| 渲染 | Compatibility（`gl_compatibility`）、`enemy_visual.gdshader` | OpenGL ES 3.0 驱动、2D 渲染、着色器编译 |
| 触屏 | 虚拟摇杆、两键、方向键布局、三指长按调试面板 | 输入系统、Control/Button、触摸事件 |
| 调试面板 | `Label`、`Button`、自定义绘制、命中框叠加、逐帧步进 | 基础 GUI（Label/Button 属于核心 Control）、文本服务、字体渲染 |
| 文本 | 面板与 HUD 只显示 ASCII/数字 | 至少保留 fallback 文本服务；不能只留高级文本服务或全删 |
| 窗口图标 | `project.godot` 的 `config/icon="res://icon.svg"`，APK 内有 `icon.svg` 与导入的 `.ctex` | SVG/纹理导入模块（或改用 PNG 并重新导入） |
| Windows 离线 | 单 EXE 内嵌 PCK，无外部依赖 | 单文件导出、PCK 嵌入 |
| Android | 包名 `org.pixelgamedemo.vs1`、minSdk 26、targetSdk 34、横屏、debug 签名 | Android 导出、Gradle 构建、双 ABI、debug keystore |
| 测试 | gdUnit4 headless，`addons/` 与 `tests/` 不进入产物 | 编辑器二进制照常运行测试；模板裁剪不影响 headless 测试链 |

**特别提醒**：`addons/`、`tests/`、`docs/`、`reports/` 已被两个预设的 `exclude_filter` 排除，PCK 里也确实没有它们。不要把它们当作“待排除”的减重空间；也不要在裁剪模板时顺手删掉测试链依赖的编辑器侧功能。

---

## 5. 减重路径比较

### A. 资源排除与压缩（收益已测，量级不足）

| 手段 | 现状 | 可再省 | 结论 |
|---|---|---|---|
| 排除 `addons/tests/docs/reports` | 已排除 | 0 | 已做 |
| 排除演示场景（`scenes/demo/*`） | 未排除，约 1–2 KB 压缩后 | ＜0.01 MB | 可做，但不影响预算 |
| PCK 压缩/纹理压缩 | 无位图资源，只有 287 字节 SVG 图标 | ＜0.1 MB | 无意义 |
| Android 资源收缩/R8 | Godot 的 dex 是固定壳，游戏资源不在 `res/` | 很小 | 不属于主要杠杆 |
| 脚本二进制化 | 已启用 `.gdc` | 0 | 已做 |

【已测】资源相关的全部可动空间就是 153,232 字节（Windows）/ 107,023 字节（Android）。**这条路只能作为清理，不作为达标路径。**

### B. 自编译精简模板（唯一能改变量级的手段）

官方文档《Optimizing a build for size》按收益排序给出的杠杆（[4.3 文档](https://docs.godotengine.org/en/4.3/contributing/development/compiling/optimizing_for_size.html)）：

| 顺序 | SCons 开关 | 官方描述 | 对本项目的可用性 |
|---|---|---|---|
| 1 | `target=template_release lto=full` | LTO 去重、去死代码，收益高；官方构建已启用 | 可用；官方模板已含，单独再做收益有限 |
| 2 | `optimize=size` | 体积优先，收益高；官方仅 Web 默认 | 可用，Windows/Android 都值得试 |
| 3 | `module_text_server_adv_enabled=no module_text_server_fb_enabled=yes` | 用 fallback 文本服务替换高级文本服务，收益高；必须保留 fallback | 可用；项目只有 ASCII/数字，但需逐字验证 |
| 4 | `disable_3d=yes` | 约 −15%；会让所有导航（含 2D）失效 | 项目不用导航，可用；但属全局裁剪，需回归 |
| 5 | `disable_advanced_gui=yes` | 去掉 Tree、TextEdit、GraphEdit、RichTextLabel 等 | 项目只用 Label/Button，可用；需确认没有隐式依赖 |
| 6 | `module_*_enabled=no` | 单个模块，收益“很低到中等”；文档列出约 35 个 | 需按模块矩阵实测，不能凭假设 |
| 7 | `debug_symbols=no`（配合 strip） | 剥离调试符号，收益很高；官方 release 模板已剥离 | 官方模板已做；自编译时必须显式保留 |

【官方】4.3-stable 的 `SConstruct` 确认 `disable_3d`、`disable_advanced_gui`、`module_<name>_enabled` 都是模板构建专用开关，编辑器构建会直接报错退出；`custom.py` 与 `--profile` 可用于批量写模块开关。源码里 `module_*` 的默认值由每个模块的 `config.is_enabled()` 决定，不能只看文档列表。

**Windows 的算术**：官方模板 84,214,784 已经是 strip + LTO 的产物；要进 30 MB，仍需再砍 64.4%。官方文档的单项收益是“约 15%”“中等”，没有一项能单独完成；必须组合裁剪并实测。ADR-0001 的“5–10 MB”是**未验证估计**，本报告不把它当作承诺。

**Android 的算术**：双 ABI 原生库压缩后 51,270,164，要进 25 MB，库必须降到 ≤22,493,179（−56.1%）。这要求同时裁掉两套 ABI 的大量模块；仅靠 `optimize=size` 与界面裁剪大概率不够。若自编译模板只能做到 −30%，双 ABI 仍会在 38 MB 左右。

### C. 架构拆分与分发形态（有效，但改变交付契约）

| 方案 | 估算结果 | 收益 | 代价/取舍 |
|---|---|---|---|
| 保留双 ABI，只改 release | ~46.5 MB | −13.6% | 仍不达标；失去 debug 调试能力；需 release 签名 |
| 拆成两个单 ABI APK | arm64 ~26.6 MB / x86_64 ~29.7 MB（debug） | 每个设备只装一套 | 不再是“单 APK”；分发/安装流程变复杂；x86_64 仍超 25 MB |
| AAB + Play 按设备拆分 | arm64 release ~23.3 MB；x86_64 release ~25.7 MB | 可让 arm64 设备低于 25 MB | 改发布形态与签名；x86_64 仍可能超；本地 sideload 需 bundletool；当前验收是 debug APK |
| 只保留 arm64 | ~24–26 MB | 接近预算 | 丢失 x86_64 设备/模拟器覆盖，违反原验收的 ABI 要求；不可作为同口径达标 |

【估算】以上均由 3.3 的模板实测数据反推，未构建。按 ABI 分发或改签名/发布形式**只能作为有取舍的可审批方案**，不能记作“包体已减到 25 MB”。

### D. 不应计入达标的手段

| 手段 | 为什么不算 |
|---|---|
| APK 外层再压缩 | APK 已是 ZIP；下载体积≈文件体积，且“压缩下载”不是原始包体口径 |
| Windows 分发 ZIP/7z | 原始 EXE 未变；官方文档建议 7z ultra，但那是下载口径 |
| 安装器/在线下载资源 | 改变“离线可运行、单文件”的验收条件 |
| 删除 ABI | 违反原有设备架构覆盖；属于交付变更 |
| 更换引擎 | 超出本调研范围，且与 ADR-0001 的既定决策冲突 |
| 削减玩法/调试/触屏功能 | 与“无功能回退”直接冲突 |
| UPX 等可执行压缩 | 不改原始字节口径，且会加重杀软误报；官方未推荐用于正式发布 |

### 5.5 路径汇总

| 路径 | 对 Windows 30 MB | 对 Android 25 MB | 证据级别 | 是否同口径 |
|---|---|---|---|---|
| A 资源排除/压缩 | 最多 −0.18% | 最多 −0.20% | 已测 | 是，但无效 |
| B 自编译精简模板 | 唯一可行方向，需 −64.4% | 需 −56.1% 库体积；未证 | 待验证 | 是 |
| C ABI 拆分/AAB | 不适用 | arm64 release 约 23.3 MB | 估算 | 否，需审批 |
| D 外层压缩/删功能/换引擎 | 不计 | 不计 | — | 否 |

---

## 6. 减重预估（严格区分已测、估算、待验证）

### 6.1 Windows

| 项 | 字节 | 级别 |
|---|---:|---|
| 当前原始 EXE | 84,368,016 | 已测 |
| 当前 Deflate 下载压缩 | 31,180,663（29.74 MiB，−63.0%） | 已测（本机 Deflate，非 7z） |
| 官方模板 | 84,214,784 | 已测 |
| 官方模板 + 全部游戏内容 | 84,368,016 | 已测（内容仅 153,232） |
| 自编译模板（组合裁剪） | 未知；ADR 估计 5–10 MB | 待验证 |
| 1/100 | 843,680 | 不可达（已测下界 + 估算） |

**关键提醒**：如果“≤30 MB”被解释为**下载压缩后**，当前 31.18 MB 只差 3.9%，用官方推荐的 7z `-mx9` 或更彻底的自编译就可能达标；如果解释为**原始 EXE**，则差 64.4%。本报告建议以原始 EXE 为准，因为验收脚本与 README 记录的都是导出文件字节数。两种口径必须在验收单上写死。

### 6.2 Android

| 项 | 字节 | 级别 |
|---|---:|---|
| 当前 APK（debug，双 ABI） | 53,812,032 | 已测 |
| 下载体积 | ≈53.8 MB（APK 已压缩） | 已测（ZIP 条目总和 53,776,985 + 目录开销） |
| 安装后（`extractNativeLibs=true`） | 156,109,860（148.9 MiB） | 已测条目总和；实际磁盘占用还含 dex 优化，未测 |
| release 双 ABI | 46,496,972（44.34 MiB） | 估算 |
| release arm64 单 ABI | 23,323,275（22.24 MiB） | 估算 |
| release x86_64 单 ABI | 25,680,518（24.49 MiB） | 估算 |
| 自编译模板（双 ABI） | 未知；需库体积 −56.1% 才进 25 MB | 待验证 |
| 1/100 | 538,120 | 不可达（小于 dex 单项） |

### 6.3 结论口径

- **已测**：两个基线文件、官方模板、PCK 大小、APK 各组构成、`extractNativeLibs=true`、Windows Deflate 下载体积。
- **估算**：单 ABI / release 组合的大小、当前预算的缺口百分比。
- **待验证**：任何自编译模板的体积、`disable_*` 与模块裁剪的实际收益、7z 下载体积。
- **仍未实测**：本调研没有运行 SCons、没有导出空项目、没有在设备上安装裁剪包。

---

## 7. 最小可复现验证阶梯

目标不是一次把模板裁到最小，而是用可复现的消融顺序，把“哪个开关值多少字节、是否破坏功能”变成数据。全部步骤在临时目录或独立工作树进行，不修改本树源码与预设；验证结束后只把结论写回文档。

### 7.0 阶梯总览

| 步骤 | 产物 | 回答的问题 | 预计成本 |
|---|---|---|---|
| S0 基线复测 | 哈希、字节、构成 | 数字是否可复现 | 分钟级 |
| S1 空项目 + 官方模板 | 空 Windows EXE、空双 ABI APK | 固定开销是多少 | 低（只需导出） |
| S2 空项目 + 裁剪模板消融 | 每个开关一组模板/包 | 每个开关值多少字节 | 中高（多次 SCons） |
| S3 全项目 + 选定组合 | 候选 EXE/APK | 真实项目下是否仍达标 | 中 |
| S4 全量验收 | 测试、smoke、真机 | 是否无功能回退 | 中 |

### 7.1 S0：基线复测（只读）

```powershell
$exe = 'C:/Users/Endercloud/AppData/Roaming/orca/chat-scratch/1772a1089618de4bb2f2cee246b893db/vertical-slice-13-21/ci-windows-7395c44-5670af/build/p0-windows-smoke/release-recheck-7395c44/export/PixelGameDemo.exe'
$apk = 'E:/Learning Files/Codex Project/PixelGameDemo/.orca/workspaces/PixelGameDemo/vs1-integration/build/android/PixelGameDemo-debug.apk'
Get-Item -LiteralPath $exe, $apk | Select-Object FullName, Length
Get-FileHash -LiteralPath $exe, $apk -Algorithm SHA256
```

APK 分组：

```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($apk)
$z.Entries | Group-Object {
  if ($_.FullName -like 'lib/arm64-v8a/*') { 'lib/arm64-v8a' }
  elseif ($_.FullName -like 'lib/x86_64/*') { 'lib/x86_64' }
  elseif ($_.FullName -match '\.dex$') { 'dex' }
  elseif ($_.FullName -like 'assets/*') { 'assets' }
  else { 'other' }
} | ForEach-Object {
  '{0} entries={1} compressed={2} uncompressed={3}' -f $_.Name, $_.Count,
    ($_.Group | Measure-Object CompressedLength -Sum).Sum,
    ($_.Group | Measure-Object Length -Sum).Sum
}
$z.Dispose()
```

预期输出与第 3 节一致；若不一致，先查产物版本，不要继续后续步骤。

### 7.2 S1：同版本空项目 + 官方模板

目的：把“引擎固定开销”和“项目内容”彻底分开。

1. 新建临时空工程（一个空 `Node2D` 主场景、默认 `project.godot`，不装插件、不放资源）。
2. 复制当前两个导出预设的**关键选项**（Windows：x86_64、embed_pck；Android：Gradle、minSdk 26、targetSdk 34、arm64 + x86_64、debug），但不要把本项目的 `exclude_filter` 带进去。
3. 用同一个 Godot `4.3.stable` 导出：

```powershell
$godot = 'C:\Users\Endercloud\AppData\Local\Temp\pixel-vs1-13-godot43\godot\Godot_v4.3-stable_win64_console.exe'
& $godot --headless --path <empty-project> --export-release "Windows Desktop" build/empty.exe
& $godot --headless --path <empty-project> --export-debug "Android debug" build/empty-debug.apk
```

预期（【估算】）：Windows 空包 ≈ 84.2 MB + 几 KB；Android 双 ABI 空包 ≈ 53.7 MB。若差得远，说明模板/预设/ABI 配置与当前验收包不同，先修正再继续。

### 7.3 S2：空项目 + 裁剪模板消融

对每个开关单独构建一次，记录绝对字节与相对上一组的差值；不要一次全开，否则无法归因。

**Windows 构建命令模板**（MSVC 2022 + Python 3 + SCons）：

```powershell
scons platform=windows arch=x86_64 target=template_release production=yes `
  optimize=size `
  disable_3d=yes `
  disable_advanced_gui=yes `
  module_text_server_adv_enabled=no module_text_server_fb_enabled=yes
```

建议的消融顺序（每组只加一项）：

| 组 | 变更 | 观察 |
|---|---|---|
| W0 | 官方 release 模板 | 84,214,784 基线 |
| W1 | 自编译，其余同官方 | 验证工具链不引入额外膨胀 |
| W2 | `optimize=size` | 体积/帧率 |
| W3 | `disable_3d=yes` | 体积/2D 回归 |
| W4 | `disable_advanced_gui=yes` | 体积/面板与 HUD |
| W5 | 文本服务 fallback | 体积/文本显示 |
| W6 | 模块裁剪（按 `scons --help` 的 `module_*` 列表逐项） | 体积/功能 |
| W7 | 音频模块（当前无音频） | 体积/后续切片影响 |

模块裁剪必须用白名单思路：先列出“必须保留”，再对剩余模块逐个关闭。建议的保留项：

- `module_gdscript_enabled=yes`（脚本）；
- 2D 物理/核心场景/资源/输入（核心，不在模块列表里也不要去动）；
- 图像/PNG/SVG（窗口图标）；
- 文本服务 fallback + 字体渲染；
- OpenGL ES 3.0 / GL Compatibility 驱动与着色器编译；
- Android 导出与 Gradle 所需模块。

**Android 构建命令模板**（每个 ABI 单独构建，再按官方文档放入 `4.3.stable` 模板目录）：

```powershell
scons platform=android arch=arm64 target=template_release production=yes `
  optimize=size disable_3d=yes disable_advanced_gui=yes `
  module_text_server_adv_enabled=no module_text_server_fb_enabled=yes
scons platform=android arch=x86_64 target=template_release production=yes `
  optimize=size disable_3d=yes disable_advanced_gui=yes `
  module_text_server_adv_enabled=no module_text_server_fb_enabled=yes
```

Android 的模板构建还需要 NDK r23c、JDK 17、Android SDK 34 / Build-Tools 34.0.0 与 Gradle；具体目录与 `android_source.zip` 的生成/放置方式以 [Compiling for Android](https://docs.godotengine.org/en/4.3/contributing/development/compiling/compiling_for_android.html) 为准，不要凭记忆摆放文件。

### 7.4 S3：全项目 + 选定组合

1. 用 S2 选出的组合生成 Windows 模板与两套 Android 模板。
2. 在**临时副本**里把模板路径填入预设（`custom_template/debug|release`；Android 按官方模板目录放置），不改本树 `export_presets.cfg`。
3. 导出 Windows EXE 与 Android 双 ABI debug APK。
4. 记录：原始字节、SHA-256、Deflate/下载字节、Android 条目未压缩总和。

### 7.5 S4：验收（失败即回退该开关）

| 项 | 命令/方法 | 通过条件 |
|---|---|---|
| 单元/集成测试 | `powershell -ExecutionPolicy Bypass -File scripts/run_tests.ps1` | 退出码 0，JUnit 非空 |
| Windows 玩法 smoke | `powershell -ExecutionPolicy Bypass -File scripts/smoke_windows_export.ps1` | 通过 |
| Windows 离线运行 | 断网双击 EXE | 进入 `room_01`，移动/跳跃/攻击/调试面板正常 |
| Android 包校验 | `powershell -ExecutionPolicy Bypass -File scripts/verify_android_apk.ps1 -Apk <apk> -AndroidSdk <sdk>` | 包名、minSdk 26、targetSdk 34、横屏、`arm64-v8a,x86_64`、debug、签名、资源全部通过 |
| 真机 | `adb install -r` + `am start` | 横屏、整数缩放、摇杆/方向键、跳跃/攻击、三指面板 |
| 帧率 | 真机连续攻击 + 特效 | 稳定 60 FPS，战斗中不低于 45 FPS |
| 文本/图标 | 目视 | 所有 Label/Button 文本可见，窗口图标正常 |
| 包体 | 上面的测量命令 | 达到预算，且口径写明 |

### 7.6 工具链、风险与失败退出条件

**工具链**

| 平台 | 必需 | 本项目现状 |
|---|---|---|
| 通用 | Python 3.10+、SCons 4.x、Git | Python 有；SCons 未安装（`scons not found`） |
| Windows | MSVC 2022 Build Tools + Windows 10/11 SDK；或 MinGW | 未验证 |
| Android | NDK r23c、JDK 17、Android SDK Platform 34、Build-Tools 34.0.0、Gradle | 本机未找到 `ANDROID_HOME`，导出脚本依赖编辑器配置 |
| 验证 | aapt / apksigner / adb | 随 Build-Tools 与平台工具 |

**主要风险**

| 风险 | 影响 | 缓解 |
|---|---|---|
| `disable_3d` 的“2D 导航也失效” | 当前不用导航，但未来切片可能用 | 现在可用；在 ADR/技术债中记录，后续需要时重新评估 |
| `disable_advanced_gui` 移除 RichTextLabel/Tree 等 | 当前游戏代码只用 Label/Button；gdUnit4 插件在编辑器侧使用 RichTextLabel | 测试用编辑器二进制，不受模板影响；导出后目视检查面板 |
| 文本服务 fallback | 复杂排版/字形可能缺失 | 只显示 ASCII/数字；逐屏目视；保留 fallback 是硬条件 |
| 模块裁剪误删 | 启动报错、着色器/输入/图标失效 | 白名单 + 每步跑测试与 smoke；失败即回退 |
| Android 模板与 Gradle 版本错配 | 导出失败或包内缺库 | 严格用 4.3 官方模板与 `android_source.zip`；校验脚本兜底 |
| release 导出 | 失去 debug 调试能力、需 release 签名 | 不作为默认；单列审批 |
| 自定义模板升级成本 | 每次 Godot 升级都要重编 | 固定 4.3.stable；模板构建纳入 CI 或版本化脚本 |
| 内嵌 PCK + 杀软误报 | Windows 分发风险 | 已有现状；不要叠加 UPX |
| 时间 | 多次 SCons + Gradle 构建 | 先空项目消融，再全项目；本调研不投入长构建 |

**失败退出条件**（任一触发即停止该路径，不要用删功能/删 ABI 补偿）：

1. 模板构建失败且 30 分钟内无法定位（工具链/NDK/SCons 版本问题）。
2. 任一 SCons 组合导致 `run_tests.ps1`、`smoke_windows_export.ps1` 或 `verify_android_apk.ps1` 失败。
3. Windows 不能离线启动，或 Android 不能安装/横屏/触屏/双 ABI 校验失败。
4. 真机帧率低于 45 FPS。
5. 文本、图标、调试面板出现可见缺失。
6. 裁剪后仍无法接近预算，且继续裁剪会触碰第 4 节的保留项。

### 7.7 建议优先顺序

1. **Windows 先行**：S0 → S1 → S2（W1–W6）→ S3/S4。单产物、无 Gradle/NDK，最容易把“官方模板 84.2 MB 能压到多少”变成事实；30 MB 是否可达也在这里得到答案。
2. **Android 随后**：S0 → S1 → S2（两套 ABI）→ S3/S4。先确认“自编译模板能否把双 ABI 库压到 ≤22.5 MB”；若不能，再单独提交“ABI 拆分 / AAB”的交付变更审批，而不是继续在资源上做无效功。
3. **1/100 不作为构建目标**：把它当作需求澄清项，见第 8 节。

---

## 8. 未决问题与需拍板

> 包体目标相关项已由 [ADR-0002](../ADRs/0002-package-size-metrics.md) 采纳；下表保留调研时的推荐与仍未拍板的项。

| # | 问题 | 推荐 |
|---|---|---|
| 1 | “1/100”是否是必须达成的验收指标？ | **已采纳：放弃**；1/100 需要换引擎或改运行时，超出本调研与 ADR 约束。改用第 9 节的分口径目标（ADR-0002） |
| 2 | “≤30 MB / ≤25 MB”按原始文件、下载压缩还是安装后计量？ | **已采纳**：**原始产物**做 VS2 硬门禁（Windows ≤90 MB、Android 双 ABI debug ≤55 MB）；**下载体积**做产品目标（30 MB / 25 MB）；**安装后**单列报告 |
| 3 | 若自编译模板仍达不到 Android 25 MB，是否接受 AAB/ABI 分发？ | 推荐先完成模板实测；若仍差，再评估 AAB（arm64 约 23.3 MB），并明确它改变交付形态与签名 |
| 4 | 是否允许 release 导出替代 debug 验收？ | 推荐不替代；debug 包继续作为验收物，release 单列 |
| 5 | 音频模块现在是否可裁？ | 推荐本阶段保留（当前虽无音频，但后续切片需要），除非模板体积缺口必须靠它 |
| 6 | 最终目标是否改成 90/55 MB（原始）+ 30/25 MB（下载）？ | **已采纳：是**（ADR-0002）。30/25 MB 原始产物降为模板裁剪成功后的 stretch goal；不阻塞 VS2，也不再做资源层无效压缩 |

---

## 9. 补充调研：同类游戏体量基准与目标校准

> 目的：回答“30/25 MB 是否合理”。Windows 取 Steam 官方商店页的最低配置；Android 的 Google Play 不公布单一 APK 体积（AAB 按设备拆分），故用第三方镜像的 XAPK/APK 体积作量级参考。第三方数字随版本、ABI 与分发方式变化，不能当作精确验收值。

### 9.1 Windows 同类基准（官方商店页）

| 游戏 | 类型 | 最低内存 | 最低存储 |
|---|---|---:|---:|
| Dead Cells | 2D 像素动作 roguelite | 2 GB | 500 MB |
| Brotato | 2D 像素动作 roguelite | 4 GB | 200 MB |
| Skul: The Hero Slayer | 2D 像素动作 roguelike | 4 GB | 1 GB |
| Vampire Survivors | 2D 像素动作 roguelite | 1 GB | 2,500 MB |
| Enter the Gungeon | 2D 像素动作 roguelike | 2 GB | 2 GB |
| Celeste | 2D 像素平台动作（非 roguelike，作下限参照） | 2 GB | 1,200 MB |

- 存储区间 **200 MB–2.5 GB**，中位数约 **1.1 GB**；内存区间 **1–4 GB**，中位数 **2 GB**。
- 这些都是完整商业作品，含美术、音频与关卡；它们的“安装体积”不能直接当作本项目的内容预算。但它们说明：**同类市场的体量门槛是数百 MB 到数 GB，不是几十 MB。**

### 9.2 Android 同类基准（第三方镜像，量级参考）

| 游戏 | 第三方列出体积 | 最低 Android | 说明 |
|---|---:|---|---|
| Brotato | 309.4 MB | 7.0+ | XAPK，可能含多 ABI/拆分 |
| Soul Knight | 635.9 MB | 7.0+ | APK |
| Vampire Survivors | 1.2 GB | 7.0+ | APK |

- 区间约 **0.3–1.2 GB**，中位数约 **0.64 GB**。
- Google Play 用 AAB 按设备下发，实际每台设备的下载量可能小于镜像的“全量包”；但即使按每设备口径，同类也在数百 MB 量级。

### 9.3 本项目的位置

| 指标 | 本项目 | 与同类对照 |
|---|---:|---|
| Windows 原始 EXE | 84.37 MB | 最小同类（200 MB）的 **42%**；中位数（1.1 GB）的 **7.7%** |
| Windows 下载压缩（Deflate） | 31.18 MB | 最小同类的 **15.6%**；中位数的 **2.8%** |
| Android 双 ABI debug APK | 53.81 MB | 最小同类（309.4 MB）的 **17.4%**；中位数（635.9 MB）的 **8.5%** |
| Android 安装后 | 156.1 MB | 仍小于最小同类的全量包 |
| 目标 Windows 30 MB | 30 MB | 最小同类的 **15%**；中位数的 **2.7%** |
| 目标 Android 25 MB | 25 MB | 最小同类的 **8.1%**；中位数的 **3.9%** |

**判断**：当前包体已经显著小于同类商业作品；30/25 MB 不是市场门槛，而是“极小下载”的差异化目标。它是否值得继续投入，取决于产品是否把“极小安装体积极低门槛”当作卖点，而不是同类游戏的普遍要求。

### 9.4 运行时内存（与包体分开）

- 同类 Windows 最低内存 **1–4 GB**，中位数 **2 GB**；Godot 4.3 官方对“简单 2D 项目”的桌面导出门槛是 **2 GB RAM**，Android 原生是 **1 GB RAM**。
- 本项目 Windows 样本（空闲房间、启动后 5 秒）：Working Set **217.6 MiB**、Private Bytes **256.5 MiB**。这是单次样本，不是下限，也未覆盖战斗峰值。
- Android 样本未取得：本机模拟器没有安装 `org.pixelgamedemo.vs1`，未做安装/启动，因此不能给出 Android 内存数字。
- **结论**：包体压缩不按比例降低运行时内存；`disable_*` 与模块裁剪可能同时影响两者，但必须分别测量。25/30 MB 是磁盘指标，不是内存指标。

### 9.5 目标校准建议

把“包体”拆成三个口径，分别设目标，避免再次混用（已采纳为 [ADR-0002](../ADRs/0002-package-size-metrics.md)）：

| 口径 | Windows | Android | 当前 | 建议 |
|---|---|---|---|---|
| 下载体积（分发） | ≤30 MB（ZIP/7z） | ≤25 MB/设备（AAB arm64 release） | 31.18 MB Deflate；arm64 release 约 23.3 MB（估算） | 作为**产品目标**；Android 需改 AAB/release，属于交付变更 |
| 原始产物（验收） | ≤90 MB EXE | ≤55 MB 双 ABI debug APK | 84.37 MB / 53.81 MB | 作为 **VS2 门禁**；当前即通过，无功能回退 |
| 安装后（报告） | 84.37 MB | 156.1 MB | 已测/估算 | 单列报告，不与 25 MB 混用 |

已采纳结论（见 [ADR-0002](../ADRs/0002-package-size-metrics.md)）：

1. **1/100 不再作为任何阶段的指标**（第 2 节已证明不可达）。
2. **VS2 的硬门禁用“原始产物”口径**：Windows ≤90 MB、Android 双 ABI debug ≤55 MB。当前已满足，先保证玩法推进，不让包体阻塞切片。
3. **“下载体积”作为产品目标保留**：Windows 30 MB 已接近（31.18 MB），Android 25 MB 只能通过 AAB/单 ABI release 达到，需单独立项审批。
4. **“原始产物 30/25 MB”降为模板裁剪成功后的 stretch goal**：先做 Windows 模板消融；若 Windows 都达不到，Android 不应先投入。
5. **不再为指标做资源层压缩**：资源只占 0.18%–0.20%，已证明无效；也不允许删 ABI、删功能、换引擎来“达标”。

### 9.6 对“是否应暂时搁置盲目压缩”的回答

**是。** 在口径确认与 Windows 模板实测之前，应暂停“为了指标强行压小”的行为：1/100 不可能；30/25 MB 远低于同类且当前包体已经很小；继续压资源的边际收益接近零，而裁剪模板有明确的功能回归风险。下一步只做一件有边界的事——按第 7 节做 Windows 空项目消融，拿到“官方模板能压到多少”的事实，再决定是否把 30/25 MB 保留为硬指标。

---

## 10. 来源

**Godot 4.3 官方文档**

1. [Optimizing a build for size](https://docs.godotengine.org/en/4.3/contributing/development/compiling/optimizing_for_size.html) — strip/LTO、`optimize=size`、文本服务、`disable_3d`（约 −15%）、`disable_advanced_gui`、模块裁剪、`debug_symbols=no`、7z 分发建议。
2. [Introduction to the buildsystem](https://docs.godotengine.org/en/4.3/contributing/development/compiling/introduction_to_the_buildsystem.html) — `platform`、`target`、`arch`、`optimize`、`production`、`lto`、`custom_modules`、`custom.py`/`--profile`。
3. [Compiling for Windows](https://docs.godotengine.org/en/4.3/contributing/development/compiling/compiling_for_windows.html) — Windows 模板构建前置。
4. [Compiling for Android](https://docs.godotengine.org/en/4.3/contributing/development/compiling/compiling_for_android.html) — Android 模板、NDK、Gradle 前置。
5. [Exporting for Windows](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_windows.html) — PCK 内嵌、签名与杀软误报。
6. [Exporting for Android](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_android.html) — ABI 打包、AAB、自定义模板、debug keystore。
7. [Gradle builds for Android](https://docs.godotengine.org/en/4.3/tutorials/export/android_gradle_build.html) — Gradle 构建模板机制。
8. [Exporting projects](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_projects.html) — 导出过滤、PCK/ZIP、导出模板。

**Godot 4.3-stable 源码**

9. [`SConstruct`](https://github.com/godotengine/godot/blob/4.3-stable/SConstruct) — `disable_3d`、`disable_advanced_gui`、`module_<name>_enabled`、`custom.py`/`profile`。
10. [`platform/windows/export/export_plugin.cpp`](https://github.com/godotengine/godot/blob/4.3-stable/platform/windows/export/export_plugin.cpp) — `binary_format/architecture`、`application/modify_resources`、签名选项；`embed_pck` 读取。
11. [`platform/android/export/export_plugin.cpp`](https://github.com/godotengine/godot/blob/4.3-stable/platform/android/export/export_plugin.cpp) — `gradle_build/export_format`（APK/AAB）、`gradle_build/compress_native_libraries`、`min_sdk`、`target_sdk`、`architectures/*`。
12. [`platform/android/java/app/AndroidManifest.xml`](https://github.com/godotengine/godot/blob/4.3-stable/platform/android/java/app/AndroidManifest.xml) — 清单未显式声明 `extractNativeLibs`，由构建配置决定。
13. [`platform/android/java/app/build.gradle`](https://github.com/godotengine/godot/blob/4.3-stable/platform/android/java/app/build.gradle) — `useLegacyPackaging`、`doNotStrip`。
14. [Godot 4.3-stable 发布标签](https://github.com/godotengine/godot/releases/tag/4.3-stable)。

**Android 官方交付文档**

15. [Reduce app size](https://developer.android.com/topic/performance/reduce-apk-size) — AAB 按设备拆分、R8/资源收缩、`useLegacyPackaging`、原生库剥离、下载体积限制（APK 100 MB / AAB 200 MB 的文档口径）。
16. [Android App Bundle](https://developer.android.com/guide/app-bundle) — AAB 生成按设备优化的 APK；压缩下载上限。
17. [Play Console Help：app size limits](https://support.google.com/googleplay/android-developer/answer/9859372) — 当前 compressed download size 上限与计量方式。

**本项目内证据**

18. `docs/ADRs/0001-engine-choice.md` — “默认包体大、需自编译模板、估计 5–10 MB”的风险记录（估计，未验证）。
19. `docs/specs_and_tickets/vertical-slice-1.spec.md` — Windows ≤30 MB / Android ≤25 MB 预算及“不在本切片强制”的说明。
20. `README.md` — 历史实测 84,255,856 字节与工具链版本。
21. `export_presets.cfg`、`project.godot` — 预设与渲染/输入/纹理设置。
22. `scripts/export_windows.ps1`、`scripts/export_android.ps1`、`scripts/verify_android_apk.ps1` — 导出与验收口径。

**同类游戏与运行时内存（第 9 节）**

23. [Dead Cells — Steam](https://store.steampowered.com/app/588650/Dead_Cells/) — 最低 2 GB RAM、500 MB 存储。
24. [Brotato — Steam](https://store.steampowered.com/app/1942280/Brotato/) — 最低 4 GB RAM、200 MB 存储。
25. [Skul: The Hero Slayer — Steam](https://store.steampowered.com/app/1147560/Skul_The_Hero_Slayer/) — 最低 4 GB RAM、1 GB 存储。
26. [Vampire Survivors — Steam](https://store.steampowered.com/app/1794680/Vampire_Survivors/) — 最低 1 GB RAM、2,500 MB 存储。
27. [Enter the Gungeon — Steam](https://store.steampowered.com/app/311690/Enter_the_Gungeon/) — 最低 2 GB RAM、2 GB 存储。
28. [Celeste — Steam](https://store.steampowered.com/app/504230/Celeste/) — 最低 2 GB RAM、1,200 MB 存储。
29. [Brotato — APKPure](https://apkpure.com/brotato/com.brotato.shooting.survivors.action.roguelike) — 第三方列出的 XAPK 体积约 309.4 MB，Android 7.0+。
30. [Soul Knight — APKPure](https://apkpure.com/soul-knight/com.ChillyRoom.DungeonShooter) — 第三方列出的 APK 体积约 635.9 MB，Android 7.0+。
31. [Vampire Survivors — APKPure](https://apkpure.com/vampire-survivors/com.poncle.vampiresurvivors) — 第三方列出的 APK 体积约 1.2 GB，Android 7.0+。
32. [Godot 4.3 System requirements](https://docs.godotengine.org/en/4.3/about/system_requirements.html) — 桌面原生 2 GB RAM、Android 原生 1 GB RAM；Compatibility 最低 Android 6.0。

---

## 附录 A：本地只读测量命令与输出摘要

以下命令均未修改任何文件；Deflate 测量写入系统临时目录后删除。

### A.1 文件与哈希

```powershell
Get-Item -LiteralPath $exe, $apk | Select-Object FullName, Length
Get-FileHash -LiteralPath $exe, $apk -Algorithm SHA256
```

输出摘要：

```text
PixelGameDemo.exe  84368016  2D235C767B7E66AE4D2214B28C5A2288566601A9ECA0CD5E815ADEAE8A827B30
PixelGameDemo-debug.apk  53812032  33B3538E428113C0533F9B31097B10B4424BA59F49759063D5F73F67B8A92F2D
```

### A.2 APK 分组

```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($apk)
$z.Entries | Group-Object { ... } | ForEach-Object { ... }
$z.Dispose()
```

输出摘要：

```text
META-INF       entries=25 csum=633        usum=705
dex            entries=3  csum=2296998    usum=5968556
lib/arm64-v8a  entries=2  csum=24052864   usum=72428024
lib/x86_64     entries=2  csum=27217300   usum=77415464
assets         entries=86 csum=107023     usum=152458
other          entries=10 csum=64842      usum=90330
res            entries=61 csum=37325      usum=54323
TOTAL          c=53776985  u=156109860    entries=189
```

### A.3 模板测量

```powershell
Get-ChildItem "$env:APPDATA/Godot/export_templates/4.3.stable" -File |
  ForEach-Object { '{0,12} {1}' -f $_.Length, $_.Name }
```

输出摘要：

```text
  84214784 windows_release_x86_64.exe
  84108800 windows_debug_x86_64.exe
 108805475 android_debug.apk
  92175886 android_release.apk
```

### A.4 EXE 内嵌 PCK

```powershell
$fs = [IO.File]::OpenRead($exe)
$len = $fs.Length
$fs.Position = $len - 4MB
$buf = New-Object byte[] (4MB)
$null = $fs.Read($buf, 0, $buf.Length)
$fs.Dispose()
$s = [Text.Encoding]::ASCII.GetString($buf)
$s.IndexOf('GDPC')   # 4,041,072；绝对偏移 84,214,784，尾部 153,232 字节
```

### A.5 下载压缩（Deflate）

```powershell
$in = [IO.File]::OpenRead($exe)
$fs = [IO.File]::Create("$env:TEMP/pixel_size_survey.tmp")
$ds = [IO.Compression.DeflateStream]::new($fs, [IO.Compression.CompressionLevel]::Optimal)
$in.CopyTo($ds); $ds.Dispose(); $fs.Dispose(); $in.Dispose()
(Get-Item "$env:TEMP/pixel_size_survey.tmp").Length   # 31,180,663
Remove-Item "$env:TEMP/pixel_size_survey.tmp"
```

### A.6 Android 清单 `extractNativeLibs`

二进制 AXML 解析结果：

```text
utf8=False strings=87 extractNativeLibs_index=30
attr=extractNativeLibs dataType=0x12 data=0xFFFFFFFF bool=True
```

---

## 附录 B：术语

| 术语 | 含义 |
|---|---|
| PCK | Godot 的项目资源包；`embed_pck=true` 时追加在 EXE 尾部 |
| 模板 / export template | Godot 官方编译好的运行时二进制，导出时与项目数据拼接 |
| ABI | Android 原生库架构，本项目为 `arm64-v8a` 与 `x86_64` |
| AAB | Android App Bundle，上传后由商店按设备拆 APK |
| `extractNativeLibs` | 安装时是否把 `.so` 解压到文件系统；为 true 时安装后占用显著大于 APK |
| 同口径 | 原始产物字节数，不把下载压缩、安装器、删 ABI 或删功能计为减重 |
| 消融 | 每次只加一个构建开关，测量其独立收益，便于归因与回退 |
