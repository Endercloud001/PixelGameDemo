# D4 猫原型 · 96×96 立绘与动作

- 分支 `prototype/d4-cat-v2`，`merged_into_mainline=false`
- 本轮起点 `7f1732d`，此前的程序化版本可从该提交复查。开工基线为 `90c2d5e8b4f566fe4410e8ad8bc29ffc56738e62`。
- 本机验证引擎为 Godot `4.3.stable.official.77dcf97d8`，Compatibility 渲染器。
- 用户在 `9e590f8` 通过静态形象。动作原型直接从该提交的透明立绘取样，待机第 0 帧使用同一张 PNG。

## 画布和取样

素材 [neko_96.png](../../prototypes/d4_cat_v2/neko_96.png) 是原生 96×96 RGBA8 的单张全身立绘。由用户提供的 [参考图](../images/neko_reference.jpg) 恢复可见网格，一格对应成品一像素。角色本体 66×77 px，位于 `(15, 9)`。尾尖、剑尖、双脚高差和两只眼的形状来自同一网格，保留原图的比例。

每个 16×16 源格取中心 6×6 像素的 RGB 中值。按原图色块与炭灰底的差异提取轮廓，剑缘及衣靴等五个接近底色的暗格单独保留。输出保留原图轮廓色，背景完全透明，JPEG 中单格内部的压缩波动归并成一个颜色。

## 动作

- 待机保留原站姿，围巾和尾尖轻摆，间隔约 2.35 秒播放一次眨眼。两只眼沿用原来的大小和位置。
- 奔跑为原地六帧循环，约 0.47 秒一轮。每半步分成落脚、收腿和蹬地，双臂与抬膝反向，肩绕胯改变前倾角，头部跟随肩颈并轻微滞后。
- 急停先向前撑开双脚，再收回脚步。挥剑先压低后脚和收肩，随后前脚踏出，肩胯与剑一起向右越过支撑点，最后顺着剑势收回。急停和挥剑各播一次，然后回到原站姿。
- 16 张 96×96 姿势来自同一张立绘。头脸复制源像素，眨眼只改眼部。躯干与双臂绕各自关节预采样，腿部从髋、膝到靴口逐段调整，靴底保持成块。

## 预览与复查

使用 Godot 4.3 在仓库根目录执行：

```powershell
$d4Godot = 'E:\Godot_4.3\Godot_v4.3-stable_win64_console.exe'
& $d4Godot --headless --path . --import
& $d4Godot --path . res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn
& $d4Godot --headless --path . --script res://prototypes/d4_cat_v2/verify_d4_cat_v2.gd
```

预览同屏显示 3×、2×、1×。右下用按钮或 `1` 至 `4` 选动作，空格暂停或继续，右上角可切换炭灰底和浅底。运行场景时附加 `-- --capture` 会在本地忽略目录 `reports/d4-cat-v2-motion/` 生成七张 640×360 截图，包含奔跑两侧落脚和挥剑的蓄力、斩击、跟随。

无头校验对比参考图重新取样的像素数据、PNG 和 Godot 导入后的有效像素，同时检查 16 张独立姿势、原样待机首帧、各姿势的头脸、四种动作的时序，以及三种预览倍率同步。奔跑和挥剑还分别检查扣除头部位移后的躯干与后臂变化。重新生成透明 PNG 可运行：

```powershell
& $d4Godot --headless --path . --script res://prototypes/d4_cat_v2/reference_reconstruction.gd
```
