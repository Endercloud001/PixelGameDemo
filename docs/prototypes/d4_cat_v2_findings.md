# D4 猫原型 v2

- 任务 `task_2229b63af26d`，派发 `ctx_a613191c3213`
- 实际模型 `gpt-6.2-sol`，推理强度 `medium`，取自本会话的 `turn_context`
- 工作树 `E:/Learning Files/Codex Project/PixelGameDemo/.orca/workspaces/PixelGameDemo/prototype-d4-cat-v2`
- 分支 `prototype/d4-cat-v2`，开工 HEAD `90c2d5e8b4f566fe4410e8ad8bc29ffc56738e62`
- 开工时 `main` 与 `origin/main` 指向该基线，交付复查时两者均已推进至 `91f7d64d6d563fdef333a8154d2ce36465185b6e`，原型仍从指定基线提交
- Godot `4.3.stable.official.77dcf97d8`
- `merged_into_mainline=false`

## 对图结果

用户要求优先贴近 [参考图](../images/neko_reference.jpg)，因此把六层源画布提高到原生 96×96。按参考图重画了耳内浅色毛簇、下垂的碎刘海、左下弯尾、肩甲亮边和短靴扣。原版 48×48 存于本分支提交 `89df44b`。新版在 320×180 世界中仍占用 48×48 单位，2× 相机把一个源像素映射为一个逻辑像素。暖橘站姿实景高度含描边为 82 px。

两只眼仍各占 4×4 世界单位，源像素格增至 8×8，分别绘制睫线、冷白反光与琥珀下缘。远眼被刘海牵住一角，近眼保留参考图的竖向高光。参考图的发簇色阶和皮革接缝仍更丰富，右侧 3× 头肩窗可直接观察差异。

浅底开关描边的两张图使用同一第 0 帧。暖橘猫实景区域改变了 397 个像素，均为 `#2A1B24`，每个变化像素都与原色块四邻接。关描边时银蓝猫的靴子更容易融入房间地面。深底保留轮廓后，前臂和金护手仍相邻，用户可直接评估是否接受这一处简化。

## 试玩

```powershell
$godot = 'E:\Godot_4.3\Godot_v4.3-stable_win64_console.exe'
& $godot --path . res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn
```

- 从仓库根目录启动。左侧并排是同姿势的暖橘猫和银蓝变体，右侧复用暖橘部件的视口纹理做 3× 头肩检视。深背景下，检视窗底色接近参考图的炭灰。
- `1` 待机、`2` 奔跑、`3` 急停、`4` 攻击，空格自动循环，`B` 浅深背景，`O` 描边。底部同一排支持鼠标和触摸。奔跑在原地展示四步，急停与攻击播放完自动回待机。
- 部件专用透明 `SubViewport` 先合成六层，再对最终 Alpha 采样描边。启动时生成的 17 张部件图覆盖 2 张尾与围巾、1 张后手、5 张腿、3 张躯干、3 张头、3 张前手与剑。刀光画在挥砍剑帧内。
- 派发把色板称为 14 色，逐项列出 20 个色值。采用逐项色值，主方案 19 个内色加 1 个描边色。银蓝版替换发、耳、布、皮革色，使用同一套像素坐标、层级和动作。
- `1253376 B` 是两套部件源纹理的 RGBA8 统计，每套 626688 B，是 48×48 版本的四倍。3× 检视窗复用暖橘纹理。视口渲染目标、驱动分配与程序包体积另有各自口径。

## 本机证据

```powershell
& $godot --headless --path . --script res://prototypes/d4_cat_v2/verify_d4_cat_v2.gd
& $godot --path . res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn -- --capture
```

- Godot 4.3 无头校验退出码 0，控制台无报错。两套各 6 层、17/18 张、合计 1253376 B。待机、奔跑、急停、攻击各重放 360 tick，两套部件保持同步，部件位移均为整数，旋转为 0、比例为 1。校验覆盖模拟键盘与触摸事件处理、自动状态推进。
- 窗口渲染为 Windows NVIDIA OpenGL 3.3 Compatibility。三张 640×360 截图位于本地忽略目录 `reports/d4-cat-v2-20261210/`，分别为 `01-idle-light-outline.png`、`02-attack-dark-outline.png`、`03-idle-light-no-outline.png`。三个 3× 检视窗均保持整齐的 3×3 像素块，部分窗口运行记录出现间歇性 libpng tRNS 警告，截图可读且像素比较通过。
- 判断门槛是用户在 2× 房间里是否接受当前的眼神与护甲密度。现有运行证据来自本机窗口与注入触摸事件，手机面板的触点和移动 GPU 帧率仍待实机观察。
