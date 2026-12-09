---
name: pixelgame-stage-start
description: 启动 PixelGameDemo 新阶段或整理决策前沿时调用；按 G1–G5 产出可查证问题清单、建议派发与证据路径、G1 访谈入口和 G2/G3 采用依据，并在 G4/G5 以及规格尚未合入基线时硬停，不切开发 worktree。
---

# 阶段启动（G1–G5）

流程正文只有一份：[`docs/agents/skills/stage-start.md`](../../../docs/agents/skills/stage-start.md)。闸门的定义与通过条件见[路线图 §3.2](../../../docs/plans/game_development_roadmap.md#32-每个阶段都要过的闸门)。

## 触发

- 用户宣布启动新阶段。
- 用户要求整理决策前沿，把开放问题变成可派发的取证票。

## 必跑命令

```powershell
git rev-parse origin/main^{commit}
gh issue list --state open
gh pr list --state merged --limit 10
python -B scripts/sync_issue_deps.py --dry-run
```

有本阶段工单 JSON 时改用 `python -B scripts/sync_issue_deps.py --source <工单 JSON> --dry-run`。全部命令只读。

## 产出

- 可查证问题清单：每题带文件/函数/行号或命令输出、关闭者（主控可判 / 需用户）、建议派发与证据路径，写入 `reports/<run-id>/frontier.md`。
- G1 压缩访谈：由独立子代理执行 `/grill`，回传纪要或结论文档；术语入 `GLOSSARY.md`，难撤回的决定记 ADR。
- G2/G3 的采用或跳过依据。

## 关键停点

- G4：用户确认测试接缝（越高越好、越少越好）后才写终稿规格。
- G5：用户逐条确认拆票粒度与阻塞边后才发布 Issue。
- 切开发 worktree 前：`git merge-base --is-ancestor <规格 SHA> <目标基线 SHA>` 必须退出 0；未合入就停在合入步骤，不切 worktree。
