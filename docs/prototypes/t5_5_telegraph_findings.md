# T5-5 二层冲锋预警可读性 A/B 对照 · 抛弃式原型取证

> **`merged_into_mainline=false`** — 本原型只用于回答 G1-A Q2 的设计问题，未合入 `main`。
> 原型指针：分支 `prototype/t5-5-telegraph`（分支头即交付提交，未 push）与
> `prototype/t5-5-telegraph:docs/prototypes/t5_5_telegraph_findings.md`。

## 0. 开工记录

| 项 | 值 |
|---|---|
| 任务 / 派发 | `task_7d18c02104e0` / `ctx_dcc582b780d9` |
| 实际模型 / 推理强度 | `deepseek-flash` / 运行时未导出（派发方配置，本机环境无 effort 字段） |
| 工作树 | `E:\Learning Files\Codex Project\PixelGameDemo\.orca\workspaces\PixelGameDemo\prototype-t5-5-telegraph` |
| 分支 | `prototype/t5-5-telegraph`（未 push） |
| 开工 HEAD | `90c2d5e8b4f566fe4410e8ad8bc29ffc56738e62`（= `main` = `origin/main`） |
| Godot | `4.3.stable.official.77dcf97d8` |
| 入口场景 | `res://prototypes/t5_5_telegraph/t5_5_telegraph_showcase.tscn` |
| 无头验证 | `res://prototypes/t5_5_telegraph/verify_t5_5_telegraph.gd` |
| 原型目录 | `prototypes/t5_5_telegraph/`（独立目录，未改动 `scripts/`、`scenes/` 下任何现有玩法代码） |

**必读参考缺失（需 G4 处理）**：派发正文点名的
`docs/grilling/2026-12-10-stage5-g1a-enemies-bosses-variants.md` 在基线 `90c2d5e` 上不存在，
只出现在其它 worker 的 orca checkpoint 提交里。本原型按派发正文给出的 Q2 裁定执行；
G4 收口前应把该纪要落到基线，否则 Q2 的裁定没有可追溯来源。

## 1. 要回答的问题

G1-A Q2 裁定 A：对照「地面方向标记」与「角色蓄力动作」，复用现有预警状态与锁向逻辑，
**两种方案保持冲锋数值一致**，在同样混战条件下比较，覆盖 320×180 世界视野内的首次会敌、
同屏敌弹与触屏控件遮盖，观察玩家能否在起冲前指出**哪只怪要冲、往哪边冲**。

本原型把这句话压成一个可复跑的问题：三组共用同一条冲锋（同 windup、同锁向帧、同速度、
同判定点），**只有预警表现不同**，由用户试玩后二选一。

## 2. 受控变量（A/B/X 完全一致）

- **视口与取景**：`640×360` 逻辑视口 + `viewport` 拉伸 + `integer` 整数缩放（`project.godot`）；
  相机 `Camera2D` `position=(160,90)`、`zoom=(2,2)`，与 `scenes/rooms/room_01.tscn` 的同名节点参数
  一致，取房间最左端取景 → 世界可见 `320×180`。
- **固定种子**：`SEED=20261210`。种子只驱动装饰相位：验证脚本对 `SEED` 与 `SEED+1` 各跑 240 tick，
  断言时序与逐 tick 位置完全一致（T1），即混战编排里没有玩法随机数。
- **固定混战**：屏外右侧 `(340,154)` 的冲锋精英 + `(196,154)` 追击怪 + `(250,154)` 远程怪
  （只发水平敌弹）+ `(120,150)` 固定玩家沙包（不收输入、不击退，保证三组判定一致）。
- **冲锋数值零复制**：`t5_5_encounter.gd` 直接引用 `Enemy.ELITE_WINDUP_TICKS`（30）、
  `Enemy.ELITE_CHARGE_SPEED`（200 px/s）、`Enemy.ELITE_CHARGE_MAX_TICKS`（180）、
  `Enemy.ELITE_STUN_TICKS`（45）、`Enemy.ELITE_CHARGE_COOLDOWN_TICKS`（75）、
  `Enemy.ELITE_OPENING_COOLDOWN_TICKS`（60）、`Enemy.DEFAULT_FIELD_MIN_X/MAX_X`（18/622），
  原型里不存在第二份可漂移的数字；锁向时机按 `_advance_charge_windup()`：预警期每 tick 朝向玩家，
  进入冲撞的那一 tick 才把朝向写进 `charge_dir`。
- **判定框同源**：`HitboxResolver` + `Enemy.CONTACT_BASE_BOX`（16×16 每边收 2 → **12×12**）与
  `Player.BODY_BASE_BOX`（16×28 每边收 1 → **14×26**），与 `room_combat.gd` 一样在敌人位移之后结算。
- **敌弹同源**：`PLANT_WINDUP_TICKS`（24）、`PLANT_FIRE_COOLDOWN_TICKS`（180）、
  `PLANT_PROJECTILE_SPEED`（90 px/s）、`PLANT_PROJECTILE_SIZE`（10×6）。
- **表现隔离**：A/B/X 共用同一份模拟，切方案只复位同一轮混战并换预警节点；B 的本体形变是
  纯视觉（`ColorRect` 的 `scale`/`position`），不参与判定。

## 3. A/B/X 差分表

| 维度 | A 地面方向标记 | B 角色蓄力动作 | X 失败对照 |
|---|---|---|---|
| 地面长条 | 有：暗车道 + 高对比描边 + 斜纹 + 末端箭头 | 无 | 无 |
| 进度填充 | 有：带内亮色推进 + 跟进度条（`progress` 0→1） | 无（用 4/4 tick 脉冲表示节奏） | 无 |
| 方向提示 | 车道本体 + 末端箭头（指向真实冲锋终点） | 朝向侧白色箭头（头/身侧，黑底描边） | 无 |
| 本体外观 | 不变（`scale=1`） | 沿冲锋轴拉伸 1→1.35×、垂直压缩 1→0.85×、反向后撤 0→3 px | 不变（`scale=1`） |
| 对比度 | 高：金 `(1,0.86,0.35)` + 亮红 `(1,0.30,0.10)` | 高：白热 `(1,0.98,0.86)` 轮廓 + 扩散框 | 低：`alpha` 0.08–0.20 整块闪动 |
| 可见窗口 | `[61, 91)` | `[61, 91)` | `[61, 91)` |
| 可答信息 | 谁 + 哪边 + 何时 | 谁 + 哪边 + 何时 | 只有「有东西在闪」 |

三者共用**同一预警窗口**：`windup_start_tick` 打开、`charge_start_tick` 关闭，
窗口长度恰好等于基线的 30 tick（验证脚本逐 tick 断言开关）。

## 4. 精确 tick 时序证据

| 事件 | tick | 位置 / 说明 |
|---|---|---|
| 精英生成 | 0 | `x=340`（屏外右侧，世界视野右缘为 320） |
| `windup_start_tick` | **61** | 开场冷却 60 tick 内以 30 px/s 前进 30 px → `x=310.0`，进入预警 |
| `charge_start_tick` | **91** | 预警 30 tick（61..90）后锁向 `charge_dir=-1`（向左） |
| 起冲帧位移 | 91 | 锁向当帧即位移 `200/60=3.333` → `x=306.67` |
| `first_hit_tick` | **144** | 接触框 `Rect2(124,148,12,12)` 与玩家受击框 `Rect2(113,137,14,26)` 首次严格重叠（3×12 px） |
| 预警 → 命中 | **83 tick = 1.383 s** | 30 tick 预警 + 53 tick 冲锋 |
| 撞墙 → 暴露 | 178 | 冲到 `field_min_x=18` 进入 45 tick 暴露窗口 |
| 第二次冲锋 | 预警 **299** / 起冲 **329** | 暴露 45 + 冷却 75 后在 `x≈55`（摇杆下方）再冲一次 |

**与基线同源校验**：验证脚本 T2 用真实 `scenes/actors/enemy.tscn` + `enemy.gd`（`set_kind("elite")`）
跑同一布置，逐物理 tick 观测到 `windup_start=61`、`charge_start=91`、`charge_dir=-1`、
预警位置 `x=310.0`、起冲位置 `x=306.7`，与原型模拟**逐项相同**，说明原型没有偷改数值、
无敌帧或锁向时机。

## 5. 无头验证结果

```
godot --headless --path . --import                                    # exit 0
godot --headless --path . --script res://prototypes/t5_5_telegraph/verify_t5_5_telegraph.gd
```

实际输出（Godot `4.3.stable.official.77dcf97d8`，**退出码 0**）：

```
T1 基线常量：windup 30 / charge 200px/s / 上限 180 / 撞墙 45 / 冷却 75 / 开场 60 / 场地 18..622 / 接触 12×12 / 玩家 14×26
T3 一轮 540 tick 的冲锋事件：windup [61, 299] / charge [91, 329]
T3 时序：windup_start=61 charge_start=91 charge_dir=-1 first_hit=144 windup→hit=83
T4 A 预警节点只在 [61, 91) 可见（30 tick）
T4 B 预警节点只在 [61, 91) 可见（30 tick）
T4 X 预警节点只在 [61, 91) 可见（30 tick）
T5 遮盖层几何：摇杆世界 (16,108) r26 / 跳跃键 (226,129,36,36) / 攻击键 (273,109,36,36)
T5 遮盖实测：跳跃键遮住 A 预警带 180 px²（7.7%）、冲锋途中本体峰值 92%、远程怪本体 96%；攻击键压住预警起点本体 48 px²
T2 真实 enemy.gd 探针：windup_start=61 charge_start=91 锁向=-1 预警 x=310.0 起冲 x=306.7
---- 断言 120 条，通过 120，失败 0 ----
RESULT PASS
```

覆盖的断言组（`-- --verbose` 可看全部 120 条）：

| 组 | 内容 |
|---|---|
| T1 | 基线数值与判定框尺寸；固定种子只驱动装饰（换种子时序不变） |
| T2 | 真实 `enemy.gd` 精英探针与原型时序逐项一致 |
| T3 | A/B/X 的 `windup_start_tick`/`charge_start_tick`/`charge_dir`/`first_hit_tick`/伤害点/240 tick 逐 tick 位置完全一致 |
| T4 | A/B/X 预警节点只在 `[windup_start, charge_start)` 可见；A 进度 0→0.967 且方向等于随后锁向；B 的形变只在 B 生效（A/X 的本体 `scale` 恒为 1）；X 只有 0.08–0.20 的低对比闪动 |
| T5 | 遮盖层几何等于真实布局；遮盖面积实测 |

## 6. 触屏遮盖实测

遮盖层不是另画的：几何取自 `res://scenes/ui/touch_control_layout.tres`，配色与笔画取自
`TouchControls.IDLE_COLOR / MARK_COLOR` 与 `_draw_controls()`，屏幕位置与真机逐像素一致。

| 控件 | 屏幕矩形 | 世界矩形（÷2，相机左端取景） |
|---|---|---|
| 摇杆 | 圆心 `(84,268)` 半径 `52` | 外接 `(16,108,52,52)` r26 |
| 跳跃键 | `(452,258,72,72)` | `(226,129,36,36)` |
| 攻击键 | `(546,218,72,72)` | `(273,109,36,36)` |

实测遮盖（T5 断言）：

- 跳跃键遮住 A 的预警带 **180 px²（7.7%）**；
- 冲锋途中（世界 `x≈244`，约 11 tick）跳跃键遮住精英本体 **92%**；
- 跳跃键遮住远程怪本体 **96%**（远程怪几乎完全躲在这颗按钮下）；
- 攻击键压住预警起点本体 **48 px²**（右上角）。

**结构性发现**：基线 `elite` 从屏外右侧进入后，60 tick 开场冷却内只前进 30 px，所以
**首次预警必然出现在视野右缘内约 10 px 处**，正好落在攻击键（世界 273..309）下方；
而第二次冲锋发生在 `x≈55`，落在摇杆下方。也就是说，首冲预警天然处于触屏遮盖之下——
这既是 Q2 要求覆盖的条件，也造成 A/B 的结构性差异：地面带会**向内延伸穿过整个地面**，
本体预警则被压在画面右缘与按钮底下。

## 7. 试玩与判断清单

**入口**：`res://prototypes/t5_5_telegraph/t5_5_telegraph_showcase.tscn`

| 操作 | 桌面键鼠 | 触屏 |
|---|---|---|
| 切 A / B / X | `1` / `2` / `3` | 顶栏 `A` / `B` / `X` |
| 重放固定混战 | `R` | 顶栏 `重放` |
| 模拟触屏遮盖开/关（默认开） | `T` | 顶栏 `触屏遮盖` |
| 暂停 / 单步 | `Space` 暂停；暂停时 `Space` 单步 | `暂停/继续`、`单步` |
| 继续 | `Enter` | `暂停/继续` |

HUD 常显：当前方案、当前 tick、`windup_start_tick`、`charge_start_tick`、`first_hit_tick`、
`预警→命中` tick 差与秒数、`charge_dir`（未锁时给预测值）、预警窗口长度、同屏敌弹数、触屏遮盖状态。
一轮 540 tick（9 秒）自动重放，覆盖右侧首次冲锋与左侧第二次冲锋。

**建议每位试玩者按同一顺序看两遍（开遮盖 / 关遮盖），每遍回答四问：**

1. 起冲前，你能否在 30 tick（0.5 s）内指出**是哪一只**怪要冲？（A/B/X 各记一次成败）
2. 你能否指出**往哪边冲**？关掉触屏遮盖后答案是否变化？
3. 敌弹在飞、追击怪贴身时，预警还看不看得见？（关注世界 `x≈226..262` 的跳跃键下方）
4. 首冲预警被压在画面右缘/攻击键下时，你更依赖地面带还是本体动作？

**二选一裁定（请用户填）**：`□ A 地面方向标记` / `□ B 角色蓄力动作` /
`□ 都不够，需要第三种` —— 若选第三，请注明是「地面带 + 本体轮廓组合」还是其它方向。

## 8. 已知局限

- 玩家是**固定沙包**（站桩、不击退、不受弹），只保证三组判定完全一致；不模拟真实走位与受击位移。
- 用**同构 tick 状态机**而非真实物理体推进（好处是逐 tick 可复现、三组逐字节一致；
  代价是 `move_and_slide` 的碰撞细节被简化为一维夹取）。真实物理体的一致性由 T2 探针单独对账。
- 精英与追击怪、敌弹互不碰撞（与基线一致：碰撞层只与地形/单向平台作用）。
- X 是**构造失败对照**（低对比本体闪动），不是基线现状；基线现状是 shader 预警脉冲（约 0.45/1.0 闪动）。
- 本轮只覆盖首层 `elite` 数值；二层变体的最终配置留给 G4。

## 9. 给 G4 的待写入项

1. 依据本原型与用户试玩裁定，写入二层冲锋采用的预警表现（A、B 或组合）与验收条件。
2. 写入「触屏控件下首冲预警位置」的验收条件：预警必须在按钮遮盖下仍可读出方向。
3. 把 Q2 访谈纪要补进基线 `docs/grilling/`（当前缺失，见 §0）。

## 10. 复跑与清理

```powershell
# 资源导入（首次或改场景后）
E:\Godot_4.3\Godot_v4.3-stable_win64_console.exe --headless --path . --import
# 无头确定性验证（退出码 0 = 通过）
E:\Godot_4.3\Godot_v4.3-stable_win64_console.exe --headless --path . `
  --script res://prototypes/t5_5_telegraph/verify_t5_5_telegraph.gd
```

`reports/` 下留了本机截图（`t5_5_A_first_windup76.png` 等，已被 `.gitignore` 忽略，不提交），
用于人工复核 HUD 排版与遮盖位置；`reports/` 不进提交。
