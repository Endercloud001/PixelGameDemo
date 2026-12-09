---
name: pixelgame-stage-closeout
description: 验收候选或收口阶段时调用；以候选 SHA 运行证据清单校验、评审组包与归档只读守卫，汇总双轴评审、CI 与关单缺口，模拟器/真机采样源与 APK SHA 严格分列，任一校验非零即停，不放行合并或关单。
---

# 阶段收口（G7–G8）

流程正文只有一份：[`docs/agents/skills/stage-closeout.md`](../../../docs/agents/skills/stage-closeout.md)。闸门的定义与通过条件见[路线图 §3.2](../../../docs/plans/game_development_roadmap.md#32-每个阶段都要过的闸门)。

## 触发

- 用户要求验收候选（PR 或待合并候选）。
- 用户要求收口阶段，关闭 Issue 并归档规格与工单。

## 必跑命令

```powershell
git rev-parse <候选 ref>^{commit}
python -B scripts/tools/evidence_guard.py --verify-manifest <清单路径> --expected-head <候选 SHA>
python -B scripts/tools/evidence_guard.py --review-base <base SHA> --review-head <候选 SHA> --review-output <评审输出目录> --test-manifest <清单路径> --attachment <证据文件>
python -B scripts/hooks/check_archived_readonly.py --base origin/main --head <候选 SHA>
gh pr checks <PR 号>
gh issue list --state open
```

## 产出

- `reports/<run-id>/closeout.md`：候选 SHA、清单摘要、评审结论、CI、关单缺口与分列证据。
- 评审包 `review.json`，含 `base_sha`/`head_sha` 与清单复核结果。
- G8 复盘记录与 `git mv` 归档入口。

## 关键停点

- 清单校验非零（旧 SHA、局部套件、脏工作树、非零退出码、JUnit 不符）即停，不放行合并或关单。
- Standards 与 Spec 双轴评审任一未通过即停。
- 本阶段 Issue 未全部关闭，不进入复盘与 `git mv` 归档。

## 证据分列

- 模拟器 `Godot RenderingServer.frame_post_draw` 与真机 `surfaceflinger_fps` 分列，空值保持为空。
- 不同 `installed_apk_sha256` 不得混算；诊断退出码与 JUnit 计数分栏。
