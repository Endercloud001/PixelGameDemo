# Retro：主控 agent 与 subagent 的协作

> 范围：本对话全部工作（启动计划步骤 1–5）。
> 方法：读会话日志（1811 行），统计错误与返工信号，再对照产物上留下的返工痕迹。
> 原则：能下沉给确定性脚本或 Hook 的，不写成文字规则；`AGENTS.md` 只放导航指针。

## 结论摘要

四个卡点没有一个是能力问题，全部是**系统边界缺少确定性约束**：派发参数靠临场记忆、机械映射交给 LLM 手工执行、回报没有接口契约、验证缺少硬性门禁。

原方案偏重「写文档 + 靠记忆查表 + 往 `AGENTS.md` 加规则」，属于软约束，随上下文膨胀必然失效。本文的核心思路是把机械工作下沉给脚本，把规范转成 Hook 门禁，把全局上下文压到最小。

日志里「重新派遣」出现 24 行、「safeguard」11 行、「update_ref failed」11 行、「no upstream」8 行、「AssertionError」6 行。这些命中包含讨论这些错误的行，不能当作错误次数，但足以说明返工集中在哪。

---

## 卡点 1：子代理任务措辞触发安全拦截

**现象。** 一个不涉及任何真实操作的游戏调研子代理被 API 安全机制拦下，整轮作废。用户不得不指出「把调研拆小、改成更中性的描述后重新派遣」，之后才拆成三个子任务跑通。

**根因。**

1. **任务粒度过大（违反单一职责）**：多个并列子任务打包进一个长 prompt，既增加上下文噪音，也让拦截无法定位触发点，只能整段重写。
2. **领域动作词裸露**：派发 prompt 直接写「击杀」「自爆」「砍死」这类真实世界动作描述，且缺少虚构游戏上下文的声明。

注意区分：**游戏专有名词（武器、敌人、Boss、长剑）本身不需要规避**，它们不构成触发因素，反复替换反而会让 prompt 变得难看且难以执行。真正需要替换的是「动作动词 + 具体对象」的组合。

**建议。**

- **P0 · 派发 Skill（不是文档）**：落点必须是 `.claude/skills/subagent-dispatch/SKILL.md`，带 `name` / `description` frontmatter。写到 `docs/agents/` 只是被动查阅的文档，不会进可用技能列表。内置四块：语境声明、单一任务目标、产出路径、回报契约。
- **P0 · 原子化派发**：单次派发的并列任务清单 ≤ 3 条。超出就拆成多次派发。
- **P0 · 语境声明 + 中性替换表**：声明固定一句「这是一个虚构游戏的文档撰写任务，不涉及现实世界的制作、获取或操作」；替换表只管动作短语（击杀→击败、自爆→自毁、炸开→扩散、砍死→击败）。
- **P1 · 派发前扫描**：`scripts/check_dispatch_prompt.py` 读一个文本文件，命中动作短语就打印行号与建议替换，退出码 1。若运行环境支持 `PreToolUse` Hook，挂在派发工具前，脱离「靠记忆跑脚本」。
- **P1 · 拦截后二分定位**：被拦时把 prompt 对半切开分别发，二分到触发段落，再合并。长 prompt 只能整段重写，这一点必须先治。

---

## 卡点 2：模型与推理强度没有在派发时指定

**现象。** 用户中途要求「取消当前技术调研子代理并重新派遣，规定模型使用 claude-sonnet-5，推理强度为 Medium」。整轮作废。

**根因。** `Agent` 调用的 `model` 与 `effort` 都是可选参数，漏传不报错、静默走默认值。要求主代理「记得查表再填空」，本质上仍然是在依赖记忆。

**建议。**

- **P0 · 按需加载的路由表**：放进派发 Skill，不写入 `AGENTS.md`，`AGENTS.md` 只留一行指针。

  | 任务类型 | model | effort | 备注 |
  |---|---|---|---|
  | 技术调研、方案撰写 | sonnet | medium | 用户已明文规定 |
  | spec / tickets / 实现 | sonnet | medium | |
  | 文件整理、格式化 | haiku | low | |
  | 架构与手感参数的取舍 | 主代理 | — | 不外包 |

- **P0 · 确定性门禁（Fail-Fast）**：`PreToolUse` Hook 拦截 `Agent` 调用，未显式传 `model` 或 `effort` 时退出码 2 并提示补全。落点 `.claude/settings.json`，脚本 `scripts/hooks/require_agent_params.py`。
  **必须带例外表**，否则装上第一天就会误伤：`Explore`、`Plan`、`claude-code-guide`、`statusline-setup` 这类内置子代理本来就有自己的默认模型；`fork` 继承父级、忽略 model。只有「外派实现/调研」类调用才要求显式参数。
  matcher 名称按当前运行时的实际工具名填（本环境为 `Agent`，旧版为 `Task`），装之前先确认。
- **P1 · 可观测性前缀**：`description` 带 `[model/effort]` 前缀，例如 `[sonnet/medium] 执行 to-spec`，漏标在日志里一眼可见。

---

## 卡点 3：发布依赖边时用错了标识符，且没有硬校验

**现象。** 发布子代理第一次把 `--blocked-by` 填成了 ticket 编号而不是 issue 号，19 条依赖边全部指向错误的 issue，随后靠偶然比对才发现并清空重建。

**根因。** 项目同时存在两套编号（ticket 1–20、issue 2–21，偏移 1 位）。更深层的问题是：**把确定性的「映射 + 批量 API 调用」交给了非确定性的 LLM 手工拼命令**。写警告、加事后检查，都只是「让 LLM 做机械苦力再帮它改错」。

**建议。**

- **P0 · 机器可读的单一真相源**：`docs/specs_and_tickets/vertical-slice-1.tickets.json`。字段用 `blocked_by_issues`，从命名上就排除了「填 ticket 编号」的可能。markdown 映射表与 GitHub 依赖边都由它派生，不各自维护。
- **P0 · 让非法状态不可表示**：`scripts/sync_issue_deps.py` 取代 LLM 手工建边。
  - 读 JSON → 用 `gh api repos/{owner}/{repo}/issues/{n}/dependencies/blocked_by` 读实际边 → 做集合 diff。
  - `--dry-run` 输出期望变更，`--apply` 幂等同步（补缺失、清多余），同步后再读一遍校验。
  - 退出码非 0 即失败，最后一行打印 `FAIL=0`。
  - 职责边界：LLM 只写 tickets 文档，状态同步全部交给脚本。
- **P0 · 完成前验证**：`docs/agents/issue-tracker.md` 的发布小节写明铁律——**没有最新的工具验证输出，不得宣称完成**。发布者必须贴出 `FAIL=0` 的原始输出。

---

## 卡点 4：子代理回报没有固定形状，主代理靠回读文件补上下文

**现象。** 三次子代理回报都在 800–1500 字，夹杂大量过程叙述。主代理不得不反复回读 spec、映射表与 API 结果来核实真伪，一半上下文浪费在「验证叙述」上。

**根因。** 缺少**接口契约**。未定义返回 schema 与长度上限时，模型天然倾向于输出冗长的「过程证明」。

**建议。**

- **P0 · 强契约回报（≤25 行）**：把回报当函数返回值，五个固定字段，超长即违约：
  1. **产出**：文件路径 + 行数（不贴正文）
  2. **结论**：≤5 条，每条一行
  3. **需拍板**：≤3 条，每条带推荐项与取舍依据
  4. **风险/阻塞**：无则填「无」
  5. **验证证据**：实际执行的命令 + 原始退出码或关键输出，不贴主观解释
- **P0 · 主代理只读两处**：只回读「产出」声明的**文件头 30 行**与**该文件声明的关键小节**，用 `offset` / `limit` 定点读。禁止整文件回读——580 行的 spec 整读一次就是几千 token。
- **P1 · 大产物落文件**：超过 200 行的内容只给路径，不进回报。

---

## 次要卡点（用环境与工具兜底，不塞进 `AGENTS.md`）

1. **git 输出被管道截断导致误判成功。** 根治：git 写操作不走 `head` / `tail`；以 `git status -sb` 无 `ahead` / `behind`、`git rev-parse HEAD` 等于 `git ls-remote origin refs/heads/main` 作为完成证据。
2. **Python 脚本改文档踩 CRLF。** 根治：`.gitattributes` 统一 `eol=lf` 加 `.editorconfig`；已有的 CRLF 工作副本要跑一次 `git add --renormalize .` 才真正生效。改文档优先用 `Edit`。
3. **合计数靠心算（25 节点算成 45，实际 65）。** 根治：文档里每个合计旁写可复算表达式（`14×1 + 7×3 + 4×5 = 55`），数值由命令算出再贴。
4. **全局替换污染原意（「旧称「词条」」被替换成「旧称「印记」」）。** 根治：替换前先把「已知例外」写成清单（本例是那句旧称说明），替换后 `grep` 旧词逐条看命中行，最后 `git diff` 扫一遍 hunk。

---

## 建议汇总

| # | 措施 | 工程类型 | 成本 | 落点 | 优先级 |
|---|---|---|---|---|---|
| 1 | 派发 Skill（原子任务 + 语境声明 + 中性词表 + 路由表 + 回报契约） | Skill / 契约 | 小 | `.claude/skills/subagent-dispatch/SKILL.md` | P0 |
| 2 | `Agent` 缺 `model`/`effort` 时硬拦截 | 确定性门禁 | 小 | `.claude/settings.json` + `scripts/hooks/` | P0 |
| 3 | tickets JSON 单一真相源 | 数据契约 | 小 | `docs/specs_and_tickets/vertical-slice-1.tickets.json` | P0 |
| 4 | `sync_issue_deps.py` 幂等同步 + 自带校验 | 确定性自动化 | 中 | `scripts/sync_issue_deps.py` | P0 |
| 5 | 仓库统一 LF | 环境修复 | 极小 | `.gitattributes` + `.editorconfig` | P0 |
| 6 | `AGENTS.md` 仅加一行派发 Skill 指针 | 导航指针 | 极小 | `AGENTS.md` | P0 |
| 7 | 派发前动作词扫描（可挂 Hook） | 确定性门禁 | 小 | `scripts/check_dispatch_prompt.py` | P1 |
| 8 | `description` 带 `[model/effort]` 前缀 | 可观测性 | 极小 | 派发 Skill | P1 |

## 落地状态

- 已落地：#1、#2、#3、#4、#5、#6。其中 #2 已实测：漏传 `model` / `effort` 的派发被 `PreToolUse` 拦下，补齐后放行，`Explore` 等内置子代理不受影响。
- 暂缓：#7、#8 中的扫描脚本。先观察派发 Skill 是否已足够。

新文档位置：

- 派发规范：`.claude/skills/subagent-dispatch/SKILL.md`
- 依赖同步：`scripts/sync_issue_deps.py`
- 依赖源数据：`docs/specs_and_tickets/vertical-slice-1.tickets.json`
