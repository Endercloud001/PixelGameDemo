# 商店与休息处设计调研

> 调研日期：2026-12-04。服务对象：每层 1 商店 + 1 休息处、每局 3 层、局内货币初始 99 且每局清零的 2D 横版像素 Roguelike。
> 来源标注：**一手**（开发者访谈、官方更新日志、官方 wiki）；**社区 wiki**；**二手**（媒体、攻略转述）；**未查到**（不凭记忆补全）。
> 本次没有取得任何一手来源：Dead Cells 官方更新日志（dead-cells.com/patchnotes/19）读取失败，只能看 GameSpot 转述；各游戏官方 wiki 均未命中。下文数值全部来自社区 wiki 或二手。
> 标注「评估」的内容是工程判断，不是来源事实。

## 1. 同类游戏的商店与休息处

### Slay the Spire
- 商品（社区 wiki）：彩色卡 5 张（2 攻击、2 技能、1 能力，其中随机 1 张半价）、无色卡 2 张（1 罕见、1 稀有，贵 20%）、药水 3 瓶、遗物 3 件（最右一格固定为商店遗物）、卡牌移除服务 1 项。来源：[Shop](https://slaythespire.wiki.gg/wiki/Shop)
- 价格（社区 wiki，同页）：彩色卡 普通 45–55 / 罕见 68–83 / 稀有 135–165；药水 48–53 / 71–79 / 95–105；遗物 143–158（商店、普通）/ 238–263 / 285–315。每档给区间，不是固定值。
- 随进度变化：该页只给出高 Ascension 难度整体加价 10%（A16），未提到随幕数变化（未查到）。
- 刷新：默认不可刷新；只有 The Courier 能让购买后补货并降价 20%，商店遗物不补货。
- 购买限制：移除服务每店限 1 次，价格 75 起、每次使用 +25，Smiling Mask 可锁定为 50；商店遗物每店只有第一件可买；Membership Card 全场 5 折，与 Courier 叠加共降 60%。
- 休息处（社区 wiki）：Rest 恢复最大生命 30%（向下取整）、Smith 升级一张牌，每个休息处只能二选一，Boss 前必有一个。遗物可增加选项：Girya 的 Lift（每次 +1 Strength，最多 3 次）、Shovel 的 Dig（随机一件非商店/Boss/事件遗物，可跳过）、Peace Pipe 的 Toke（移除一张牌）；这三个遗物一局最多出现两个。来源：[Map Locations](https://slaythespire.wiki.gg/wiki/Map_Locations)、[Girya](https://slaythespire.wiki.gg/wiki/Girya)、[Shovel](https://slaythespire.wiki.gg/wiki/Shovel)、[Peace Pipe](https://slaythespire.wiki.gg/wiki/Peace_Pipe)

### Hades
- 商店（社区 wiki）：Charon 的房间固定出售 3 件随机奖励，来源：[Chambers and Encounters](https://hades.fandom.com/wiki/Chambers_and_Encounters)。Fextralife 页面列出的商品与价格（obol）：Darkness(25) 25、Chthonic Key 50、Food(+30% Health) 50、Pom Slice 50、Gemstones(20) 75、Pom of Power 100、Centaur Heart 125、Random God Boon 125、God Boon 150、Nectar 200、Daedalus Hammer 200。来源：[Charon](https://hades.wiki.fextralife.com/Charon+(NPC))
- 随进度变化、刷新、购买限制：Fextralife 页面均未提及（未查到）。
- 临时 buff 井 Well of Charon（社区 wiki）：持续 6 个 Encounter 的伤害类 buff 约 15–40 obol；Centaur Soul 100 obol，即时 +25 最大生命；Loyalty Card 使井内价格降 20%；每个 Boss 后的楼梯间必出一口井，其余位置随机出现、彼此至少隔两个房间。来源：[Well of Charon](https://hades.fandom.com/wiki/Well_of_Charon)
- 卖出 Pool of Purging（社区 wiki）：从当前 boon 中随机抽最多 3 个供卖出，obol 数取决于稀有度与等级；Boss 后的楼梯间必有一个。来源：[Pool of Purging](https://hades.fandom.com/wiki/Pool_of_Purging)
- 休息类节点（社区 wiki）：Fountain 房间先拿房间奖励，再必须喝泉水，恢复一定比例生命（具体比例未查到）；Boss 后的楼梯间必有 Fountain。Boss 前还可选「免费房间」代替 Charon，直接拿该房间奖励。来源：[Chambers and Encounters](https://hades.fandom.com/wiki/Chambers_and_Encounters)

### Dead Cells
- 商店类型（社区 wiki）：武器、技能、食物三类；Boss 生物群系没有商店；各类商店的具体商品数量未查到，仅知解锁 Merchandise Categories 后选定类别会出 3 件随机商品。来源：[Shops](https://deadcells.wiki.gg/wiki/Shops)
- 价格（社区 wiki）：装备价格为预设值，食物价格与生物群系、难度无关（页面数值 Minor 2,000 / Major 4,000，单位与换算未核实，仅供参考）。
- 随进度变化（二手，GameSpot 转述 Update 19，一手更新日志读取失败）：旧版 gold scaling 已取消，改为装备价格随 item level 上升；金币产出增加，设计目标是让玩家能中途换装而不花光钱。来源：[GameSpot](https://www.gamespot.com/articles/dead-cells-update-of-plenty-patch-reworks-crossbow/1100-6479225/)
- 刷新（社区 wiki）：Restock 需向 The Collector 花 300 cells 解锁，每个商店最多用 5 次，每次使用商店价格 +40%。注意 GameSpot 转述的是「重掷免费但令在售物品涨价」，两处对「是否收费」的表述不一致，已按两个来源原话分别记录。来源：[Runes and upgrades](https://deadcells.fandom.com/wiki/Runes_and_upgrades)
- 防滚雪球/保值（社区 wiki）：Gold Reserves I–V 在死亡时分别保留最多 500/1000/1500/2000/2500 金币，cells 价格 5/35/100/200/400。同页来源。
- 休息处：无独立休息节点（未查到相关页面）；回复靠食物商店与 Health Flask。

### The Binding of Isaac（Rebirth/Repentance）
- 商品（社区 wiki）：红心 3 pennies；Soul Heart、Bomb、Key、电池、药丸、卡牌各 5；道具 15（Repentance 起部分主动道具 10）。数量随 Donation Machine 捐献额升级：0 捐献为 0–1 个消耗品 + 1–2 件道具，600 捐献为 4–5 个消耗品 + 1–2 件道具。来源：[Shop](https://bindingofisaacrebirth.wiki.gg/wiki/Shop)
- 刷新：Restock 道具或 Restock Machine 购买后补货；Repentance 起 Restock 下价格随购买上升，上限 99 cents。只补货以标价购买的物品，因此 Credit Card 会令 Restock 失效。
- 随进度变化：价格是固定档位，未见按层数涨价的描述（未查到）。
- 购买限制：需 Key 进入（第 1 层始终解锁）；每层同时只有一个商店；折扣价非整数时道具向下取整、消耗品向上取整。
- 休息处：无休息节点（未查到）；Devil Deal 以红心而非金币计价（二手，搜索摘要）。

### Monster Train
- 商人（社区 wiki）：每个商人同时出售 3 件商品，每个商人可刷新 1 次、花费 50 金币；所有商人共享同一个移除卡牌价格。来源：[Merchants](https://monster-train.fandom.com/wiki/Merchants)
- 三种商人（二手攻略，2020 年）：Steel/Magic 各出 2 个普通升级 20 金币 + 1 个稀有升级（约 80–100）；Trinkets 出 3 件 Artifact，每件 160–220。Steel/Magic 在 Circle 2 一个、Circle 3–7 三个、Circle 8 一个。来源：[SuperCheats](https://www.supercheats.com/monster-train-walkthrough-guide/where-to-find-merchants)
- 随进度变化（社区 wiki）：移除价 Covenant 0–15 依次 50/75/100/150/200/250，Covenant 16–25 依次 60/90/120/180/240/300，上限 250（高 Covenant 为 300）。
- 休息处：Merchants 页面未涉及（未查到）。

### 其他（仅搜索摘要，未读原文，仅供参考）
- Hades II：搜索摘要称 Charon 改用 Gold Crowns，基础价约 100（二手）。来源：[rogueranker](https://rogueranker.com/charon-hades-2/)
- Slay the Spire 2（Beta，非原版）：搜索摘要称 Ascension 6 起移除卡牌价为 100、每次 +50（二手）。来源：[PC Gamer](https://www.pcgamer.com/games/card-games/slay-the-spire-2-adds-end-of-run-badges-to-let-you-know-what-was-unique-about-each-adventure-in-latest-beta-patch/)

## 2. 控制滚雪球与重复获取收益的常见做法

下表「实现成本」列为工程评估，不是来源事实；「来源」列沿用上文标注。

| 做法 | 例子与来源 | 实现成本（评估） |
|---|---|---|
| 服务类价格递增 | Slay the Spire 移除 75 起、每次 +25（[Shop](https://slaythespire.wiki.gg/wiki/Shop)，社区 wiki）；Monster Train 移除 50 起、所有商人共享计数（[Merchants](https://monster-train.fandom.com/wiki/Merchants)，社区 wiki） | 低：run_state 里一个计数器，价格 = 基础价 + 步长 × 次数，可封顶 |
| 每店限购 | Slay the Spire 移除每店 1 次，商店遗物每店仅首件可买（Shop，社区 wiki） | 低：每店一个已购集合 |
| 刷新次数与成本 | Dead Cells Restock 每店 ≤5 次、每次价格 +40%（[Runes and upgrades](https://deadcells.fandom.com/wiki/Runes_and_upgrades)，社区 wiki）；Monster Train 每商人 1 次、50 金币（Merchants，社区 wiki）；Isaac Restock 下价格逐次上升、上限 99 cents（[Shop](https://bindingofisaacrebirth.wiki.gg/wiki/Shop)，社区 wiki）；某独立游戏 devlog 称刷新费用每次 +2（[itch.io](https://itch.io/post/13381683)，二手，未核实原文） | 中：要重新抽样、避开已买项，并决定刷新后价格是否整体上浮 |
| 折扣叠加封顶 | Slay the Spire Membership Card 与 The Courier 叠加共降 60%（Shop，社区 wiki）；Isaac Credit Card 令商店全免并使 Restock 失效（Isaac Shop，社区 wiki）。可见折扣不封顶会让价格趋近于零 | 低：最终价格乘数 clamp 一行 |
| 货币清零或保值上限 | Hades obol 死亡即失（[gamepressure](https://www.gamepressure.com/hades/charons-obol-nectar-and-darkness/z6d9c6)，二手搜索摘要）；Dead Cells Gold Reserves I–V 死亡时保留 500–2500 金币，需花 cells 解锁（Runes and upgrades，社区 wiki） | 本项目每局清零，无额外成本；跨局保值需要存档与调参，不建议引入 |
| 难度分档加价 | Slay the Spire Ascension 16 整体 +10%（Shop，社区 wiki）；Monster Train 移除价在 Covenant 16–25 整体抬高（Merchants，社区 wiki） | 低：难度表里一个乘数字段 |
| 价格随进度上涨 | Dead Cells Update 19 取消 gold scaling，改为装备价随 item level 上升；原因是高难度下想买治疗就几乎不能买别的（[GameSpot](https://www.gamespot.com/articles/dead-cells-update-of-plenty-patch-reworks-crossbow/1100-6479225/)，二手转述，一手日志读取失败） | 公式简单，但调参风险高；3 层短局建议默认关闭 |
| 出售回收 | Hades Pool of Purging 从当前 boon 中随机抽最多 3 个供卖出，obol 数随稀有度与等级而定（[Pool of Purging](https://hades.fandom.com/wiki/Pool_of_Purging)，社区 wiki） | 中：要设计卖出价公式，并防止买入再卖出的套利 |

共同规律（评估）：让增长的是价格或次数成本，而不是玩家的收入上限；限购、封顶都落在每店或每局一个计数器上。

## 3. 最小执行方案（全部为待调初始假设）
价格以初始 99 为尺度：小件约 0.2–0.35 倍（20–35），中件约 0.45–0.65 倍（45–65），大件约 0.8–1.0 倍（80–99）。收入曲线尚未定，以下数字不是来源事实，需试玩后调整。
商店（每层 1 个，每次访问）：
- 强化类 3 件：45–65
- 消耗/回复类 2 件：20–35
- 被动/遗物类 1 件：80–99
- 净化/移除服务 1 项：25 起，每用一次 +25，三层共享计数，封顶 100（递增思路参考 Slay the Spire 与 Monster Train，社区 wiki）
- 限购：每件商品每店只能买 1 次；折扣乘数下限 0.5
- 刷新：每店最多 1 次，费用 15，刷新后商品不再带折扣
- 价格随层数：默认三层同价（第 2 节：Dead Cells 取消 gold scaling，二手转述）
休息处（每层 1 个，每次访问只选 1 项，参考 Slay the Spire 的二选一）：
- 恢复：回复最大生命 30%（Slay the Spire 数值，社区 wiki，待调）
- 强化：升级一件已持有的装备或词条
数据字段（JSON 或 Godot Resource，全部走表）：
- shop_item：id、category、base_price、weight、min_floor、max_floor、tags
- shop_rules：slots_by_category、refresh_max、refresh_cost、removal_base、removal_step、removal_cap、discount_floor、price_mult_by_floor
- rest_option：id、effect_type、value、max_picks_per_visit
- run_state：currency、removal_count、refresh_count（每店）、purchased_ids（每店）
实现成本（评估）：以上都是计数器加加权抽样，不需要新系统，一人加 AI agent 可承担。
需要你拍板的 3 个问题：
1. 价格是否随层数上涨？默认同价，备选每层 +15%。
2. 休息处是否严格二选一？备选：恢复与强化都可做，但把恢复降到 20%。
3. 是否做「刷新」与「卖出」？默认只做刷新；卖出（参考 Hades 的 Pool of Purging）有买入再卖出的套利风险，建议先不做。

## 4. 未查到与局限

- 未查到：Slay the Spire 价格随幕数的变化；Hades 的 Fountain 恢复比例、Charon 商店是否可刷新或限购；Dead Cells 各类商店的商品数量与官方更新日志原文；Monster Train 的休息类节点；Hades II 与 Slay the Spire 2 的详细设计。
- 来源冲突：Dead Cells 的重掷是否收费，社区 wiki 与 GameSpot 转述表述不同，需读 dead-cells.com/patchnotes/19 核实。
- 版本差异：Isaac 数值为 Repentance 版；Monster Train 的商人资料来自 2020 年攻略，之后可能有改动。
- Dead Cells 与 Isaac 没有独立休息节点，本项目休息处主要参考 Slay the Spire。
