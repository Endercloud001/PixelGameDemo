# 阶段 6（局外成长与重开循环，Issues `#124–#133`）G8 复盘

- 复盘时间：2026-12-16
- 覆盖范围：PR `#134`（G1–G5 规格与工单定稿）及 PR `#135`–`#144`（`Stage6-T1a`–`T8`），合入基线 `main@a3177d47`。
- 归档入口：[`../archived/stage-6/`](../archived/stage-6/) · [G1 访谈纪要](../grilling/2026-12-16-stage6-grilling.md) · [ADR-0010](../ADRs/0010-stage6-meta-progression-and-save-migration.md)。

## 1. 做得好的做法（继续保持）

1. **先合入规格再切并行 worktree（S7 硬门禁）**：PR #134 先于全部开发 worktree 合入 `main`，Wave 2（`T1b`/`T4`/`T6`）与 Wave 3a（`T2a`/`T3`）按文件写范围严格隔离，全阶段 10 张 PR 几乎零合并冲突。
2. **`RunContent` 显式冻结阶段 5 兼容池**：`T1b` 将旧 134 契约与 21 事件楼层区间冻结于 `RunContent`，后续 `T2a`/`T2b`/`T3` 扩充至 176 契约 / 31 事件并放开五款小游戏跨三层时，旧 `v1`/`v2` 存档零破坏迁移。
3. **把前一张 PR 的教训即时写进下一张任务书**：PR #137 踩中 `run_android_24_nodes.py` 坐标未同步后，在 `T5` 任务书中显式要求同步坐标与工具单测，使 PR #141 的 Android 24 节点触屏烟测一次通过。

## 2. 重复摩擦与沉淀为后续规则

| 问题与现场 | 根因 | 固化为阶段 7+ 检查或规则 |
| --- | --- | --- |
| PR #137（T4）Android 烟测找不到标题页「开始游戏」；PR #141（T5）Windows 烟测在三步换武器处失败 | UI 布局或交互步数改动后，未同步检查 `run_android_24_nodes.py` 与 `run_flow_smoke.gd` | **规则**：凡改动主界面、选档、换武器、商店/安定点或结算 UI 的切片，任务书固定要求本地跑通 `run_flow_smoke.tscn` 与 `scripts/tools` 单测后再提交。 |
| PR #140（T2a）Windows 烟测在 `(1, 4)` 商店购买槽 0 失败 | 初始契约池收窄后固定种子抽到弓冲突契约，旧烟测未处理二次确认弹窗 | **规则**：已在 `run_flow_smoke.gd` 固化冲突弹窗确认；凡修改抽池/权重/经济目录的切片，提交前必跑无头 `run_flow_smoke.tscn`。 |
| Wave 3b 首次创建 `T5` worktree 报 `couldn't set refs/heads/...`；Wave 4 合入时 `git pull` 偶发 `unable to write new index file` | 主工作树后台 `git pull` 与新 `git worktree add` 并发抢占 `.git` 锁 | **规则**：合入 PR 并同步 `main` 的命令必须等待完全退出后，再执行 `dispatch_worker.py --worktree new-child`。 |
| PR #143（T7）860/860 全绿后 Godot 4.3 进程退出偶发 signal 11；PR #138 Windows runner 偶发 `Safe save failed` | Godot 4.3 退出阶段已知偶发崩溃与托管 Windows runner 杀毒文件锁抖动 | **规则**：先核对 JUnit 全绿与退出日志确认无业务失败，再单 job 重跑验证，绝不跳过门禁。 |
| 真机物理设备本轮未连接 | 仅在 CI API 34 `x86_64` 模拟器完成 24 节点触屏回归 | **规则**：严格按 `stage-closeout.md` C6 保持真机 `surfaceflinger_fps` 为空不补位，阶段 7 正式视听资产接入后统一安排真机 FPS/PSS 复验。 |

## 3. 遗留跟踪

- `#88`（跨阶段武器平衡跟踪）：已按 ADR-0010 决策四补齐阶段 6 双池 8 局 24 节点 + 24 组往返反套利复查记录并评论至 Issue `#88`。
- 四位主角正式像素服饰与皮肤、正式 10 首 BGM + 3 首变奏、27 普通 + 12 精英完整敌群与四套正式场景瓦片进入阶段 7（呈现层）。
