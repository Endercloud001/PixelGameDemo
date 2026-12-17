# 阶段 7 G2 · 三套 UI 同帧可读性

保留 C 默认。它的 HUD 文字最低对比度为 14.12∶1，三套中最高。真正需要复核的是摇杆中心，预警加描边后仍有连续 30 列低于 3∶1。用户尚未签收。

本地分支 `prototype/stage7-readability`，基线 `6c8d6202a0eb048ff204d9c21e2dd87089f4fb8a`，`merged_into_mainline=false`。本实验仅使用主树未提交的 2026-12-17 访谈 Q5/Q8、体验规范 §1.3、美术圣经 §2/§5 和 stage07 附件作设计依据。Windows 键鼠，Android 触屏。原型不写设置。

## 同帧索引

原图在本工作树 `reports/stage7-g2-readability/`。每个文件名将 `after` 换成 `before` 即为修正前，加后缀 `_desktop` 看无触控图，加 `_blank` 看触控去字底图。后缀放在 .png 前。36 张均由 Godot 4.3.stable.official.77dcf97d8 / OpenGL 3.3 Compatibility / RTX 5070 Ti Laptop 的视口直接保存，640×360，无缩放。

| 主题 | 战斗触控图 | 事件触控图 | HUD 文字 | 标题与叙事 | 收益 / 代价，前 → 后 |
| --- | --- | --- | --- | --- | --- |
| A 羊皮星图手记 | [A HUD](../../reports/stage7-g2-readability/A_hud_after.png) | [A 事件](../../reports/stage7-g2-readability/A_event_after.png) | 12.90 | 12.90 | 2.78 / 2.97 → 5.44 / 5.73 |
| B 清透暖木绘本 | [B HUD](../../reports/stage7-g2-readability/B_hud_after.png) | [B 事件](../../reports/stage7-g2-readability/B_event_after.png) | 11.21 | 11.21 | 2.61 / 2.80 → 5.12 / 5.38 |
| C 极简暗夜金线 | [C HUD](../../reports/stage7-g2-readability/C_hud_after.png) | [C 事件](../../reports/stage7-g2-readability/C_event_after.png) | 14.12–15.48 | 14.48–15.62 | 3.53 / 3.30 → 5.63 / 5.23 |

先比 [B 浅底旧选项](../../reports/stage7-g2-readability/B_event_before.png) 与 B 事件，再比 [C 无描边](../../reports/stage7-g2-readability/C_hud_before.png)、C HUD 和 [C 无触控](../../reports/stage7-g2-readability/C_hud_after_desktop.png)。人工检查能否一眼读出恢复量和生命代价，能否沿黄色预警穿过左摇杆、右攻击键，能否分辨第四节点和角色轮廓。

## 复跑

在原型树根目录使用 PowerShell。新检出先导入一次。左右键或鼠标左键切主题，空格或右键切弹窗，B 看改前，T 隐藏热区。窗口标题显示状态。截图命令覆盖同名输出。

```powershell
$godot = 'E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe'
$scene = 'res://prototype/stage7-readability/probe.tscn'
& $godot --headless --path . --import
& $godot --path . --rendering-method gl_compatibility $scene
# 一次生成全部原生帧
& $godot --path . --rendering-method gl_compatibility $scene -- --capture
# Python 需 Pillow、NumPy、fontTools
python -B prototype/stage7-readability/scan.py --compact
python -B prototype/stage7-readability/measure.py --compact
python -B prototype/stage7-readability/measure.py --only-failing
```

## 测量与修正

- 固定钴蓝、宝石红、白石高彩宫殿压力场，复用幻想房瓦片、猫娘首帧、HealthHud 图标、UiThemeCatalog 主题和 ChillBitmap 16px。统一 40px HUD、8 节点、12×12 九宫格四边各 4px、左图右文及两只同底按钮。5 环共 160 发。每个版本三套 HUD 在 y≥40 区域逐像素相同。触控直接调用 TouchControls 默认绘制，摇杆 (84,268) 半径 52，跳跃和攻击各 72×72，默认透明度参数 0.85。
- 以有字和去字 PNG 的差分提取字像素，逐点线性化 sRGB，亮度权重 0.2126/0.7152/0.0722，亮暗各加 0.05 后相除。实验筛查文字 4.5∶1，选色留至 5∶1。初始红绿是压力样本。按 2% 步长向黑（A/B）或白（C）混合，穷举 0–100%，无随机种子。51 组中 34 组可行，第 16 步 B 绿仅 4.91，第 17 步全过，固定 A/B 为 #0f6449、#963138，C 为 #65bb9f、#ed888f。保留收益和损失动词，混合得失建议逐段着色，原型只测整行主色。
- HUD 5 行测区，弹窗含 HUD 共 13 行测区。字体 cmap 全覆盖，字形前进宽度均在框内，差分未越界，最少右余 6px、下余 3px。叙事手动分 5 行，最长 272/344px，未检验自动换行或其他事件。触控与字像素差异交集为 0。弹窗覆盖战场，须暂停并禁用底层输入，本实验只做静帧。
- 触控相对桌面改变 19,444 个战斗像素，含 13/160 个弹心。以 x=12…627、y=268 黄色核心对 y=266、270 两侧的较小对比度逐列筛查 3∶1。上下各加 2px 深边后，桌面 397 → 616 列，触控 348 → 565 列。触控修正后范围 1.45–15.72，低于线的 51 列全在触控覆盖处，最长 x=69…98。建议下一轮在热区外补方向标记，保留原命中区，复测按下态、动态摇杆和拇指实遮。静帧只能测局部边缘，不能证明玩家反应速度或 Android 真机体验。
- 证据目录含 `frames.json`、`metrics.json`、`scan.json`、`commands.txt`、`render.log`、`smoke.log` 和 `hud-suite/`。测量初次按 GBK 读 JSON 退出 1，改显式 UTF-8 后退出 0。截图时 Visual 换父出现 owner 警告，随后只补清空 owner，三帧烟测退出 0，未重复批量截图。烟测有 libpng tRNS 警告。局部 HUD 套件 4/4，0 孤儿，退出 0，退出清理仍报 ObjectDB 泄漏和 1 个资源在用。仅作诊断，未执行全量门禁。

## G2 补测 · 触控区内的预警

优先保留原描边和触控层级，在热区外补方向提示，并让标记避开弹幕。当前固定箭头仍挡住 (417,258) 的弹心，不能直接定稿。核心上绘能改善按下态线条，却没有消除静止的 51 列缺口，还切穿了摇杆和攻击图标。

原型起点 `a971f7d4c9a7814f012e0365a9cbea413e2ffd33`。独立目录 [reports/stage7-g2-touch/](../../reports/stage7-g2-touch/) 保留 24 张实拍与 4 张图标测量遮片。主对照为 [双按基线](../../reports/stage7-g2-touch/both_base.png)、[双按外侧箭头](../../reports/stage7-g2-touch/both_arrows.png)、[双按核心上绘](../../reports/stage7-g2-touch/both_core.png)，遮挡对照为 [基线](../../reports/stage7-g2-touch/both_base_thumb.png)、[外侧箭头](../../reports/stage7-g2-touch/both_arrows_thumb.png)、[核心上绘](../../reports/stage7-g2-touch/both_core_thumb.png)。静止基线与上一轮 C_hud_after.png 的 SHA-256 完全一致，原图 36/36 校验一致。

| 触控状态与文件前缀 | 描边基线 /616 | 热区外箭头 /616 | 核心上绘 /616 | 双拇指遮挡后基线、箭头、核心 /444 |
| --- | ---: | ---: | ---: | --- |
| 静止 idle | 565 | 565 | 565 | 440、440、440 |
| 摇杆右推 80% stick | 491 | 491 | 565 | 390、390、440 |
| 攻击按下 attack | 510 | 510 | 565 | 440、440、440 |
| 同时按下 both | 436 | 436 | 565 | 390、390、440 |

- **线条**。三组共用上轮 C 战斗帧、触控布局和绘制回调。直接注入绘制状态，右推时摇杆圆点移至 (111,268)。沿用 3∶1 双侧取低，统计达标列。核心上绘只把 y=267…269 黄色移到触控上方，深边仍在下层。静止最低值由 1.45 升至 2.03，摇杆中心仍低于线。双按基线低对比增至 180 列，其中 x=32…135 的整段摇杆底都未达标。
- **控件**。按项目绘制坐标复刻三色图标遮片，逐像素对照同状态无拇指基线。箭头不改动图标，核心上绘在四态均覆盖摇杆 90/716（12.6%）、攻击 25/320（7.8%）、跳跃 0/238。覆盖率只衡量图形损失，实际辨认速度待人工复核。核心另改变 (78,268) 弹心。箭头底板各 28×21，右侧盖住 (417,258)，可优先试透明底加窄描边或动态避弹。
- **遮挡与方向**。额外叠两枚半径 44px 不透明圆，左指在 (84,268) 或 (126,268)，右指在 (582,254)，静止按悬指处理。预警 7px 高度内有遮挡即剔除该列，共剔除 172 列。剩下 444 列单独计分。两指完全挡住摇杆圆点和攻击图标，跳跃图标仍完整。模拟攻击从左向右，两组右向双箭头各 112/112 像素保留，底板对比 15.72∶1。基线和上绘只能看出水平轴，单帧没有左右指向。此实验只证实方向线索可见，未测玩家判断率、真机指腹范围或移动弹幕。
- **复跑**。在原型树根目录执行下列命令。文件按 `状态_base|arrows|core` 命名，遮挡图追加 `_thumb`，遮片用 `_marks`。列区间、图标损失及变化弹心坐标见 `metrics.json`，命令与退出码见 `commands.txt`，渲染器见 `render.log`，校验和见 `sha256.txt` 和 `original-check.txt`。

```powershell
& 'E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe' --path . --rendering-method gl_compatibility res://prototype/stage7-readability/touch.tscn -- --capture
python -B prototype/stage7-readability/touch_measure.py --compact
python -B prototype/stage7-readability/touch_measure.py --only-failing
```
