# 阶段 3.5 中文 UI 清晰度原型

推荐以 **P1** 作为下一轮候选。寒蝉点阵体拆开了基线中挤在一起的「锁」「致」「净」等笔画，仍保留与角色轮廓一致的硬像素边。P3 的长句最容易读，可留作用户对照。它和 P2 共用的字库按替换估算只剩约 30 KB 包体余量。

本地分支为 `prototype/ui-clarity`，基线为 `eaf0793d19ed331e03b8505377f7efdf211706bf`，`merged_into_mainline=false`。入口是 [ui_clarity_prototype.tscn](../../scenes/prototype/ui_clarity_prototype.tscn)，引擎实测为 `4.3.stable.official.77dcf97d8`，使用 Compatibility 渲染。

## 四组观感

| 方案 | 逻辑尺寸 / 拉伸 / 相机 | 正文 / 标题 | 画面上可直接核对的差异 |
| --- | --- | --- | --- |
| P0 | 320×180 / `viewport` / ×1 | Fusion Pixel 8 / 10 px | 「受击无敌」和「锁血保护」的竖钩与相邻笔画容易并成块，数字和场景轮廓仍利落 |
| P1 | 640×360 / `viewport` / ×2 | ChillBitmap 16 / 16 px | 「暴击概率」和「随机负面印记」能看出内部留白，线条偏细，标题靠颜色区分层次 |
| P2 | 640×360 / `viewport` / ×2 | Noto Sans SC 16 / 20 px | 字重和标点更易扫读，灰阶边缘随视口放大成 Windows 的 2×2 像素、MuMu 的 3×3 像素 |
| P3 | 320×180 / `canvas_items` / ×1 | Noto Sans SC 8 / 10 px | 「不触发锁血保护」字缘最平顺，战中飘字与 HUD 更接近现代 UI，和硬边角色的风格反差最大 |

四组均使用 `integer`。P3 打开 `snap_2d_transforms_to_pixel`，同一份矢量字库由 Godot 自动采用 Windows ×4、MuMu ×6 的字体过采样。Windows 的视口纹理分别是 P0 320×180、P1/P2 640×360、P3 1280×720。两个采集尺寸都是 16∶9，画布填满画面，本轮没有异形屏黑边样本。

战斗实景复用 `room_01.tscn`、`FollowCamera`、敌人、平台、`HealthHud`、触控和飘字。原型额外覆上自绘的 48×48 像素角色贴图，并把三格生命文字摆在心格右侧，命中帧可看到「3 / 3 锁血2」和飘字 10。四组重播都经过相机 X=160 到 182 的区间。定格中角色和平台边缘保持利落，逐帧 mixels 与不同宽高比下的触点仍需在动态试玩中裁定。

## Windows 与 MuMu 12

Windows 使用 RTX 5070 Ti Laptop GPU，窗口为 1280×720。P0/P1/P2 的 `get_viewport().get_texture()` 原始图按整数最近邻放大后保存，P3 保存完整分辨率纹理。MuMu 12 使用 API 35、型号 `V2185A`、ADB `127.0.0.1:7555`，通过 Python 读取 `adb exec-out screencap -p` 得到 1920×1080 的系统截图。PNG 均为首次有效挥砍命中或稳定卡片画面。

每个视图用 `RenderingServer.frame_post_draw` 计 3 个完整秒。Windows 战斗首秒包含一次纹理读取和保存 PNG，FPS 供快速比较。Android 在采样后重新回放并停在真实命中帧供 ADB 抓图，3 次 `dumpsys meminfo` TOTAL PSS 在运行采样窗口内取样。PSS 按同进程顺序采样，首组处在冷启动，各组之间共享缓存。

| 方案 | 视图 | Windows FPS（3 秒） | MuMu FPS（3 秒） | MuMu PSS（3 样本，KiB） |
| --- | --- | --- | --- | --- |
| P0 | 战斗 | 231 / 239 / 239 | 59 / 60 / 60 | 220,387 / 213,527 / 198,891 |
| P0 | 卡片 | 238 / 240 / 237 | 60 / 59 / 60 | 197,668 / 197,720 / 197,720 |
| P1 | 战斗 | 233 / 240 / 238 | 60 / 60 / 60 | 197,382 / 197,346 / 197,346 |
| P1 | 卡片 | 238 / 240 / 239 | 60 / 60 / 59 | 197,136 / 197,072 / 197,072 |
| P2 | 战斗 | 233 / 240 / 238 | 60 / 60 / 60 | 197,548 / 197,500 / 197,500 |
| P2 | 卡片 | 239 / 240 / 239 | 60 / 60 / 60 | 197,708 / 197,644 / 197,644 |
| P3 | 战斗 | 233 / 240 / 239 | 59 / 60 / 60 | 207,312 / 207,264 / 207,264 |
| P3 | 卡片 | 239 / 240 / 239 | 60 / 60 / 60 | 211,712 / 211,668 / 211,668 |

MuMu 战斗最低完整秒 **59 FPS**，全部视图的 PSS 峰值 **220,387 KiB**（225.68 MB）。Windows 原始日志保留 PNG 解码器的 `tRNS` 警告，八张采样图与两张拼图均可解码。

阶段 3.5 的战斗参考线为最低 45 FPS、PSS ≤ 250,000,000 B。原型使用一房一怪、三秒分桶和单个应用进程，正式玩法仍需跑完整 Android 24 节点取证。

## 字库来源与包体

两个子集均命中 `scripts/tools/subset_ui_font.py` 收集的 3,873 个字符，包括 GB2312 一级的 3,755 个汉字、运行时字符和标点。P1 采用寒蝉点阵体 16px 的完整款，发布标签 `v2.502`、字体内版本 `1.000`，按 SIL OFL 1.1 分发，仓库保留上游完整许可。Ark Pixel 16px `2026.09.01` 的 `zh_cn` 文件只命中 181 个目标字符，秋叶圆体 `Build_20260501` 的子集 `.fontdata` 超过预算，因此使用覆盖充足且更小的寒蝉点阵体。[ChillBitmap v2.502](https://github.com/Warren2060/ChillBitmap/releases/tag/v2.502) · [Ark Pixel 2026.09.01](https://github.com/TakWolf/ark-pixel-font/releases/tag/2026.09.01) · [秋叶圆体 Build_20260501](https://github.com/Astro-2539/ZLabs-RoundPix-16px/releases/tag/Build_20260501)

P2/P3 采用 Google Fonts 提供的 Noto Sans SC `2.004-H2`，固定提交 `2894aab31764f10f29c421bdfd2340d3b382d384`，按 SIL OFL 1.1 分发。TrueType 可变源字库先实例化为 `wght=400`，再做子集。Godot 导入用灰阶抗锯齿 `antialiasing=1` 和 `MSDF=false`，并以 `oversampling=0.0` 继承窗口值。两份候选均关闭系统字体回退。P1 关闭抗锯齿和次像素定位。[Noto Sans SC 固定来源](https://github.com/google/fonts/tree/2894aab31764f10f29c421bdfd2340d3b382d384/ofl/notosanssc)

| 字库 | 上游 TTF（B） | 子集 TTF（B） | Windows `.fontdata`（B） | Android `.fontdata`（B） | APK 内 ZIP 压缩（B） |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fusion Pixel 10px | 沿用仓库子集 | 620,260 | 233,138 | 233,138 | 232,651 |
| Fusion Pixel 8px | 沿用仓库子集 | 481,760 | 169,095 | 169,093 | 168,519 |
| P1 ChillBitmap 16px | 12,636,508 | 964,632 | 350,390 | 350,391 | 347,587 |
| P2/P3 Noto Sans SC Regular | 17,772,300 | 1,211,112 | 893,478 | 893,477 | 893,305 |

阶段 3 已验包的两份 Fusion Pixel 条目是 232,654 B 和 168,520 B，共 **401,174 B**。当时 APK 为 54,477,301 B，距 55,000,000 B 还有 **522,699 B**。用候选 APK 内压缩条目替换这 401,174 B 得出表中净值。整包实际大小仍会受 ZIP 元数据、对齐、签名和资源重导入影响。

| 单字库替换方案 | 字库条目净增减（B） | 按阶段 3 APK 推算（B） | 至 55,000,000 B 剩余（B） |
| --- | ---: | ---: | ---: |
| P1 ChillBitmap 16px | -53,587 | 54,423,714 | 576,286 |
| P2/P3 Noto Sans SC Regular | +492,131 | 54,969,432 | 30,568 |

同机重建的基线 APK 为 **54,477,177 B**，四方案原型 APK 为 **55,736,172 B**，实测增量 **+1,258,995 B**。原型已安装的 SHA-256 为 `91b93d4e3f38d1fa9683f2ea3e3ff81816e8e6b57fccac300d2864adfb929078`。

四方案包同时带旧字库和两个候选，只用于取证。导出在临时目录中把入口改为原型、启用 `ui_clarity_capture` 并用独立应用 ID `org.pixelgamedemo.uiclarity` 签出 debug APK。基线以原 SHA 同机重建，主线工作区配置保持原样。

## 复现

在原型工作树运行，Windows 工具链路径与任务单一致。Python 依赖 Pillow，重制字库时另外使用 fontTools。

```powershell
$godot = 'E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe'
& $godot --headless --path . --import
& $godot --path . res://scenes/prototype/ui_clarity_prototype.tscn
```

按 `1`–`4` 或点击顶部方案，按 `Tab` 或点击「卡片/战斗」切换视图。战斗中 `A/D` 移动、`J` 挥砍、`Space` 跳跃。触屏可用摇杆和右下角按键。

```powershell
& $godot --path . res://scenes/prototype/ui_clarity_prototype.tscn -- --auto-capture --out-dir reports/prototype-ui-clarity
python -B scripts/prototype/capture_ui_clarity.py montage
python -B scripts/prototype/capture_ui_clarity.py android
```

重制字库时，将寒蝉发布包中的 `ChillBitmap_16px.ttf` 和 Google Fonts 固定提交中的 `NotoSansSC[wght].ttf` 下载到工作树根目录，运行以下命令。

```powershell
python -B scripts/prototype/subset_clarity_fonts.py 'ChillBitmap_16px.ttf' 'NotoSansSC[wght].ttf'
```

## 证据

| 路径（相对于 `reports/prototype-ui-clarity/`） | 内容 |
| --- | --- |
| `compare_ui_cards_2x2.png`、`compare_battle_2x2.png` | Windows 两张 2×2 对比图，保留每格 1280×720 |
| `p0_cards.png` 至 `p3_cards.png`、`p0_battle.png` 至 `p3_battle.png` | Windows 八张原图 |
| `windows_metrics.json`、`windows-capture.log`、`windows-input.log` | Windows 三秒分桶、纹理尺寸、自动采集和键鼠切换结果 |
| `fontdata_inventory.json` | 源字体与子集 SHA-256、Windows 导入尺寸和 APK 字库条目大小 |
| `android/compare_ui_cards_2x2.png`、`android/compare_battle_2x2.png` | MuMu 两张 2×2 对比图，保留每格 1920×1080 |
| `android/p0_cards.png` 至 `android/p3_cards.png`、`android/p0_battle.png` 至 `android/p3_battle.png` | MuMu 八张系统原图 |
| `android/android_metrics.json`、`android/capture.log`、`android/*_meminfo_*.txt` | APK 与设备安装 SHA-256、Godot FPS、24 次 PSS 原始采样 |
| `android/input-check.log`、`android/signature.log` | ADB 点击四个方案、切回战斗并打开和关闭触屏设置，APK v2 签名校验通过 |
