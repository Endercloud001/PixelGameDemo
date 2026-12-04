# 事件与小游戏调研

> 调研日期 2026-12-04。来源标签：一手 = 开发者访谈、官方更新日志、官方 wiki；社区 wiki；二手 = 转述；未查到 = 未读到来源，不补全。
> 检索限制：fandom 域名的 WebFetch 多返回 HTTP 402；Griftlands 的 PC Gamer 正文与 Hades 官方 wiki 未读到。标「摘要」的条目取自搜索结果摘要，未读原页，按二手处理。

## 1. 同类游戏的事件类内容

### 1.1 Slay the Spire（StS）
- 放置：事件只在 ? 节点产生；? 节点开出事件、战斗、商店、宝箱，未开出的结果下次概率上升，开出后回到初值；Act 4 无 ? 节点，故无事件。社区 wiki：[Unknown Location](https://slaythespire.wiki.gg/wiki/Unknown_Location)、[Events](https://slaythespire.wiki.gg/wiki/Events)
- 概率：? 节点约占地图节点 22%；初值战斗 10%、商店 3%、宝箱 2%，余下为事件。二手（摘要，wiki 的 Odds 栏为空）：[Forgotten Arbiter](https://forgottenarbiter.github.io/Correlated-Randomness)
- 分类：Act Events 绑定章节且每局至多一次；Shrines 每章一次；One-Time Events 每局一次。每个事件有章节、楼层、金币、HP、遗物数等准入条件。社区 wiki：[Events](https://slaythespire.wiki.gg/wiki/Events)
- 内容：Act 1 的 12 个事件几乎全是取舍或赌博，例如 Big Fish（最大 HP、治疗、带诅咒的遗物三选一）、Scrap Ooze（花 HP 赌遗物）、The Cleric（花金币治疗或删牌）、Living Wall（删、变、升级一张牌）。社区 wiki：[Events List](https://slaythespire.wiki.gg/wiki/Events_List)
- 开局：Neow 给四类选项（卡牌类、简单奖励、代价换强奖励、Boss Swap 大赌博）。社区 wiki：[Neow](https://slaythespire.wiki.gg/wiki/Neow)
- 节奏：事件是战斗之间的低频决策点，读选项、点一次即结束。每局事件数量未查到。
- 开发者：Giovannetti 称核心设计是风险与回报。二手（摘要，播客笔记）：[Think Like A Game Designer](https://justingarydesign.substack.com/p/anthony-giovannetti-crafting-slay)。针对事件设计的专访未查到。

### 1.2 Hades
- 房间间选择：每扇门上显示下一间的奖励；蓝月桂叶为持久资源（Darkness、Chthonic Key、Gemstone），金月桂叶为本局资源（Boon、Pom of Power、Daedalus Hammer 等）；骷髅门更难但奖励加倍；Fated Authority 只能在同奖励池内重抽，NPC、商店、Boss 不可重抽。社区 wiki（摘要）：[Chambers and Encounters](https://hades.fandom.com/wiki/Chambers_and_Encounters)
- NPC 互动：Sisyphus（Tartarus）、Eurydice（Asphodel）、Patroclus（Elysium）每区域一次，三选一类奖励；Nectar 推进关系；Chaos Gate 随机出现，进入扣 HP，换风险型赠礼。各来源对奖励细节有出入。社区 wiki（摘要）：[Sisyphus](https://hades.wiki.fextralife.com/Sisyphus)、[Chaos](https://hades.wiki.fextralife.com/Chaos)
- 叙事：Kasavin 称除少数时刻外「我们不知道事件会以什么顺序发生」，目标是让玩家感到「游戏在关注你」（原话为英文，见来源）。二手（转述 Rock Paper Shotgun 访谈，2020-02-13）：[Game Developer](https://www.gamedeveloper.com/design/how-supergiant-weaves-narrative-rewards-into-i-hades-i-cycle-of-perpetual-death)
- 节奏：奖励选择每间房都发生；商店每个区域两次（摘要）；NPC 与事件的整体密度未查到。

### 1.3 Inscryption（Act 1）
- 地图节点分三类：获牌（随机牌、按费用或种族选牌、Trapper、Trader）、功能（Campfire、Woodcarver、Mycologists、Backpack、Bone Lord、Sigil 转移）、战斗；同一层不同路径上可选不同节点。二手（攻略与 mod 站）：[Kaycee's Mod](https://sites.google.com/view/kaycees-mod-general-info/tips/map-nodes)、[Prima Games](https://primagames.com/gaming/inscryption-map-symbols-act-1-guide)
- Campfire：选一张牌永久 +1 攻击或 +2 生命，可重复，但可能失去该牌。二手（摘要）：同上。
- Trapper 用金牙买毛皮，Trader 用毛皮换牌，两个节点组成一条交易链。二手（摘要）：[Prima Games](https://primagames.com/gaming/inscryption-beginners-guide-card-upgrades-vendors/3)
- Mullins 称游戏以 Slay the Spire 和 Monster Train 为模板；节点设计的开发者原话未查到。二手（摘要）：[Digitally Downloaded](https://digitallydownloaded.net/?p=40796)

### 1.4 Griftlands
- 事件与任务每局程序化生成，世界布局固定；谈判是独立的卡牌对战。二手（摘要）：[Wikipedia](https://wikipedia.com/wiki/Griftlands)、[Penny Arcade 论坛](https://forums.penny-arcade.com/discussion/239587/griftlands-a-deckbuilding-game-where-you-have-battles-and-combat-negotiations)
- Forbes 称早期谈判是花资源影响随机掷骰，实测不如战斗好玩，才改为卡牌。二手（摘要）：[Uppercut Crit](https://uppercutcrit.com/?p=2431)
- 随机事件的具体设计与节奏：未查到（PC Gamer 正文未读到）。

### 1.5 Wizard of Legend
- 原作前两个 stage 保证出现 relic shop、arcana shop、mystery room、miniboss room；Cremire the Collector 收购遗物；遗物可购买、开箱、掉落或在事件中获得。社区 wiki（摘要）：[Chaos Trials](https://wizardoflegend.gamepedia.com/Chaos_trials)、[Relics](https://wizardoflegend.fandom.com/wiki/Relics)
- mystery room 的内容：未查到。续作的 Relic Altar（清波次后三选一遗物）、Shatter the Crystal（放出灵魂换最大 HP 与 Chaos Gems）属于 WoL 2，非原作。二手（摘要）：[Maxroll](https://maxroll.gg/wizard-of-legend-2/guides/events-in-wizard-of-legend-2)

### 1.6 The Binding of Isaac（特殊房间）
- 交易类：Shop（花币买）、Arcade（机器与乞丐）、Devil Room（用生命换道具）、Black Market（用生命上限买）。
- 风险奖励类：Challenge Room（拿奖励后触发三波敌人，进入有血量条件）、Curse Room（进门扣血）、Sacrifice Room（自伤赌奖励）。
- 概率奖励类：Dice Room、Treasure Room（每层保证一间）；隐藏类：Secret、Super Secret、Crawl Space。
- 规则：多数房间有进入门槛（钥匙、炸弹、血量），门槛即风险。社区 wiki：[Rooms](https://bindingofisaacrebirth.wiki.gg/wiki/Rooms)（摘要，未读原页）

### 1.7 其他参考：WarioWare
- 微游戏约 4–8 秒、单一任务、随机顺序串联；开发者称玩家最多约 5 秒理解玩法，操控说明是首要问题。一手（Iwata Asks 访谈，摘要）：[WarioWare D.I.Y.](https://www.nintendo.co.uk/Iwata-Asks/Iwata-Asks-WarioWare-D-I-Y-/Iwata-Asks-WarioWare-D-I-Y-/1-It-Started-Over-Five-Years-Ago/1-It-Started-Over-Five-Years-Ago-214996.html)、[Smooth Moves](https://iwataasks.nintendo.com/interviews/wii/warioware_smooth_moves/0/1)
- 「单键」规则的直接引语：未查到。

## 2. 事件常见模板（归纳属推断，依据第 1 节已列来源；成本与风险为相对判断，非来源结论）

| 模板 | 参考 | 实现成本 | 平衡风险 |
|---|---|---|---|
| 取舍（二选一、三选一） | StS Big Fish、Neow | 低：选项加效果列表 | 中：换算失衡会出现必选项 |
| 付费服务（治疗、删牌、升级） | StS The Cleric、Living Wall | 低 | 中：与货币回收速度耦合，易通胀 |
| 交易与商店 | Isaac Shop、WoL Cremire | 中：库存与定价表 | 中：定价表决定整局经济 |
| 概率奖励 | StS Scrap Ooze、Isaac Dice Room | 低 | 高：方差大，需保底与封顶 |
| 风险挑战（战斗换奖励） | Isaac Challenge Room、StS 蘑菇事件 | 高：需配置遭遇战 | 高：难度与奖励必须联动 |
| 叙事互动 | Hades NPC | 中：文本与触发条件 | 低：奖励小，但内容量大 |
| 解谜 | Inscryption 小屋谜题（属元进度，非地图节点） | 高 | 难量化；首版不建议 |

- 小游戏可视为「概率奖励」模板的变体：把随机结果换成技巧结果，奖励表仍是固定数据。推断。

## 3. 20–30 秒小游戏候选

- 依据：WarioWare 开发者称玩家最多约 5 秒理解玩法，微游戏单一任务（一手，见 1.7）；Android 官方要求触控目标至少 48 dp（一手：[Android Accessibility](https://developer.android.com/design/ui/mobile/guides/foundations/accessibility)）；Godot 的 InputEventScreenTouch 仅移动端可用，输入动作可由 `Input.parse_input_event()` 从代码触发，因此触控可转成与手柄同名的 action（官方文档只举了手势检测的例子，用于本项目属推断）：[Godot InputEvent](https://docs.godotengine.org/en/stable/tutorials/inputs/inputevent.html)
- 通用封顶做法（推断）：把得分映射成 0–3 档，每档对应数据表里的固定奖励，满档即上限；失败档也有保底，避免挫败。

| 类型 | 输入方式 | 实现复杂度 | 可程序化程度 | 封顶做法 |
|---|---|---|---|---|
| 限时点击（点亮的目标） | 触屏点按 / 手柄确认键移动光标 | 低 | 高：数量、间隔、时长为参数 | 命中数分档，目标总数固定 |
| 记忆翻牌 | 触屏点牌 / 手柄方向键加确认 | 低 | 高：牌对数、翻开时长为参数 | 按步数分档，最多 3 档 |
| 节奏打击 | 单键或点屏，对拍 | 中：需音频与计时校准，低端 Android 有延迟风险 | 高：节拍表为数据 | 判定分三级，总分换档位 |
| 简单瞄准 | 触屏拖动 / 手柄摇杆加确认 | 中 | 中：移动轨迹需配置 | 命中环数分档 |
| 反应测试 | 单次点按 / 确认键 | 最低 | 高：延迟区间为参数 | 反应时间分三档 |

- 性能：以上均可只用少量 2D 节点和一个计时器实现，开销主要在音频（节奏类）；实测数据未查到，需在目标低端机上验证。

## 4. 最小执行方案（全部数值为待调初始假设，以初始 99 货币为尺度，非来源结论）

### 4.1 首版类别与数量
- 6 类：取舍、付费服务、交易、概率奖励、叙事互动、小游戏。
- 首版共 12 个事件，其中小游戏事件 5 个；每层 2 个事件节点，每局共 6 个，12 个事件足够抽样且不重复。
- 事件抽取：每局不重复，层内两个节点取不同类别。

### 4.2 事件概念草案
- 取舍：「断桥商人」付 20 货币回复部分生命，或免费获得一个小遗物但下一场战斗敌人更强；「祭坛」献出 10% 最大生命换一次词条升级。
- 付费服务：「铁匠铺」付 30 货币升级一件装备；「药师」付 15 货币治疗，或付 25 货币移除一个负面状态。
- 交易：「流浪商贩」三件商品，价格 20–60 货币；可出售一件旧词条换 15 货币。
- 概率奖励：「骰子」付 10 货币掷一次，结果为 0 / 10 / 20 / 40 货币，期望值略低于投入（待调）；设保底，连续失败后下次最低回 10。
- 叙事互动：「迷路旅人」对话三选一，给小额货币、一条情报（下层事件预告）或一个小增益；奖励小，内容靠文本。
- 小游戏事件按 4.3 的清单，奖励档见 4.4。

### 4.3 小游戏首批清单
- 首批 3 个：反应测试、限时点击、记忆翻牌；单局 20–30 秒，含 5 秒内可读的说明。
- 二批：简单瞄准、节奏打击（需先在低端 Android 上验证音频延迟）。
- 每个小游戏只暴露参数（时长、目标数、难度档），奖励通过 0–3 档查表。

### 4.4 奖励与消耗量级（待调）
- 单个事件奖励上限折合约 40 货币，或一次小增益；每层事件总奖励不超过约 70；整局不超过约 200。
- 小游戏三档：0 档保底 5 货币，1 档 15，2 档 25，3 档 40 或一次小增益。
- 消耗类事件单次 10–30 货币；允许玩家在无货币时仍能参与免费选项。
- 上限在数据加载时统一校验，超限的条目直接报错，避免内容扩展时失控。

### 4.5 事件数据建议字段
- id、category、title_key、desc_key、floor_min、floor_max、weight、conditions[]（金币、生命、遗物数下限）、once_per_run。
- choices[]：id、label_key、cost{type,amount}、outcomes[]（type、value、weight）、requires。
- minigame：type、duration、params{}、reward_tiers[]（threshold、reward）、fail_reward。
- reward_cap_tag：用于加载时校验的封顶类别。
- 文本全部走 key，便于后续本地化与 agent 批量生成。
- 存储格式（JSON 或 Godot Resource）：Godot 官方 data_preferences 页未给出选择建议，需另行决定，未查到依据。

### 4.6 需用户拍板的问题
1. 事件奖励封顶按「绝对数值」还是「占当层预期收入的比例」？
2. 小游戏失败是否仍保底给奖励，还是只是拿不到加成？
3. 事件是否允许消耗生命，还是只消耗货币与资源？
4. 首版是否放入叙事互动类，还是先只做机制类以压低内容量？
5. 小游戏难度是否随层数提高，同时奖励封顶保持不变？
