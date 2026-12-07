# 交接｜继续垂直切片 1

从 PixelGameDemo 的 `origin/main` 恢复垂直切片 1，已验证基线为 `2f76861016cd03c5420eba1ab1fe6a17f0497acd`。[#1](https://github.com/Endercloud001/PixelGameDemo/issues/1) 是整体验收规格，#2–#12 已交付。交接时剩余实施票是 #13–#21。开工前先用 `gh` 复核开放状态与原生 `blocked_by`；仓库中用 `docs/specs_and_tickets/vertical-slice-1.tickets.md` 查依赖图、用 `docs/specs_and_tickets/vertical-slice-1.spec.md` 查验收、用 `docs/plans/minimal_bootup_plan.md` 查步骤 6 和 7。

## 首批可开工

| 工单 | 主控交接重点 |
|---|---|
| [#13 分级顿帧](https://github.com/Endercloud001/PixelGameDemo/issues/13) | 先对齐战斗事件与物理 tick 的接缝，验证冻结期间输入预存和恢复，给 #18、#19 留稳定接口。 |
| [#14 触屏控件](https://github.com/Endercloud001/PixelGameDemo/issues/14) | 优先打通既有动作输入接口和合成触屏测试。该票完成即可启动 Android 构建链，尽早拿到真机反馈。 |
| [#15 命中特效与伤害数字](https://github.com/Endercloud001/PixelGameDemo/issues/15) | 留下切入对象池前的直接分配基线，供 #17 比较。 |
| [#16 可刷新刷怪点](https://github.com/Endercloud001/PixelGameDemo/issues/16) | 给 #17 借还、#19 重置留清楚的敌人生命周期接缝。与 #13、#15 先对齐命中及退场事件再集成。 |

四张票的前置均已关闭，可独立起步；主控先确认共享脚本的修改边界，用各票已验证的本地提交推进批次内依赖。分支、启动回执和验收证据见 `docs/agents/subagent-dispatch.md`。工单查阅与依赖写入见 `docs/agents/issue-tracker.md`。

## 后续顺序与验收

1. #15、#16 完成后接 [#17 对象池](https://github.com/Endercloud001/PixelGameDemo/issues/17)。#13、#17 及各自前置齐备后，推进 [#18 参数热改与读数](https://github.com/Endercloud001/PixelGameDemo/issues/18) 和 [#19 房间重置](https://github.com/Endercloud001/PixelGameDemo/issues/19)。#14、#18、#19 齐备后接 [#20 逐帧步进与触屏调试](https://github.com/Endercloud001/PixelGameDemo/issues/20)。
2. #14 通过后推进 [#21 Android debug 包](https://github.com/Endercloud001/PixelGameDemo/issues/21)，可与对象池和调试支线并行。先确认 SDK、JDK、模板与设备可用，再交 APK 给真机验收，按工单记录触屏、横屏、实际帧率和包体。包体目标与精简模板另见 `docs/ADRs/0001-engine-choice.md`。
3. 单票留提交、实测输出和证据；整批从干净检出跑测试与 Windows 打包玩法烟测，使用与试玩包一致的构建 SHA 交付临时说明。试玩结果与发布批准分别记录。合并后再补链接关票。两项必需检查与运行入口见 `README.md`，此前构建标识验收见 [PR #25](https://github.com/Endercloud001/PixelGameDemo/pull/25)。
4. 实施票通过后按 #1 的清单验收 Windows 手感和 Android 真机。回写确认的手感参数和测量结果，再决议原型去留、进入启动计划步骤 7。

## 当前可直接复用的成果

- 发布门禁已通过 [PR #23](https://github.com/Endercloud001/PixelGameDemo/pull/23) 落地。磁盘清理后从两个干净检出复验通过，证据见 `reports/p0-disk-closeout/summary.md`。三项重复副本共 2.68 GiB 已移入回收箱；回收箱中的占用尚未释放。
- P2 可移植派发检查及最小根指令已通过 [PR #26](https://github.com/Endercloud001/PixelGameDemo/pull/26)、[PR #27](https://github.com/Endercloud001/PixelGameDemo/pull/27) 合入，项目指令以当前 `AGENTS.md` 和按需协作文档为准。完整实验分数见工作区的 `docs/retro/p2-instruction-ablation-results.md`。
- 已完成工作树的回收结果查 `reports/p0-disk-closeout/worktree-removal.json`。现有试玩和验证证据在 `reports/completed-worktree-evidence/`。复盘修订稿、旧交接与实验记录是工作区本地文档，从全新检出接手时需另行取得。

## 建议调用的技能（Suggested skills）

- `orchestration` 与 `orca-cli`，用于独立工单派发、工作树和回报。派发前读取项目按需的 `docs/agents/subagent-dispatch.md`。
- `tdd`，用于 #13、#14、#17 的逐帧、合成输入和借还回归。
- `superpowers-zh:verification-before-completion`，用于阶段验收、真实导出和发布候选验证。
- `pr`，用于整批发布时整理变更与验收证据。
