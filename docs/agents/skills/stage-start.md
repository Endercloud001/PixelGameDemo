# 阶段启动交接（G1–G5）

本文件是 `pixelgame-stage-start` 的唯一流程正文；`.agents/skills/pixelgame-stage-start/SKILL.md` 与 `.claude/skills/pixelgame-stage-start/SKILL.md` 只做薄入口，不复制本文件正文。

闸门的定义与通过条件以[路线图 §3.2](../../plans/game_development_roadmap.md#32-每个阶段都要过的闸门)为准；本文件只规定执行顺序、确定性命令、产出与停点。阶段号、Issue 号与候选 SHA 一律按运行输入解析，不写死。

## 1. 运行输入

| 占位 | 含义 | 来源 |
| --- | --- | --- |
| `<阶段号>` | 本次启动的阶段编号 | 用户或路线图 §6 |
| `<目标基线 ref>` | 规格最终要合入的分支，默认 `origin/main` | [派发约定](../subagent-dispatch.md) |
| `<工单 JSON>` | 本阶段工单依赖文件，可能尚不存在 | `docs/specs_and_tickets/` |
| `<证据目录>` | 本次取证目录，默认 `reports/<run-id>/` | 取证落盘约定 |
| `<规格提交或分支>` | 待合入的规格与路线图提交 | G4 产出 |

## 2. 执行顺序

### S1 解析基线并取证

```powershell
git rev-parse '<目标基线 ref>^{commit}'
gh issue list --state open
gh pr list --state merged --limit 10
python -B scripts/sync_issue_deps.py --dry-run
```

有本阶段工单 JSON 时改用 `--source <工单 JSON>` 指向它。全部命令只读。

完成判据：`<目标基线 ref>` 已解析成 40 位 `<目标基线 SHA>`；已记录开放 Issue 数、最近合并 PR、`sync_issue_deps.py` 的 `DRIFT`；原始输出写入 `<证据目录>`。

### S2 产出可查证问题清单

每个问题一行，写清四件事：一句能判定对错的问题、已取得的证据（文件/函数/行号或命令输出）、关闭者（主控可判 / 需用户）、建议派发与证据路径。

关闭者分两档：只读源码或数据就能确认的技术事实归主控；改变体验、范围或交付承诺的归用户。Agent 先取证再提问，没有证据的问题不进入清单。

完成判据：清单写入 `<证据目录>/frontier.md`；每行都有可复跑的证据指针。

### S3 G1 压缩访谈入口

- 派独立子代理执行 `/grill`（含 `/grilling`、`/grill-with-docs`）；主控告知用户会话入口后结束当前轮次，不代答、不重复发问。
- 一次会话只解一张需要人在场的决策票。
- 完成判据：回传纪要或结论文档。术语入 `GLOSSARY.md`，难撤回的决定记 ADR。会话保留见[派发约定](../subagent-dispatch.md#用户直接交互式子代理)。

### S4 G2/G3 采用或跳过

| 问题类型 | 走哪条 | 采用判据 | 产出 |
| --- | --- | --- | --- |
| 必须运行才能回答 | `/prototype`（经 `/handoff` 进出） | 并排比较 2–3 个候选 | 原型存 `prototype/<name>` 分支，主干只留结论 |
| 外部事实、版本、API | `/research` | 需要一手来源 | 带引用的 Markdown，可后台进行 |
| 已有证据可回答，或不在本阶段范围 | 跳过 | 写明跳过依据与影响 | 依据写进 `frontier.md` |

完成判据：每条 G2/G3 结论都有「采用」或「跳过」及其依据。

### S5 G4 停点：测试接缝

`/to-spec` 前先和用户确认测试接缝：越高越好、越少越好。`/to-spec` 本身不访谈。

停点：用户未确认接缝时，不产出终稿规格、不进入 G5。

### S6 G5 停点：拆票粒度与阻塞边

`/to-tickets` 产出垂直切片并声明阻塞边；向用户逐条确认粒度与边后才发布 Issue。发布与建阻塞边属写操作，需单独授权。

有工单 JSON 后可用 `python -B scripts/sync_issue_deps.py --source <工单 JSON> --apply` 落实依赖边；G5 取证阶段只用 `--dry-run`。

停点：用户未逐条确认粒度与阻塞边时，不发布 Issue。

### S7 停点：规格合入目标基线（切 worktree 前）

```powershell
git rev-parse '<规格提交或分支>^{commit}'
git rev-parse '<路线图提交或分支>^{commit}'
git rev-parse '<目标基线 ref>^{commit}'
git merge-base --is-ancestor <规格 SHA> <目标基线 SHA>
git merge-base --is-ancestor <路线图 SHA> <目标基线 SHA>
```

`merge-base --is-ancestor` 退出 0 表示该提交已在目标基线内；退出 1 表示未合入。规格与路线图更新可能同批也可能分开，对每个待合入提交各跑一次。

未合入时：停在合入步骤，记录缺口与证据，不执行 S8，不让任何并行 worktree 从过期基线开工。

### S8 切开发 worktree

只在 S7 核验的两个 `--is-ancestor` 都退出 0 后执行：

- 从 `<目标基线 SHA>` 切出，记录基线 SHA、task/dispatch、实际模型与 effort、证据路径。
- 经 README 的[派发校验](../../../README.md#派发校验)入口派发，参数规则见[派发约定](../subagent-dispatch.md)。

完成判据：每个实施 worktree 的 `HEAD` 等于记录的 `<目标基线 SHA>`。

## 3. 硬停点

| 停点 | 触发时机 | 必须等到 | 不满足时 |
| --- | --- | --- | --- |
| G4 | 写终稿规格前 | 用户确认测试接缝 | 不产出终稿规格，不进入 G5 |
| G5 | 发布 Issue 前 | 用户逐条确认拆票粒度与阻塞边 | 不发布 Issue |
| 基线 | 切开发 worktree 前 | 规格与路线图已合入目标基线，`merge-base --is-ancestor` 退出 0 | 停在合入步骤，不切 worktree |

## 4. 产出与证据

| 产出 | 路径 | 判据 |
| --- | --- | --- |
| 可查证问题清单 | `<证据目录>/frontier.md` | 每行有证据指针与关闭者 |
| 依赖状态 | `sync_issue_deps.py --dry-run` 输出 | `DRIFT=0` |
| G1 纪要或结论 | `docs/grilling/` | 术语入 `GLOSSARY.md`，决定入 ADR |
| 规格 | `docs/specs_and_tickets/<阶段号>.spec.md` | 测试接缝已由用户确认 |
| 工单与依赖 JSON | `docs/specs_and_tickets/<阶段号>.tickets.json` | 粒度与阻塞边已由用户逐条确认 |
| 派发记录 | 主控状态文件 | 基线 SHA、HEAD、未提交文件、证据路径 |

## 5. 完成判据

G1–G5 全部通过、规格与路线图已合入目标基线、开发 worktree 已从该基线切出，才算阶段启动完成。缺一项写 `blocked(<缺口>)`，不跳过。
