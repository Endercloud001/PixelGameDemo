# Agent Sprite Forge 美术操作手册

ASF v0.7.0 只负责离线制作和质检。按[协作指南](art_collaboration_pipeline.md)交付，画布、锚点和预算以 [art_spec.json](../../data/art_spec.json) 与 [ADR-0008](../ADRs/0008-art-pipeline-96px-and-modular-boss.md) 为准。禁用 ASF Godot 导出器。运行时保留 Godot 4.3.stable、Compatibility 和项目加载器。

从仓库根目录运行 PowerShell，Python 环境需有 Pillow 和 NumPy。下文各例按素材分别执行，先备好所列输入。中间产物只放在已忽略的 `art_work/`，每次给 ASF 新的输出目录，复跑换名。AI 图仅作参考，正式稿按[美术圣经](../art_bible.md)程序化制作和手绘精修。第三方美术补缺限 CC0，工具许可与素材来源分开登记。

```powershell
$asf = "third_party/agent-sprite-forge/skills"
$sprite = "$asf/generate2dsprite/scripts"
$motion = "$asf/video2dsprite/scripts/pixel_motion.py"
$map = "$asf/generate2dmap/scripts"
$code = "$asf/codeart2d/scripts"
```

## 1. 五步确认母版

1. **选静帧**。用 `master_still.py prompt --finish hibit` 写平涂设计要求。需要生成参考时用 `generate` 选样、`edit` 单点修正。下例假定已有生成记录且选中第 1 张。检查 `master.png` 和 `master.json`。四位主角必须空手，四武器靠手部锚点独立叠加。斩击、光晕、孢子都留给特效层。
2. **先排标尺**。对同批每个批准目录执行 `ask-redraw`，只在本地生成标尺和请求。用 `lineup` 比较脚底线、耳尖和留白，先处理 `lowered` 降高提示。宽体超限回修轮廓或用 `finish_frames.py hibit` 重整，禁止在引擎放大补偿。
3. **定标杆**。按请求的 `prompt.txt`，依次提供 `reference.png`、`design.png`，将返回的双人图保存为 `hermo_pair.png`。用 `redraw` 反读右侧人物，复核 1× 像素和描边。
4. **同批衍生**。用标杆 1× 图作 `ask-cast` 的 `--master`，新角色设计图作 `--who`。按 `request.json` 的引用顺序制作双人图，再用 `cast` 读回。普通与精英分开选标杆。
5. **整批复核**。每人追加一个 `--item`，检查 `lineup.png`、`lineup.json` 和各自的 `*-review.png`、`*-grounds.png`。浅、灰、深底和主题底都要看清轮廓。不同身高组按目标有效高复核，同高组才按标杆行差判断。母版和色板批准后才做动画，变更后重做受影响动作。

```powershell
python -B "$sprite/master_still.py" approve --run art_work/hermo_run --take 1 --output-dir art_work/hermo_design
python -B "$sprite/pixel_look.py" ask-redraw --design art_work/hermo_design --height 76 --ruler hibit --line "#1e1b2e" --output-dir art_work/hermo_ask
python -B "$sprite/pixel_look.py" lineup --master art_work/hermo_ask/master.png --item art_work/lina_ask/master.png --output-dir art_work/rulers
python -B "$sprite/pixel_look.py" redraw --request art_work/hermo_ask --image art_work/hermo_pair.png --colors 24 --ground "#587253" --output-dir art_work/hermo
python -B "$sprite/pixel_look.py" ask-cast --master art_work/hermo/master.png --who art_work/lina_design/master.png --subject "fox courier, empty hands" --output-dir art_work/lina_cast
python -B "$sprite/pixel_look.py" cast --request art_work/lina_cast --image art_work/lina_pair.png --colors 24 --ground "#587253" --output-dir art_work/lina
python -B "$sprite/pixel_look.py" lineup --master art_work/hermo/master.png --item art_work/lina/master.png --output-dir art_work/party
```

| 批次 | 标杆有效高示例 | 放行条件 |
|---|---|---|
| 0 · 四主角 | 赫默 76 px，衍生莉娜、诺希斯、露米 | 96×96，身高 68–82 px，脚底 (48, 86) |
| 1 · L1，7 普通 + 3 精英 | 蕨芽甲虫 52、鳞木巨角兽 108 px | 检查宽体虫足和触角 |
| 2 · L2A，7 + 3 | 鸡蛇兽 62、狮鹫 110 px | 白羽与抠图底色分离，可用 `--key magenta` |
| 3 · L2B，7 + 3 | 园艺滚轮球机 54、盾机 108 px | 机械左右对称，转轴不漂移 |
| 4 · L3，6 + 3，另含守望者 | 地精斥候 60、半兽人卫士 110 px | 类人守望者三人组按精英比例复核 |

普通敌人用 64×64 或 96×96，有效高 44–76 px。精英用 128×128，有效高 96–115 px。巨型 Boss 和贴墙主机跳过整个 `pixel_look.py` 流程，只做静帧与拆件。

## 2. 离线锁色与压缩

按楼层用已批准的 RGBA 样图学习 16–32 色，预留描边和预警色。以下操作不调用 AI。将同层首批样图放入 `l2a_source/`，增量样图放入 `l2a_new/`，单个动作按帧序编号放入 `walk_rgba/`。

```powershell
python -B "$sprite/palette_tool.py" build --input art_work/l2a_source --colors 24 --reserve "#1e1b2e" "#ff7b54" --output-dir art_work/p24
python -B "$sprite/palette_tool.py" lock --palette art_work/p24/palette.json --source art_work/l2a_source --output-dir art_work/locked
python -B "$sprite/palette_tool.py" build --base art_work/locked/palette.json --input art_work/l2a_new --colors 28 --output-dir art_work/p28
python -B "$sprite/palette_tool.py" apply --palette art_work/p28/palette.json --lock art_work/locked/palette-lock.json --input art_work/l2a_source --indexed --output-dir art_work/remap
python -B "$sprite/palette_tool.py" quantize-seq --input art_work/walk_rgba --palette art_work/p28/palette.json --loop-policy cycle --output-dir art_work/walk_clean
```

`--base` 保留原色序，`--lock` 限制已登记源图只用旧色，复跑比较旧图像素。连续帧用时序滞回减少闪色，单次攻击用 `oneshot`。保留 8-bit RGBA 输入，透明处 RGB 清零，Alpha 只取 0 或 255。**绝不把 `indexed/` 的索引色 PNG 反向喂给 `build_animation_clips.py`**。静态交付可用 `--indexed`，动画在桥接末步压索引色。含透明色共 ≤16 项才有机会用 4-bit，最终看文件字节。

## 3. 动画分层与桥接

- 待机优先 `breath`，上身下移 1 px 得两帧，无视频成本。
- 有机生物先用 `prepare` 生成输入，取得对应视频后执行 `frames`。走跑先看 `measure.json` 和 `legs.png` 的双步交替，再把实测 `--pick`、`--ms-list` 带给 `finish`。攻击和受击手选前摇、命中和恢复帧，核对事件。普通约 8–12 帧，精英 10–14 帧，主角保留协作指南的 27 帧与武器层。
- 刚体、球机、悬浮节点用程序化整数位移或部件切换，先试 4–8 帧。
- 巨型 Boss 禁止整图视频。192–256 px 母版拆件后由 [ModularRigController](../../scripts/art/modular_rig_controller.gd) 驱动，脚底中点为根，接触、受击、攻击框独立。巨型图集 ≤40 KB，贴墙主机 ≤48 KB。

```powershell
python -B $motion breath --sprite art_work/cockatrice.png --name idle --output-dir art_work/idle
python -B $motion prepare --sprite art_work/cockatrice.png --action walk --output-dir art_work/job
python -B $motion frames --job art_work/job --clip art_work/walk.mp4 --output-dir art_work/mapped
python -B $motion measure --frames-dir art_work/mapped --output-dir art_work/stride
```

用 `finish` 时指定 `--frames-dir art_work/mapped`、`--name walk` 和 `--output-dir art_work/walk`。保留通用 `package/animation.json` 与所引用图页。下例假设两套包均已锁色，**正式导入会写资产并更新 `data/art_spec.json`**。同一实体全部动作在一次命令中逐项列出。

```powershell
python -B scripts/tools/import_asf_clip.py --entity-id cockatrice --tier regular_enemy --cell-size 96x96 --pivot 48,86 --action idle=art_work/idle --action walk=art_work/walk --palette art_work/p28/palette.json --register-art-spec --out-dir assets/sprites/enemies/regular_enemy/cockatrice
```

桥接按源锚点对齐，检查裁切、二值 Alpha 和指定色板，按像素去重，保留动作时序。用 [SpriteMetadataLoader](../../scripts/art/sprite_metadata_loader.gd) 加载 `*_meta.json` 和 `*_sheet.png`，核对脚底、循环和每帧毫秒换算的 60 Hz tick（至少 1 tick）。禁止跳过预算检查。

## 4. 远景与视差

L1 远古林海、L2A 巴洛克宫殿、L2B 全封闭实验室、L3 跨时代古城各用两层低饱和远景。**L2B 禁止室外天空和高楼**，Boss 房换粗野重工机房。逻辑视口 640×360，顶部 HUD 40 px、地板 32 px，净空 288 px。相机 zoom 为 (1, 1)，Nearest 过滤。默认 480×270 禁止拉伸 1.333×，从平涂原稿直接烘焙 640×360，或用 320×180 的可循环块整数拼接。

```powershell
python -B "$map/hibit_plate.py" plate --input art_work/l1_flat.png --size 640x360 --colors 14 --output-dir art_work/far
python -B "$map/validate_parallax.py" --spec art_work/plan.json --coverage all --pixel-grid --strict-seams --aspects 16:9 --report art_work/parallax.json
```

两条命令之间准备透明、水平可平铺的 640×360 近景条带 `art_work/near.png` 和以下 `art_work/plan.json`。路径相对配置文件，`sky` 表示不透明覆盖层，室内用墙面。仅用 `plate.png`，借 `shade-maps.json` 降低对比度。主界面动态画框只叠加 2–4 帧局部水纹或落叶。

```json
{
  "schema": "generate2dmap.parallax_plan.v1",
  "viewport": [640, 360],
  "camera": {"x": [0, 960], "y": [0, 0], "zoom": [1, 1]},
  "layers": [
    {"id": "far", "role": "sky", "image": "far/plate.png", "alpha": "opaque", "scroll_factor": [0, 0]},
    {"id": "near", "role": "foreground", "image": "near.png", "alpha": "transparent", "scroll_factor": [0.5, 0], "repeat": [true, false]}
  ]
}
```

相机 x 用房宽减视口宽，1600 px Boss 房测到 960，1280 px 常规房改成 640 再测。项目固定 16:9，异形屏留黑边。检查报告 `passed` 和 `warnings`，半速层存在亚像素警告时逐帧将最终绘制位置取整。实机从左到右跨过重复边，检查断缝、抖动和弹幕对比度。

## 5. 平台切片、自动瓦片与碰撞

**已有平台原画**用精确裁切。示例 `art_work/strip.png` 为不透明 96×12 单向平台，配套必填的 `art_work/strip.json` 如下。坐标为左、上、右、下，右下不含。透明源图改用 `native_alpha` 并据实填写表面行和裁切框。

```json
{
  "surface_y_px": 0, "collision_depth_px": 12,
  "pieces": [
    {"id": "left_cap", "role": "left_cap", "source_box": [0, 0, 32, 12]},
    {"id": "middle", "role": "middle", "source_box": [32, 0, 64, 12]},
    {"id": "right_cap", "role": "right_cap", "source_box": [64, 0, 96, 12]}
  ]
}
```

```powershell
python -B "$map/extract_platform_strip.py" --input art_work/strip.png --spec art_work/strip.json --background-mode opaque --strict-qc --output-dir art_work/parts
```

检查 `platform-strip.json` 的表面偏差、碰撞带和各接缝，再看 `strip-preview.png`。按槽位补透明边放入 32×32 格，禁止把 12 px 平台拉高。地板另切 32 px 厚。切片检查只覆盖声明的组合。

**程序化地形**用独立材质规格。先用随附样例验证，再替换为主题材质 JSON。下例无需平台切片作为输入。

```powershell
python -B "$code/autotile_build.py" --material-spec "$asf/codeart2d/examples/dirt-path.material.json" --kind wang_corner --tile-size 32 --strict-qc --output-dir art_work/tiles
```

检查 `autotile-qa.json` 和命令摘要。合法邻接拼图与独立全局渲染逐像素比对，每套须有 `seamless_verified=true`、`pixels_compared>0`、`mismatches=0`。禁止用 `--skip-seam-proof` 交付。证明只覆盖本次生成的图集，锁色或重排后重新核对实际拼接。

**换皮前逐槽比对** [room_tileset_32_meta.json](../../assets/sprites/tiles/room_tileset_32_meta.json) 的 `tile_size`、`slots` 和厚度。L2A、L2B 及机房共用地板左中右 (0–2, 0)、平台左中右 (0–2, 1)。只换纹理，禁止直接沿用生成器的排序。切换前后比对场景碰撞矩形、单向标志与顶面，地板 32 px、平台 12 px，任一差异退回。每主题 TileSet 加两层远景共 ≤25,600 B，可先按 12 + 12 KB 分配，留 1 KB 余量。

## 6. 战斗特效双轨

**优先程序化特效**。另备本机 pixelfx 检出目录及 Node.js 18+。先查 `check` 返回的路线，再从 `list` 选实际 ID 填入 `$fxId`。缺库时走下面的固定配准路线。

```powershell
python -B "$sprite/fx_pixelfx.py" check --pixelfx ../pixelfx
python -B "$sprite/fx_pixelfx.py" list impacts --pixelfx ../pixelfx
$fxId = Read-Host "输入 list 返回的完整特效 ID"
python -B "$sprite/fx_pixelfx.py" render --pixelfx ../pixelfx --id $fxId --ramp "#1e1b2e,#ff7b54,#ffd56b,#ffffff" --snap art_work/p28/palette.json --alpha binary --output-dir art_work/hit
```

从 `frames/` 等距抽取 4–8 帧，保留命中峰值，按原总时长重分配帧时，压成索引色并入共享特效图集。保持二值 Alpha，亮底复查黑边。按 `fx.json` 和 `CREDITS.txt` 将来源、版本、版权、MIT 许可和 NOTICE 记入 [assets/CREDITS.json](../../assets/CREDITS.json)，随包保留许可声明。ASF 自身的登记不能覆盖 pixelfx，禁用画廊非 MIT 字体。

**定制造型**用 2×2 平涂表，四格同中心、同尺度，图形留在各格中央 70%。示例使用洋红底，固定配准后按四帧并集统一缩放，禁止逐帧 `fit` 造成中心跳动。

```powershell
python -B "$sprite/generate2dsprite.py" process --input art_work/spore.png --target asset --mode sheet --rows 2 --cols 2 --background-mode chroma_key --key magenta --scale-strategy registered --cell-size 512 --output-dir art_work/reg
python -B "$sprite/hibit_fx.py" pixelize --frames art_work/reg --target-px 48 --axis w --anchor center --palette art_work/p28/palette.json --output-dir art_work/spore_fx
```

## 7. 入库检查

先检查指定动作，再扫登记资产和字节。下例 `walk_rgba/` 仅含按播放顺序编号的 PNG。对规则图集检查跨格溢出时，按实际布局成对传入 `--rows`、`--cols`，不要把去重后的混合动作图集当作连续步态。

```powershell
python -B scripts/tools/check_art_quality.py --input art_work/walk_rgba --cycle walk --palette art_work/p28/palette.json --report art_work/walk_qa.json
python -B scripts/tools/check_art_quality.py
python -B scripts/tools/check_art_budget.py
```

半透明、指定色板外杂色、跨格溢出、漏登记或预算超限都须修复。步态半周期 IoU ≥0.95 时人工确认双腿交替。保留检查 ID、实测值、阈值与 WARN、ADVISORY、FAIL，质量检查的 `--strict` 将 WARN 升为阻断。普通每只 ≤18,432 B，精英 ≤28,672 B，`assets/sprites/` 下的 PNG 合计 ≤2,000,000 B。超额先复用部件、换色和去重，再按[协作指南](art_collaboration_pipeline.md)第六步完成引擎和双端回归。
