# Issue tracker: GitHub

Issues and specs for this repo live as GitHub issues in `Endercloud001/PixelGameDemo`. Use the `gh` CLI for all operations.

## Conventions

- **Create an issue**: `gh issue create --title "..." --body "..."`. Use a heredoc for multi-line bodies.
- **Read an issue**: `gh issue view <number> --json number,title,body,labels,comments`.
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` with appropriate `--label` and `--state` filters.
- **Blocking**: use GitHub's native issue dependencies, `gh issue create --blocked-by <n>,<n> ...` or `gh issue edit <child> --add-blocked-by <blocker>` (`gh` 2.94+). Where unavailable, fall back to a `Blocked by: #<n>, #<n>` line at the top of the child body.
- **Comment on an issue**: `gh issue comment <number> --body "..."`
- **Apply / remove labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: post the explanation with `gh issue comment <number> --body "..."`, then `gh issue close <number>`.

Infer the repo from `git remote -v`; `gh` does this automatically when run inside a clone.

## Pull requests as a triage surface

**PRs as a request surface: no.** _(Set to `yes` if this repo treats external PRs as feature requests; `/triage` reads this flag.)_

## 依赖边同步（硬规则）

依赖边的唯一真相源是 `docs/specs_and_tickets/vertical-slice-1.tickets.json`，字段 `blocked_by_issues` **一律填 issue 号**。

建边不要手敲 `--blocked-by`，跑脚本：

```bash
python scripts/sync_issue_deps.py --dry-run   # 看差异
python scripts/sync_issue_deps.py --apply     # 幂等同步并复核
```

完成标准是最后一行 `FAIL=0`。**没有贴出这个输出，不得宣称发布完成。**

`gh` 原生 `--blocked-by` / `--add-blocked-by` / `--remove-blocked-by` 吃的是 issue 号，不是 ticket 编号；本项目的 ticket N 对应 issue N+1（spec 占 #1）。

## When a skill says "publish to the issue tracker"

Create a GitHub issue.

## When a skill says "fetch the relevant ticket"

Read it as in **Read an issue** above.
