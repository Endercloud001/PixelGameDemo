# 阶段 4 武器与构筑实现调研

**建议沿用本仓库的战斗时钟、伤害入口、弹道池和存档事务，自研四武器的动作与构筑规则。** 公开代码中最接近的是一个标注 Godot 4.3 和 GL Compatibility 的扫掠弹道实现，它会在满池时丢弃射击，而 Q3 恰好把这一次射击变成下一发的强化。保留这个规则，比移植弹道框架更重要。

调研基线为 `main = origin/main = 1af1bb13da98eb96bb3aa5ff575278e1e175965e`。设计口径取 [G1 Q1–Q13](../grilling/2026-12-09-stage4-grilling.md)，弓的六条契约取[构想 §6](../plans/basic_idea.md#6-战斗与武器)。D5 取 `origin/prototype/d5-bow@17c5c6bfc2c792343fb0c67c4e18b19130c8447d` 的 `docs/prototypes/d5_bow_findings.md`，`merged_into_mainline=false`。原型的动态重选、边界回收和 `320×180` 画面属于历史证据，正式版以冻锁、实墙碰撞及 `640×360` 为准。

约束为 Godot **4.3.stable**、GDScript、`gl_compatibility`、`FollowCamera.zoom = Vector2(2, 2)`、ChillBitmap 16px 单字库、玩家同屏弹道最多 **8**、确定性种子。Android 双 ABI debug APK 原始产物 **≤55 MB**（约 565 KB 余量来自任务基线），Windows EXE **≤90 MB**，目标设备最低完整秒 **≥45 FPS**、`TOTAL PSS ≤250 MB`。本报告核查资料与代码，暂无新实现的导出、帧率或内存实测。见 [README](../../README.md)、[ADR-0001](../ADRs/0001-engine-choice.md)、[ADR-0002](../ADRs/0002-package-size-metrics.md)、[ADR-0005](../ADRs/0005-logical-resolution-and-ui-font.md)。

## 1. 四武器走同一个战斗 tick（4A）

| 现有落点 | 建议职责与容易漏掉的入口 |
| --- | --- |
| [`Player`](../../scripts/actors/player.gd)、[`LongswordSlash`](../../scripts/combat/longsword_slash.gd) | Player 继续持有移动、跳跃、受击、临时补给及输入缓冲。抽出武器动作状态，每把武器只解释攻击输入、移动限制和攻击意图，保留长剑前摇/有效帧/后摇、转向窗和调试参数。动作意图至少能描述本次攻击编号、形状、朝向与命中组。沿用原有 Player 查询入口做长剑回归。 |
| [`CombatSimulation`](../../scripts/combat/combat_simulation.gd)、[`RoomCombat`](../../scripts/combat/room_combat.gd) | 沿用顿帧门，以物理 tick 推进。行动／移动后，以固定顺序推进玩家攻击与场地效果，结算命中事件，再结算敌方接触与弹道，保留「本 tick 被斩死就无法碰伤玩家」。`RoomCombat` 当前没有敌人就提前返回，弹道寿命、墙碰撞、清弹和区域到期仍须推进。现有 `EnemyProjectile` 自行 tick，需要显式排序或改用房间调度，避免完美清弹和弹道打中玩家由场景节点顺序决定。 |
| [`BattleRoom`](../../scripts/rooms/room.gd)、[`ObjectPool`](../../scripts/combat/object_pool.gd)、[`EnemyProjectile`](../../scripts/combat/enemy_projectile.gd) | 房间持有独立的玩家弹道池、敌弹池、灼烧区池与短效绘制缓冲。玩家池采用 `REJECT`，预热 8 个且禁止增长。保留敌弹的轻量对象和受击框，给它增加每 tick 计算的速度倍率。回收时清掉弹道的计时、已命中集合、反弹/穿透次数和临时倍率，避免对象复用带回上一发的减速。 |
| [`ActionState`](../../scripts/input/action_state.gd)、[`DeviceInputSource`](../../scripts/input/device_input_source.gd)、[`TouchSettings`](../../scripts/input/touch_settings.gd) | 补充 `attack_held`，明确按下、松开和取消。当前触屏能在两次物理采样之间保存一次点按，这种输入可同 tick 依次触发按下和释放。菜单打开、焦点丢失、切房、死亡或触点取消只清动作，不能当成完美松手。`[controls].aim_mode` 白名单 `cone_60` / `omni`，缺失或坏值回 `cone_60`，沿用 `preferences_changed`，同时接桌面鼠标/键盘和 `handle_touch()` 的按钮列表。 |

| 武器 | 动作模型与验证点 |
| --- | --- |
| 长剑 | 以现有 `LongswordSlash` 为首个实现，命中目标集合每挥一次重置。先固定旧长剑的前后摇、每挥同目标仅伤一次、调试参数和暴击/补给结算，之后接其他武器。 |
| 双刃 | 一次按下启动「第一斩 → 间隙 → 第二斩 → 收招」。两段各有攻击编号和轻顿帧，第二段可再次命中第一段的目标。建议以 **实际跳起** 清除待执行的第二斩，让缓冲里的跳键只有在跳跃被接受时才取消；第一斩落空也会接第二段，同 tick 接受跳跃时优先取消。按住无自动循环，保持单按二连。 |
| 弓 | 空闲预览锁线，按下冻锁目标身份，目标移动时更新准星位置。目标死亡或离场才重新索敌。按住用目标动作 tick 计蓄力，窗口取明示的半开区间，首次跨入发一次金闪与提示音。松手发轻射/蓄力/完美，过载强放一次并去掉完美穿透，随后等待松手再接下一次按下。D5 的 58 tick、`0.72–0.88`、额外 30 tick 仅作起点。 |
| 法杖 | 基础点按一球，按住匀速发后续球。建议按下可立即发基础球、首个间隔到点且仍按住才续射，松手不补发。带短按结算或接管长按的契约需一个可测的点按／长按分界，允许先暂存动作或把首发的伤害回执留给后续分类，确保首发只算一次。基础法杖没有机制条。 |

**瞄准**可在房间的目标清单上单次遍历，候选以 `Enemy.is_targetable()`、有效受击框、射程和房间状态过滤，距离用平方，平距按稳定刷怪序号决胜。默认扇区以朝向向量点积 `>= cos(60°)` 判入，`omni` 跳过角度检查，无候选沿当前朝向水平发射。弓持弓中保存目标标识，法杖每发或每个射线采样更新方向。墙后可见性留给 G1，若采用遮挡过滤才做实墙射线，避免每 tick 为所有敌人发一次查询。锁线终点、发射方向及同一帧的瞄准结果共用同一份快照。 [Godot 4.3 Vector2](https://docs.godotengine.org/en/4.3/classes/class_vector2.html)

**地形**在房间层给实墙/地面与可穿透平台不同的碰撞层或 RID 过滤；检查所有正式房间生成入口，并保留玩家和敌人原有平台 mask。`room_01.tscn` 的 `Platform` 是普通 `StaticBody2D`，源码未设 `one_way_collision`，所以仅改投射物的运动方向无法实现 Q2。物理 tick 内从旧位置向本 tick 终点做 `intersect_ray`，用专属实心 mask；敌人仍沿现有 `get_hurt_box()` 做扫掠线段对 AABB，按最早交点裁决，避免穿透薄墙或高速跨过敌人。粗弹如大雪球若要求边缘碰撞，对矩形作 Minkowski 扩张或使用形状扫掠。反弹用 `velocity.bounce(normal)`，以剩余行程继续推进，加小偏移离开墙面并限制同 tick 碰撞预算和弹道总寿命，墙角零进度时结束；普通弹触墙销毁。回收边界与相机可见性分开：建议全房间仍在飞行的玩家弹都占槽，镜头移开无法腾出槽。 [Godot 4.3 射线查询](https://docs.godotengine.org/en/4.3/tutorials/physics/ray-casting.html)、[查询参数](https://docs.godotengine.org/en/4.3/classes/class_physicsrayqueryparameters2d.html)、[Vector2.bounce](https://docs.godotengine.org/en/4.3/classes/class_vector2.html#class-vector2-method-bounce)

**提示音**在显示端懒生成并缓存一个 `AudioStreamWAV`，设 `format = AudioStreamWAV.FORMAT_16_BITS`、`mix_rate = 22050`、`stereo = false`、`loop_mode = LOOP_DISABLED`。以 80 ms 为例，`PackedByteArray.resize(3528)`，每个采样将有首尾淡入淡出的正弦或三角波量化到有符号 16 位，再用 `encode_s16(i * 2, sample)` 写入，最后整个数组赋给 `data`。内存样本是 3528 字节，磁盘音频素材是 **0 字节**，生成代码仍随 APK 导出。只在首次进入完美窗派发事件并由 `AudioStreamPlayer` 播放；无头 runner 注入空表现端，通用场景也可用 `DisplayServer.get_name() == "headless"` 跳过生成与播放，静音时尊重 bus，金条和弓身闪光仍按游戏 tick 生效。`--headless` 使用 Dummy 音频驱动；测试记录窗口事件次数，音色和音量另在设备实听。 [Godot 4.3 AudioStreamWAV](https://docs.godotengine.org/en/4.3/classes/class_audiostreamwav.html)、[PackedByteArray](https://docs.godotengine.org/en/4.3/classes/class_packedbytearray.html)、[4.3-stable WAV 混音源码](https://github.com/godotengine/godot/blob/4.3-stable/scene/resources/audio_stream_wav.cpp#L418-L430)、[无头入口源码](https://github.com/godotengine/godot/blob/4.3-stable/main/main.cpp#L1308-L1316)、[DisplayServer](https://docs.godotengine.org/en/4.3/classes/class_displayserver.html)

本机用临时空项目探测 PCM 路径，`Godot 4.3.stable.official.77dcf97d8` 无头返回 `display=headless pcm_bytes=3528 seconds=0.08`、退出码 `0`，同时验证首个采样 `0x1234` 编码为 `34 12`。此探测没有播放音频，也没有实例化正式游戏场景。

## 2. 契约共用的命中、状态和绘制路径（4A / 4C）

- **统一伤害事件**。`RoomCombat` 当前的成功事件只携带请求伤害，暴击乘区也在这里单算。建议保留视觉信号，并给玩法回调提供 `attack_id`、来源、实际生命损失、致死与触发标签。实际损失用目标扣血结果，避免 1 HP 敌人吸出一整发的伤害。阶段 4 要区分发射、成功命中、杀敌、周期伤害和自损。一次性补给的消耗时机、同次多目标等额伤害、DoT 是否可暴击、是否触发杀敌衍生机制都要显式处理，避免按渲染信号连环触发。
- **屏障**在 `Player.take_damage()` 接受受击后结算。建议先套用适用的增减伤和现有无敌校验，再优先扣屏障，剩余量进入生命、背水与战败判定。完全吸收仍返回一次有效受击并保留正常接触冷却，屏障差额不触发背水或冒充生命变化。保留独立屏障信号。屏障战内无设计上限，胜败、弃战、离场和战斗初始化均清零，避免 Boss 后进重选仍带盾。冰雹自损应走显式自损路径，明确是否吃减伤、无敌、背水及能否致死。
- **状态**用小型按来源记录的状态表（强度、到期 tick、来源），以 `max` 得到当前同类减速，强效果过期后弱效果自动恢复。冰之长枪用无到期标记并随敌人生存期消失，石化以独立硬控制遮住速度层，结束后恢复剩余减速，状态时间按实际战斗 tick 推进。敌人的 `move_speed`、强制位移、重力和 AI 决策是不同通道，石化是否同时停攻击、招式和 Boss 阶段可独立裁决。两个相邻 tick 的扇区减速都从弹道基础速度计算，离开扇区立即恢复。
- **弹道溢出**。同 tick 在一个入口分配所有玩家弹。设请求 `N`、余位 `S = 8 - active_count`、发射 `E = min(N, S)`；`E > 0` 时可用候选公式 `base × (1 + k × (N - E) / E)` 分配被吞弹数的收益，并把已有强化、普通修饰及本次溢出在同一个倍率口径钳到约 `2×`。已有满池强化只在下一次实际成功发射消费，建议加到一根主弹；`S = 0` 时记布尔或一层增益，连续数次满池也只留一层。`k`、何谓基础伤害、暴击/多段/穿透是否计入上限由 G4 明文定义。测 `8→8→7`、同 tick 多个来源、回收后再次发射和取消射击，保证既无第 9 根，也无提前扣强化。
- **绘制**。由房间 `Node2D._draw()` 复用少量绘制数据，锁线用短段，锁链按命中位置快照构造短折线，种子由攻击编号导出且不消费结算 RNG。射线核心和粗束边缘用少量同材质几何，扇形用固定数目顶点，区域用低透明度矩形/多边形。用像素取整和世界/屏幕空间的明确换算：世界 1 px 在 2× 相机下覆盖约 2 个逻辑像素。`queue_redraw()` 只在几何或可见状态变化时触发；同节点/同材质仍可能拆批，4.3 GLES3 有按裁剪和材质断批的路径。优先量绘制调用、透明叠画和增量 CPU，再决定是否合并更多几何。 [Godot 4.3 自定义绘制](https://docs.godotengine.org/en/4.3/tutorials/2d/custom_drawing_in_2d.html)、[CanvasItem](https://docs.godotengine.org/en/4.3/classes/class_canvasitem.html)、[4.3-stable GLES3 合批源码](https://github.com/godotengine/godot/blob/4.3-stable/drivers/gles3/rasterizer_canvas_gles3.cpp#L593-L640)

### 法杖十条（Q1 / Q9）

| 契约 | 轻量实现与交互边界 |
| --- | --- |
| 渐快急板 | 按持续战斗 tick 递减射击间隔，配置最短间隔。独立 `overheat` 条累积，满时设置禁射截止 tick，松手后线性衰减。订出与持续射线共存时「加速与过热是否接管射线」；建议过热暂停当前普通长按输出，射线伤害采样频率独立于动画。 |
| 扫荡射线 | 持续细直线，起点到实墙裁剪点做有限宽度的线段命中判定，命中按固定节拍结算 DPS，条带和命中共用端点。施放中阻塞新跳跃（含着地时缓冲消费），已在空中仍保有正常重力。现有运动参数留在 `Player`，禁止跳跃由长按状态给出。 |
| 超能光束 | 普通长按实际伤害进 `charge`；满后锁存就绪，**下一次**长按消费并触发一发粗光束，单目标每次脉冲至多命中一次，保持实墙裁剪。建议伤害产生的充能排除光束自身，避免打满一排立刻再充满。全过程长按移速和跳高各 -25%；固定重力下满跳高度对应的起跳速度比例是 `sqrt(0.75)`，离散物理、短跳和固定跳高分别验收。 |
| 电动力学 | 第一个目标取自动瞄准，后续以最后一个命中位置搜半径以内最近、尚未登记的可打目标，平距仍用刷怪序号；建议含首目标共最多 3 个。每段使用同一份名义伤害，登记 1 s 的 -50% 移速效果，位置快照画 1–3 段像素折线。攻击间隔 ×1.5。链条墙体遮挡口径与自动瞄准一起裁决。 |
| 沸血燎原 | 敌人死亡快照生成 3 s 的地面区域；房间池存位置、范围和到期 tick，按 AABB 做覆盖，用固定节拍结算 DoT，区域内 -50% 移速。建议同敌区域重叠时只采最高 DoT，并把死亡生成放入下一 tick 队列以避免同帧递归。池满语义会改玩法，初期按压测并发峰值设置预算，折衷项是同地合并或回收最旧，须各自可观测。受击 +1 进入统一扣盾/扣血次序。 |
| 延异视阈 | `charge` 槽互斥。玩家朝向 `±30°` 且距离平方在半径内，用同一几何生成扇形轮廓、给敌弹速度 ×0.5、完美松手回收圈内敌弹。清弹时取活跃快照/缓冲回收，和敌弹碰撞的顺序固定。扇形用当前面对而非弓的冻锁目标，建议释放时以当前扇形裁决。 |
| 统统石化 | 长按实际伤害积累 `charge`，就绪只在下一次长按消费。对近身圆内存活敌登记 6 s 禁移动，恢复后继续结算原有永久/短时减速。自身受减速的时长 ×1.5 在登记时换算，避免影响所有己方状态。 |
| 寒流 | 只从已分类为短按的有效伤害回执换算屏障，初发暂定时要保留相应 `attack_id`。-8% 移速走稳定倍率通道，盾条独立显示。 |
| 冰之长枪 | 短按实际伤害充能，就绪后下一次短按开启 5 s 窗口，建议触发按本身即变成大雪球；共享 8 槽与扫掠、记录单弹对目标的命中。永久 -25% 到敌人离场，遇到 -50% 时仅 -50% 生效。需明确窗口内后续长按是否保持雪球，建议短按专属，长按保留普通配置。 |
| 冰雹风暴 | 长按攻击判定时有屏障则伤害 +25%，仍走统一上限。杀敌时无盾扣 1 HP，建议用致死事件发生前的屏障状态判定，然后派发伤害回执和衍生收益，避免先领奖再把惩罚擦掉；延迟法球/射线离手后的「长按期间」建议按攻击意图标签区分。 |

这十条无需十个逐帧节点。一个明确的输入分类和动作优先级可以组合「过热条 + 持续射线 + 充能条」。候选顺序为已就绪的一次性替代动作先消费本次按住，持续形态使用普通长按，状态修饰统一叠加。电动力学、射线、清弹扇形和法球多个效果争同一次长按时，该顺序决定玩家能否看见每条契约的收益，列为 G1 追问。

### 弓六条（构想 §6 / Q12）

| 契约 | 轻量实现与交互边界 |
| --- | --- |
| 快速射击 | 四根有效箭后的额外箭走同一个发射批次和 8 槽分配链，满位不循环给额外箭再计数。负面禁止蓄力，启用时走短射动作，同时隐藏不可达的完美窗。哪些箭计数（例如多发的每根实弹）须固定；建议只计实际发出的主箭，赠箭不得自计。 |
| 散雨射击 | 完美松手生成 3 个请求方向，共用冻锁快照与扇形散射角。只有一槽时生成 1 根浓缩箭，完美穿透沿用该发的命中集合。延长轻射间隔只改轻射。 |
| 沉重射击 | 完美箭伤害拟翻倍、蓄力 +25%，持弓移速 -30%。调整蓄力推进率，提示音检测跨进窗口，避免高蓄力速度跳过窗口帧。伤害仍与完美奖励、暴击和溢出共用钳制口径。 |
| 重复射击 | 蓄力箭成功命中一个目标后，以同一初击编号排两次后续伤害，共三次且共占一个弹槽。目标先死则取消后续，不把记录挂到会被复用的箭节点上。轻射伤害减半；总伤、吸血和充能的触发预算须按规则核定。 |
| 天空射击 | 发射物理 tick 快照 `is_grounded()`，空中 ×2、地面 ×0.75。箭在空中飞、玩家落地时仍用原快照，避免根据命中瞬间反复改倍率。 |
| 绽放射击 | 完美箭按实际生命损失等量回血，钳至玩家最大生命，正常移速 -7%。按攻击编号记录可吸血回执，保留穿透目标的真实伤害，避免过量伤害、补刀或重复回调刷治疗。 |

快速射击若能和三个完美型契约同时持有，会直接关闭它们的正面触发。Q9 定义的互斥按 HUD 槽，不宜把全部弓机制统一塞入 `exclusive_group = "charge"` 来遮住这处设计。建议保留可见的冲突提示，由 G1 决定是否允许用已有构筑换取无蓄力打法。反弹走 Q2 共用实现，弓六例本身未定义独立反弹契约。

## 3. 构筑转换与存档（4B）

### JSON 与加载校验

延续 ADR-0003 的 JSON 与 GDScript 加载校验。目录结构可升内容版本并保留 `id`、`rarity`、`mark`、`negative_mark`。当前 `ContractDraft` 只接受 `general`、`sword`，以共用的一组 `player.*` 效果驱动长剑。建议保留旧目录/旧档的 `sword` 和 `player.*` 标识，在加载边界标准化归属为 `longsword`，或用显式 ID 映射迁移。避免直接重命名后让旧档内已报价的契约变成不可校验数据。内部稀有度仍使用 `common`、`rare`、`epic`，与 UI 中文显示表统一。 [ADR-0003](../ADRs/0003-json-data-and-validation.md)、[现有目录](../../data/contracts/vertical_slice_2.json)、[DataValidator](../../scripts/data/data_validator.gd)、[ContractDraft](../../scripts/build/contract_draft.gd)

| 建议字段或结构 | 校验与使用方式 |
| --- | --- |
| `weapon_id` / 现有 `kind` | 全局通用目录与武器目录明确区分。一个字段表达归属即可。三选一、商店、事件直接授予、休息强化与折算池各自过滤/校验可用武器；旧档已保存的候选按加载时规则恢复。`ContractDraft.draw()` 假定每档至少 3 条，当前全局计数无法保证分武器后的档池，须逐武器校验，或显式约定空档权重转移并与模拟同源。 |
| 可选 `exclusive_group` | 仅给实际占用同机制槽的条目，例如 `charge`、`overheat`。`mechanic_id` 白名单决定允许的组、参数与效果，避免拼写错误给同一能力多造槽。扫荡射线、屏障共用的视觉可独立投影，HUD 按正在启用的机制显示。三选一、商店、折算继续抽中同槽契约，预览显示「将替换 XXX」，确认时用同一应用函数移除旧来源的正负印记再写新来源；休息强化自身档位时保留同一机制及当前净化状态。 |
| `mechanic_id`、`params`、可选 `enhanced` | 六组基础印记继续各有三档，特色机制单一目录条目与固定展示稀有度，`enhanced` 只覆写已声明且可强化的关键参数。对数据做类型、有限值、区间、时长和引用校验；行为留在 GDScript。持有态存档记录当前强化档位及当前净化结果，机制计时只在房间活跃。建议定义换武器用的档位价值或稀有度等价值，避免休息一律被当成未强化，或机械升为不存在的稀有度。 |
| 共享对位表与特色映射 | 按「伤害、攻速/前摇、后摇/冷却、范围/射程、暴击、攻击移速」六组，用四武器 ID 与档位显式列正、负印记目标。特色机制仅在显式边上转换；可空项表示盈余。校验目标存在、归属和极性正确、强度档可比较、同槽冲突与 A→B→A 映射；可配对的负面保持其现有效果，已净化的负面保持缺失。 |

当前 `RunBuild.merge()` 比较同 ID 的 `abs(amount)`，同幅留先出现的；`RunState` 持有的正负列表保留来源和重复记录，`selected_marks` 又保留旧视图。建议先用当前有效持有项规范化转换输入，避免一份弱印记在同 ID 合并时失效，却在换武器时重复计价。机制档没有可比较 `amount` 时按固定档序或明示强度比较规则。换武器、互斥替换及净化都要按实际领取来源操作。现在 `_append_contract_mark()` 保存 `source_contract_id`，休息强化会把正面来源改成更高档条目，负面可以仍指向旧来源；因此要把稳定领取关联与当前目录 ID/强化档拆开，旧档也不能通过当前目录把已经删掉的负面补回。 [RunBuild](../../scripts/build/run_build.gd)、[RunState](../../scripts/run/run_state.gd)、[ShopInventory](../../scripts/run/shop_inventory.gd)

### 单屏事务与防套利

1. **编制预览**。输入为当前 `RunState` 快照与目标 `weapon_id`。继续当前武器直接走原 `commit_weapon_reselect()` 的阶段门，跳过转换/折算。换武器时保留通用，按映射转换当前有效专属印记，去重后给不匹配的有效正面盈余计点；没有落选的负面退款，也没有被同 ID 覆盖项补偿。若多个对位机制落同一目标槽，建议预先校验禁止歧义边或明确稳定选强规则，预览显示被移除项。
2. **点数单次会话**。折算以当前档位、`0.8` 初值及楼层封顶计算；推荐整数最小单位、合计后一次取整且不向上取整，价格独立于商店钱、折扣、刷新和怜悯。`run_seed + floor_index + target_weapon + domain` 派生种子给 4–6 条合法候选，以稳定 ID 顺序确定池，切回同目标不刷新。若池不足 4 条，应在加载/开局前检出或在 G4 明确回退。取消、改选目标只撤销草稿，未花点数确认时销毁。保留高价但买不起的候选为禁用状态，避免随机只抽高价却显示可选购。
3. **在 `WeaponReselectView` 原屏完成**。现有 `show_reselect()` / `submit_continue()` / `unlock()` 提供单次提交门。扩成「选目标 → 预览 → 同屏选购 → 确认」，点数为 0 则跳过选购区，多选随着余额和槽位更新；相同槽的两件不能顺序购买来低价冲销旧件。用 `[target_weapon, candidate_ids]` 提交，`RunState` 重新验证楼层待选标记、候选、点数与替换效果，应用完整草稿、锁输入并写检查点。下一次加载只会恢复提交前的同候选界面，或提交后的下一层路线状态。发生 I/O 失败时沿用控制器的检查点重试，不能再次转换或重新发点。 [WeaponReselectView](../../scripts/ui/weapon_reselect_view.gd)、[RunController](../../scripts/run/run_controller.gd)、[既有折算调研](weapon_swap_build_carryover.md)

### `run_slot_*.json` v1 → v2

- `SaveSlotView` 在现有种子弹窗下加四种武器单选，默认 `longsword`；只有新开局将选择传给 `RunState`，旧档续跑取存档。`RunState.snapshot()`、`from_snapshot()`、同种子重开入口与房间初始化都要接入，重开时默认/沿用的 UI 语义由开局选择提供。武器 ID 为稳定白名单，例如 `longsword`、`dual_blades`、`bow`、`staff`。
- 把 `RUN_SLOT_SCHEMA_VERSION = 2` 放在 `RunSaveCodec`，用 `SaveSchema.new(2, {1: migrator}, validator)`，保留 `META_SAVE` 目标版本为 v1。`SaveSchema.validate_envelope()` 在迁移前会用旧版 payload 校验，故 `_accept_payload(payload, version, slot)` 必须识别 v1 与 v2 两种形状；迁移复制 `payload.run_state` 并补 `weapon_id = "longsword"`，v2 校验归属及相关机制持有数据。若最终引入的持有态字段需要迁移，同一步只从旧档中已有且可判定的信息转换。 `RunSaveCodec.encode()`、`decode()` 的版本引用与 `store()` 一并更新，核对直接解码调用者和 `SettlementCoordinator` 的终局收据处理。
- `SaveStore._decode()` 已对主档/备份走版本链；复用原有 `archive_kind`、`revision`、`.tmp/.bak` 验证和较新版本锁定，建议只在下次正常检查点写入 v2。原路由、`run_id`、终局收据、已发奖/已花钱标记及待选契约无需改变语义。测试 v1 主档、损坏主档+v1 备份、v1 商店/奖励/重选中间态、v1 终局收据、v2 非法武器、未来版本不得覆盖、局外 v1 仍可入账。 [ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md)、[SaveSchema](../../scripts/persistence/save_schema.gd)、[RunSaveCodec](../../scripts/persistence/run_save_codec.gd)、[SaveStore](../../scripts/persistence/save_store.gd)

## 4. 无头蒙特卡洛（4C）

**推荐用 Godot 4.3 的纯 GDScript runner 做验收。** `SceneTree` 作为 CLI 入口，仅批量推进轻量战斗模型，复用 `RouteGenerator`、`ContractDraft`、`RunBuild`、`RunState` 中可纯调用的规则及同一套转换和伤害计算。命中率、有效输出窗口、完美释放率、过载率、贴身损失、屏障和 Boss 阶段使用可追踪的输入参数或战斗代理。以小批房间 headless 场景测试校准代理，安卓性能另取真机证据。可用入口形态为 `godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=500`（路径为拟议）。一进程顺序跑多组或按种子分片，批尾 `quit(exit_code)`。 [Godot 4.3 CLI](https://docs.godotengine.org/en/4.3/tutorials/editor/command_line_tutorial.html)

| 实现 | 适用范围与成本 |
| --- | --- |
| GDScript 纯逻辑 | 直接复用规则、档位与 Godot RNG，阶段/伤害用整数 tick，跳到下一事件时刻，避免每局建场景、渲染和逐 tick 各自轮询。输入与目录只加载/校验一次；可用无状态策略函数、轻量记录和分片进程加速。纯模型仍要串回少量真实房间，检查薄墙、锁线、延迟命中与顿帧等代理无法捕捉的行为。 |
| Python 同源读取 `data/` | 适合图表、统计、结果核验和大规模扫描；单独重写 GPU/碰撞、槽位替换、暴击、整数取整及 GDScript RNG 会引入第二份规则。若想探索参数，可由 GDScript 导出固定随机样本及每组记录，Python 读数据和事件表做聚合，验收用游戏端规则。 |

**矩阵与复现**。`4 × 3 × 2 × 2 = 48` 个单元，每单元至少 500 个种子，最低 **24,000 局**，即 12,000 对同种子换/不换轨迹。三策略沿用既有折算调研的随机、贪心、按构筑标签评分；对每个换武器单元先固定选择政策（建议均衡覆盖另外三把并分目的武器报告，另做逐方向扩样，避免总均值掩盖某条转移）。第 1/2 层 Boss 后分别分叉，以同一前缀快照和同一后续遭遇比较。记录未到达分叉的样本/成活率，要保证每单元有效分叉不少于 500 时使用固定前缀集合或按确定性规则补样，不能只清理换武器后败退的结果。独立随机流用于路线、奖励、商店、换购报价、策略、命中/暴击，避免开一个选购面板导致后继掉落也变化。保存 Godot 版本、基线 SHA、数据哈希、策略参数、种子、目的武器及失败回放的事件摘要。RNG 算法按引擎实现版本限定；不要承诺跨版本或跨机器物理浮点的逐位一致。 [Godot 4.3 RandomNumberGenerator](https://docs.godotengine.org/en/4.3/classes/class_randomnumbergenerator.html)

| G1 硬断言 | 推荐测法 |
| --- | --- |
| 换／不换战力或有效 DPS 比值 `0.90–1.10` | 先固定统一时间窗、有效伤害（扣掉过量伤害）与两条轨迹的相同投入。建议有效 DPS 为主断言，报告两组均值比与配对区间，同时展示存活、护盾吸收、治疗和高分位增强；分母为零和死亡样本显式计入失败或单列，禁止把死亡样本当作缺测删除。 |
| 同层同投入的四武器 Boss 击杀落入同一目标区间 | G4 确定每层的秒数区间、聚合量及失败率口径。建议每层报中位/P90、未击杀率、样本数，用相同生命、投入档及 Boss 阶段暴露时间。对发射冷却、顿帧、位移造成的输出间隙加时间成本，给 DPS 相近却会在第二段之前空挥的双刃留出差异。 |
| 第 1 层 A→B、第 2 层 B→A 不套利且换武器界面 ≤1 | 12 个有向武器对分别与同种子的 A→A→A 和两条单次换武器政策配对，比较期望强度是否超过基线/单换上限；另做极端定价、相同 ID、同槽覆盖、强化后换回、净化后换回、候选反复切换、按钮重入、恢复存档重试的对抗轨迹。纯模拟断言每个 Boss 至多一次提交/界面状态；实际界面数量另走 `RunController` 的 UI/流程测试，捕捉模型可能漏掉的第二次弹窗。 |

**时耗估算**。先对固定机器跑 500 或 1,000 局，分别报加载、毫秒/局、内存和最慢单元，再用 `24,000 × 毫秒/局 / 1000` 投影基础矩阵；例如 2 ms/局约 48 秒、10 ms/局约 4 分钟，均为计算值。对抗矩阵另报。快速 CI 可跑固定小样本冒烟，完整版单独运行并按种子范围分片，以固定顺序归并；验收不把小样本替换为 500 局全矩阵。导出预设目前排除 `tests/`、`reports/`、`docs/`，未来 runner 放 `tests/` 可避免无意随 `all_resources` 入包。 [导出预设](../../export_presets.cfg)

## 5. GitHub 参考与许可筛查

按 `Godot projectile pool`、`Godot laser`、`Godot survivors`、`Godot gameplay effects`、`Godot roguelike headless` 等词检索，随后核对 GitHub 原仓的树、固定提交源码、`LICENSE` 和 `project.godot` 或发布者 README。表中版本来自源文件或作者声明。Godot 标记 4.x 只能证明版本线，较新版本的项目暂无本机 4.3 移植验证。

| 原仓 | 版本与许可 | 看哪一段，以及采用方式 |
| --- | --- | --- |
| [gdquest-demos/godot-design-patterns](https://github.com/gdquest-demos/godot-design-patterns) | 固定提交项目标 4.4，未验证整项目在 4.3 运行。代码 MIT，美术 CC-BY-NC-SA 4.0。 | `state_machine.gd` 将各 tick 回调交给当前状态并集中转移，借鉴单一状态推进契约。现有 `LongswordSlash` 已是纯逻辑 FSM，继续自研，示例场景、美术和通用节点树无需入包。 [状态机](https://github.com/gdquest-demos/godot-design-patterns/blob/d783a51bb7150e924754dc6078faee9aa3787f88/godot/finite_state_machine/node_version/state_machine.gd)、[项目版本](https://github.com/gdquest-demos/godot-design-patterns/blob/d783a51bb7150e924754dc6078faee9aa3787f88/godot/project.godot)、[许可](https://github.com/gdquest-demos/godot-design-patterns/blob/d783a51bb7150e924754dc6078faee9aa3787f88/LICENSE) |
| [zhtsu/DemoSurvivors](https://github.com/zhtsu/DemoSurvivors) | 4.0 / Forward Plus，MIT。GDScript 算法可借鉴，整项目没有 4.3 Compatibility 证据。 | `fireball_projectile.gd` 从现有候选清单单遍找最近，`electric_field.gd` 把区域成员与周期结算分离。弹体会追踪目标，最近循环从玩家位置计算，暂无 ±60° 与稳定平距规则。只借鉴扫描与周期模型，阶段 4 自研冻锁、房间限定、按次判定与池化。 [最近目标](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/scenes/item/ability/fireball/fireball_projectile.gd#L32-L38)、[区域伤害](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/scenes/item/ability/electric_field/electric_field.gd)、[项目版本](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/project.godot)、[许可](https://github.com/zhtsu/DemoSurvivors/blob/70db9fa0a9a8fcfc64701822091ecf928cc596d1/LICENSE) |
| [jsortizq/overload-protocol](https://github.com/jsortizq/overload-protocol) | **4.3 / GL Compatibility**，MIT。 | `ProjectileSystem` 用自由列表预热弹、单节点绘制，扫掠处理穿透和反弹，带 `_chain_from`。测试说明覆盖薄墙、穿透去重、池复位。`WeaponSpec.compose()` 将装配结果编成有效参数；本项目可借鉴合成阶段，仍沿用 `RunBuild` 的加和与上限。该项目满池直接拒绝，锁链是弹道命中后派生的效果，阶段 4 自研 Q3 额度和逐跳链。可单文件移植有隔离价值的小段，首版建议只借模式与测试场景。 [弹道](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/scripts/weapons/projectile_system.gd)、[装配](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/scripts/weapons/weapon_spec.gd)、[测试源码](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/tests/test_projectiles.gd)、[项目版本](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/project.godot)、[许可](https://github.com/jsortizq/overload-protocol/blob/37895ae674467d8831b7e4f950ab647528a08a3c/LICENSE) |
| [OctoD/godot-gameplay-systems](https://github.com/OctoD/godot-gameplay-systems) | 作者标 Godot 4.x，未查到该提交在 4.3 上测试的证据，MIT。 | `GameplayEffect` 把属性修改与施放者分开，`EffectedArea2D` 通过进入事件给目标附加效果，默认会移交子节点或复制。借鉴效果与属性的职责划分，自己用 tick 记录和区域池实现 Buff、Debuff 与屏障。README 把属性和能力指到各自项目，整套编辑器和插件引入收益小。 [GameplayEffect](https://github.com/OctoD/godot-gameplay-systems/blob/9349931cc7a5f3cb748c7f820b4073f2e31fc981/addons/godot_gameplay_systems/attributes_and_abilities/nodes/gameplay_effect.gd)、[区域代码](https://github.com/OctoD/godot-gameplay-systems/blob/9349931cc7a5f3cb748c7f820b4073f2e31fc981/addons/godot_gameplay_systems/attributes_and_abilities/nodes/effected_area2d.gd)、[版本说明](https://github.com/OctoD/godot-gameplay-systems/blob/9349931cc7a5f3cb748c7f820b4073f2e31fc981/README.md)、[许可](https://github.com/OctoD/godot-gameplay-systems/blob/9349931cc7a5f3cb748c7f820b4073f2e31fc981/LICENSE) |
| [gdquest-demos/godot_2d_and_3d_lasers](https://github.com/gdquest-demos/godot_2d_and_3d_lasers) | 4.4，代码 MIT，美术 CC-BY-NC-SA 4.0。引用的是仓库源码，发布 ZIP 没有用于本次核查。 | `laser_2d_020_with_line.gd` 用 RayCast2D 首次碰撞点裁剪 `Line2D`，用同一端点画光束。借鉴几何边界，沿光束的多敌命中、固定采样周期和粗细不同的规则自研。采用 4.3 CanvasItem 几何，省去示例资源、粒子、环境光晕和后处理。 [2D 源码](https://github.com/gdquest-demos/godot_2d_and_3d_lasers/blob/bba5987b154d519e83b9778b69509c7145c0ccb3/laser_2d/laser_steps/laser_2d_020_with_line.gd#L36-L49)、[项目版本](https://github.com/gdquest-demos/godot_2d_and_3d_lasers/blob/bba5987b154d519e83b9778b69509c7145c0ccb3/project.godot)、[许可](https://github.com/gdquest-demos/godot_2d_and_3d_lasers/blob/bba5987b154d519e83b9778b69509c7145c0ccb3/LICENSE) |
| [statico/godot-roguelike-example](https://github.com/statico/godot-roguelike-example) | 固定提交 4.6 / GL Compatibility，代码 MIT，美术另列许可。 | `Equipment` 在逻辑层检查槽位再应用装备，`StatusEffect` 分开记录类别、剩余回合和幅度。可参考准入及数据表示，现有印记按领取/净化历史对位、折算与一次性确认仍需自研。状态用战斗 tick，屏障放在扣血路径。 [装备源码](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/src/equipment.gd)、[状态源码](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/src/status_effect.gd)、[项目版本](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/project.godot)、[许可](https://github.com/statico/godot-roguelike-example/blob/5fa12fd3206df9ce42284cf7aab6b41b69b7fca6/LICENSE) |
| [sterium-ai/deepholm](https://github.com/sterium-ai/deepholm) | 4.7.2 / GL Compatibility，MIT。 | `test_world_state_determinism.gd` 直接启动 `SceneTree`，对同种子、同命令序列比较 `state_hash()` 和事件顺序。借鉴 runner 与模拟核心/表现层分离，自己构造配对样本、Boss 后分叉和统计断言，避免引入高版本工程。 [确定性测试](https://github.com/sterium-ai/deepholm/blob/5fec9a79b9291b1914ba476cc143611d42c30641/game/scripts/tests/test_world_state_determinism.gd)、[版本说明](https://github.com/sterium-ai/deepholm/blob/5fec9a79b9291b1914ba476cc143611d42c30641/README.md)、[许可](https://github.com/sterium-ai/deepholm/blob/5fec9a79b9291b1914ba476cc143611d42c30641/LICENSE) |

**排除代码引入**。MIT 候选若日后复用实际代码，保留版权与许可文本并核对拟用文件及素材来源。本项目根目录未查到项目自身的统一许可证，不能用 Godot 引擎或已入库 gdUnit4 的许可证推断游戏代码许可。GPL 或授权不明的仓库排除在可引入候选之外。

| 排除项 | 核查结果 |
| --- | --- |
| [micahkepe/43-monkeys](https://github.com/micahkepe/43-monkeys) | 4.4 / GL Compatibility；`electro_laser.gd` 有 `Area2D` 进入/离开处理，根许可为 GPL v3，排除直接引入、移植及资源复用。采用上表 MIT 射线参考。 [电光束源码](https://github.com/micahkepe/43-monkeys/blob/1b7274430582767ecac24ce4a03dd65dd97f5648/entities/bosses/TaserBoss/electro_laser.gd)、[版本](https://github.com/micahkepe/43-monkeys/blob/1b7274430582767ecac24ce4a03dd65dd97f5648/project.godot)、[许可](https://github.com/micahkepe/43-monkeys/blob/1b7274430582767ecac24ce4a03dd65dd97f5648/LICENSE) |
| [UluruMao/godot_2D_shooting_auto](https://github.com/UluruMao/godot_2D_shooting_auto) | 4.7 / Forward Plus，仓库仅查到引擎许可，未查到项目代码复用许可。`CombatAim.intercept()` 是提前量计算，池有自由栈和世代保护。排除直接引入，本项目采用冻锁目标身份的独立计算。 [瞄准](https://github.com/UluruMao/godot_2D_shooting_auto/blob/dd4e98e3be5582a1bdaf255cef27dc7629bd5b2c/scripts/ai/combat_aim.gd)、[池](https://github.com/UluruMao/godot_2D_shooting_auto/blob/dd4e98e3be5582a1bdaf255cef27dc7629bd5b2c/scripts/combat/pooled_projectile_spawner.gd)、[固定提交的目录](https://github.com/UluruMao/godot_2D_shooting_auto/tree/dd4e98e3be5582a1bdaf255cef27dc7629bd5b2c) |
| [EnriqueSampson/tower-defense-roguelike](https://github.com/EnriqueSampson/tower-defense-roguelike) | 作者要求 4.7.2 / GL Compatibility，固定提交未查到许可；`balance_harness.gd` 把 bot 策略暴露成 CLI 参数并输出 JSON，源码走整局场景。排除直接引入，CLI 与复现规则用 Godot 官方文档和有 MIT 许可的 `deepholm` 参考。 [模拟入口](https://github.com/EnriqueSampson/tower-defense-roguelike/blob/2cdda8fbf1fbe36094f3c912dee2da9185858e46/tests/balance_harness.gd)、[固定提交的目录](https://github.com/EnriqueSampson/tower-defense-roguelike/tree/2cdda8fbf1fbe36094f3c912dee2da9185858e46) |

未查到同时覆盖本项目「扣盾优先、战内无设计上限、战后清零」、四武器对位加净化继承和满 8 槽跨发强化的宽松许可 4.3 实现。这三处用本地规则可直接写成小型纯逻辑断言。仓库示例只提供机制拆分或测试入口参考。

## 6. G1 第 3 轮建议与验收风险

**建议安排一次短追问，优先拍板下面三项；精确数值可留给 G4 和模拟。** 槽位互斥已经定完，但按住攻击键时，「持有契约」并不自动决定这一轮究竟发球、发射线、积充能还是开始清弹。

| 优先级 | 是否回传 G1 | 候选默认与待拍板边界 |
| --- | --- | --- |
| P0：同一次攻击的输入归属 | **是** | 法杖同屏持有过热、扫荡射线和充能机制时，建议「已就绪的一次性长按专属动作 → 常规长按形态 → 普通常驻修饰」，明确电动力学是否接管全部基础攻击、延异视阈按住本身是否还输出，冰之长枪冰球是否只给短按。弓的快速射击若关闭完美型契约，建议选择界面直接显示具体失效项，由用户确认允许这种构筑冲突。 |
| P0：倍率/增益触发的预算 | **是** | 建议先定 `2×` 的基础值与边界，尤其是暴击、重复射击 3 段、天空/沉重/完美叠加、Q3 已满强化及穿透多目标。建议单目标同一攻击的合计伤害纳入预算，多目标覆盖分别计，绽放/寒流/充能取实际伤害，冰雹自损明确能否致死。否则 2× 单段可以因三跳伤害变成 6× 单目标输出，模拟口径也会跟着改变。 |
| P1：玩家看见的目标和控制结果 | **是，优先于数值追问** | 建议瞄准预览过滤实墙后目标，已冻锁目标临时遮挡仍维持身份，发射可撞墙；锁链每跳可用同一墙过滤，含首目标最多 3 人。石化建议初版约束移动而保留当前动作，Boss 是否免疫/缩短、墙后目标是否应继续显示锁线属于手感和可读性决策。 |

点数面值/封顶、三档价格、连射频率、判定半径、完美窗宽和 Boss 目标秒数可直接交 G4 定义可测初值；对位内容缺失、机制 ID 冲突和低档池不足属于加载校验。安卓真机应以双 ABI 同一候选 APK 对比基线，取同时打开 `overheat` 与 `charge`、满八根玩家弹、敌方弹区减速和灼烧区重叠的重负载房间，优先检查最低完整秒、PSS、draw calls、池峰值与透明过绘。用现有 `test_ui_font_coverage.gd` 校验标题、提示、稀有度和替换文案，按 `subset_ui_font.py` 的实际产物计算 **<10 KB** 的字库增量，再看整个 APK 的压缩条目差，避免把 565 KB 全消耗在第二套提示素材上。 [字体 ADR](../ADRs/0005-logical-resolution-and-ui-font.md)、[字体覆盖测试](../../tests/test_ui_font_coverage.gd)、[子集工具](../../scripts/tools/subset_ui_font.py)

G4 最小可验收样本应至少包含一条完整的「旧长剑 v1 存档 → 第 1 层 Boss 后换弓 → 净化/强化状态正确 → 单屏提交 → 退出续跑 → 第 2 层换回」轨迹。重启游戏续跑后若能重新拿到折算点，前面的 24,000 局即便全部通过，也漏掉了最短的套利路径。
