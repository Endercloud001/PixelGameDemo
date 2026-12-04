# 换武器类型时的专属词条承接：同类游戏调研与方案评估
> 术语说明：本文写作时的「词条」即当前文档中的「印记」（见 `GLOSSARY.md`）。

> 调研日期 2026-12-04。来源标注：【一手】开发者访谈、官方更新说明、GDC 官方页面；【社区 wiki】玩家维护的 wiki，可核对机制但不是开发者表述；【二手】媒体、博客或搜索摘要转述；「未查到」指检索与抓取都没读到。
> 多个页面抓取失败（402、403、404 或只返回站点外壳），涉及的结论一律标「未查到」，不凭记忆补全。

## 0. 先看结论

- 本次没有查到任何一款游戏同时具备「局内换武器类型」和「武器专属词条」，没有可直接照搬的先例。
- 能查到的做法有两类：词条挂在玩家或属性上，武器只是被缩放的对象（Dead Cells、Vampire Survivors、Risk of Rain 2、Enter the Gungeon 的被动）；或者专属升级随局重置（Hades 系列）。
- 因此「换武器时专属词条如何处理」要靠本项目自己设计，下文的方案评估是推演，不是行业惯例。

## 1. 同类游戏调研

### Hades / Hades II

- 保留与失效：Hades 的 Daedalus Hammer 升级按武器区分，页面写明「The upgrades vary from weapon to weapon」，且死亡后重置。【社区 wiki】https://hades.wiki.fextralife.com/Daedalus+Hammer
- Hades II 补丁说明里每条 Hammer 升级带武器标签（Staff、Blades、Flames、Axe、Skull），被砍掉的升级由同武器的新升级替换，没有任何一条提到 Aspect。【二手】Shacknews 转载，未声明与 Steam 原文逐字一致：https://shacknews.com/article/140086/hades-2-patch-2-notes-early-access
- 局内换武器时 Hammer 如何处理：未查到。
- Hammer 与 Aspect 的绑定关系：未查到。Steam 官方公告页只抓到站点外壳，没有正文；搜索摘要提到有升级「兼容更多 Aspect」，但没读到原文，不采信。
- 一手来源：无（Steam 官方原文未读到）。

### Dead Cells

- 属性（Brutality、Tactics、Survival）属于角色而不是武器，换武器后保留；颜色武器按对应属性缩放，无色武器按最高属性缩放。【社区 wiki】https://deadcells.wiki.gg/wiki/Stats
- 突变（mutation）不绑定特定武器，按属性缩放；页面没有说换武器会移除。部分突变按近战或远程、背包里的武器触发，所以效果随当前武器类型变化。【社区 wiki】https://deadcells.wiki.gg/wiki/Mutation
- 武器页描述了 2 个武器槽，但没有描述换武器时突变与卷轴如何处理：未查到。https://deadcells.wiki.gg/wiki/Weapon
- 开发者访谈：制作人 Steve Filby 说设计目标是让玩家别太依恋某把武器（「Don't get too attached to one weapon」），并用难度曲线逼玩家换武器。【一手：开发者访谈，Game Developer，2017-07-07】https://www.gamedeveloper.com/design/designing-each-of-the-50-weapons-in-i-dead-cells-i-to-feel-distinctive
- GDC 2019 Benard 的演讲页只有概述，没有提到武器、突变或卷轴承接：未查到。

### Enter the Gungeon

- 被动道具作用于玩家或所有枪，例如 Drum Clip「Increases the magazine size of all weapons by 50%」；页面没有列出绑定当前手持枪的被动。【社区 wiki】https://enterthegungeon.wiki.gg/wiki/Item
- Synergy 是特定道具组合的特殊效果，触发条件因条目而异（枪加被动、枪加枪、仅被动）；换枪后是否保留没有通用规则，Buckle Up 明确写了换枪后可保留射速加成。【社区 wiki】https://enterthegungeon.wiki.gg/wiki/Synergies（只读到前 100000 字符）
- 一手来源：无。

### Vampire Survivors

- 被动道具提升玩家属性，依赖该属性的武器都受益；被动有 6 个槽位，有例外。【社区 wiki】https://vampire.survivors.wiki/w/Passive_items
- 局内换武器类型：未查到。升级时的 reroll、skip、banish：只有搜索摘要，属【二手】。
- 一手来源：无。

### Slay the Spire

- 没有局内换角色。各角色卡池分开，遗物大多通用，只有少数角色专属（页面写 Ironclad 与 Silent 各 11 个，Defect 与 Watcher 各 9 个）。【社区 wiki】https://slaythespire.wiki.gg/wiki/Relic
- 换角色时的承接：不适用，未查到先例。

### Risk of Rain 2

- 物品不绑定技能，对每个技能都生效，效果由该技能的 proc coefficient 缩放。【社区 wiki】https://riskofrain2.wiki.gg/wiki/Proc_Coefficient
- 局内换职业：未查到。

### Wizard of Legend

- relic 页面两次抓取均失败，只有搜索摘要，属【二手】：部分 relic 按当前装备的 arcana 计算（如 Royal Flush 看已装备 arcana 的元素），但摘要自己说明没有写 swap 行为。
- 局内换 arcana 时 relic 的处理：未查到。一手来源：无。

## 2. 节奏与选择过载资料

只列确实读到的内容。

- 选择过载的起点：Tilford 给出经验法则，选项超过 7 个时容易出现过度选择效应，但他自己承认边界「has not been systematically investigated」，是启发式而非实测阈值。主要影响新手，熟练玩家受影响较小，甚至可能偏好大选项集。建议的缓解办法是减少选项或分类（分类建议引用了 Mogilner 等人 2008 年的研究）。【二手：Game Developer 社区博客，Robert Tilford，2016-08-10，引用学术文献】https://www.gamedeveloper.com/design/spoiled-for-choice-the-psychology-of-choice-overload-in-games-and-how-to-avoid-it
- 决策空间：Wiltgren 主张先给少量关键选择，随玩家熟练再扩大；没有给出具体数字，例子是围棋 9x9 到 11x11。【二手：Game Developer 社区博客，2015-10-30】https://www.gamedeveloper.com/design/why-it-s-good-to-avoid-large-decision-spaces
- 三选一：Cedotal 在 Roguelike Celebration 2024 的演讲摘要称三选一升级界面「a lot smarter than you think」，但幻灯片文本没有给出理由。他对组合（combo）的定义是价值大于各部分之和的升级子集，且要「Non-obvious」。【一手：演讲幻灯片，只读到摘要和部分文本】https://speakerdeck.com/cedotal/life-liberty-and-the-pursuit-of-comboness-roguelike-celebration-2024-talk
- Slay the Spire：开发者数据文章讲了 pick rate 和进入胜局卡组的频率两项指标；没有提到每次奖励给几张牌，也没有讨论奖励节奏。【一手：基于对 Giovannetti 与 Yano 的访谈，Game Developer，2018-02-27】https://www.gamedeveloper.com/design/how-i-slay-the-spire-i-s-devs-use-data-to-balance-their-roguelike-deck-builder
- Mega Crit 的 GDC 2019 演讲页只有概述，没有提到选项数量、节奏或选择过载。https://gdcvault.com/play/1025731
- Dead Cells 的 GDC 2019 演讲页没有提到升级承接或选择数量。https://gdconf.com/article/get-game-design-tips-and-tricks-from-dead-cells-co-creator-at-gdc-2019/
- 关于「一次连续弹出十几次选择」本身对节奏的影响：未查到专门的 GDC 演讲或开发者博客。下文对节奏的判断是推演。

## 3. 候选方案评估

以下为基于第 1、2 节材料的推演，不是行业惯例。

| 方案 | 节奏影响 | 强度风险 | 实现复杂度 | 玩家理解成本 |
|---|---|---|---|---|
| A 每个失效词条换一次三选一 | 差。词条多时连续弹出十几次，直接触发你担心的拖慢 | 偏高。补偿选择针对新武器，换武器后总量不减，容易高于不换 | 低 | 低 |
| B 补偿设上限，合并为一个「选 N 个」界面 | 中。只弹一次，但单屏信息量大，N 大时仍有过载风险 | 可控，上限即强度上限 | 中，需要批量选择界面 | 中 |
| C 失效词条折算为点数，一次性消费 | 好，一个商店式界面 | 取决于折算率，可调 | 中高，需要折算表和消费界面 | 中，多了一层货币概念 |
| D 专属词条休眠，换回原类型时恢复 | 最好，换武器时无额外弹窗 | 偏低。换武器后没有补偿，可能令换武器变成惩罚 | 中，需要保存和恢复状态 | 低，规则直观 |
| E 词条按标签设计，多数词条在近战和远程下各有对应效果 | 最好，无任何额外界面 | 可控，但依赖逐词条设计 | 高，每个词条要写两套效果并平衡 | 低到中 |
| F 全部清空，给固定数量的新武器初始强化 | 好，一次性固定量 | 最易控制，固定量；但玩家会觉得损失 | 低 | 低，但损失感强 |

## 4. 推荐方案与验收思路

以下为设计推演，没有查到可对照的先例；数值均为待调参的初始假设，不是调研结论。

### 4.1 推荐：E 为设计原则，C 兜底，界面用 B 的单屏形式

1. 先做 E：新增词条时先问「近战和远程下各有什么对应效果」，能写出两套效果的词条归入可迁移词条，换武器时直接保留，不进入补偿流程。例如 on_kill、拾取类、暴击类词条按标签生效，不依赖具体武器。
2. 只有确实无法迁移的专属词条（如剑气+1、近战抵挡概率+20%）才进入折算：每个词条按获得时的稀有度折算为点数，不按条数折算。
3. 换武器时弹出一个商店式界面，一次性消费点数，从新武器的专属词条池里列出若干候选，玩家可以选 N 个。整个换武器过程最多出现 1 个选择界面，直接解决连续弹出十几次的问题。
4. 点数封顶、不可退款、不可带回：封顶值设为当前层数下「预期专属词条总预算」，换武器后不能再换回去套利。
5. 折算率 k 取小于 1 的初始值（例如 0.8，待调），换武器后的专属构筑略低于不换，用来抵消「刚选了新武器本身的收益」。k 的最终值由 4.3 的模拟决定。

### 4.2 为什么不选其他方案

- A：条数折算对词条数量不设上限，是你担心的问题的根源；单个词条价值不等，按条数发放也不公平。
- B 单独使用：只限制了次数，没解决不同词条价值差异。保留它的单屏界面形式。
- D：换武器没有补偿，会让换武器变成惩罚；而且需要长期保存多套状态。可作为 E 之外的备选。
- F：强度最容易控制，但玩家的损失感最强，与「每层 Boss 后可自由重选」的鼓励方向相冲突。

### 4.3 验收思路（自动化模拟）

目标：同一层、同一投入下，换武器后的构筑强度与不换武器相比，差距落在目标区间内。区间初值取 ±10%，待用真实数据调整。

1. 建立强度指标：每层 Boss 前的有效 DPS、清场时间、单位时间受伤量，三项归一化后加权。
2. 构造机器人玩家：随机选词条、贪心选词条、按标签最优选词条三种策略，覆盖弱到强的玩家水平。
3. 实验矩阵：换武器时机（第 1 到第 N 个 Boss 后）× 武器对（近战到近战、近战到远程、远程到近战、远程到远程）× 专属词条数量（0 到 10）。对每个组合各跑数千局，比较「不换」与「换」两组。
4. 通过条件：每个格子的换与不换强度比落在区间内；专属词条很少和很多这两端都要通过，因为 A 方案在词条多时最容易超标。
5. 对抗测试：构造反复换武器的机器人，检查点数不可带回的规则是否真的堵住套利，换三次后强度不应高于换一次。
6. 节奏指标：统计每次换武器的选择界面数量与平均停留步数，要求数量等于 1。真实玩家的停留时间要靠试玩获得，模拟只能给出界面数量。
7. 调参出口：不通过时先调 k 和封顶值，再调个别词条的折算点数；仍不通过则把该词条改成 E 的可迁移词条。

### 4.4 未查到与待验证

- 局内换武器类型加武器专属词条的同类先例：未查到。
- Hades II 的 Hammer 与 Aspect 的绑定关系、Wizard of Legend 的 relic 在换 arcana 时的行为：未查到一手内容。
- 连续弹出选择对节奏的量化影响：未查到，需要本项目试玩获得数据。
