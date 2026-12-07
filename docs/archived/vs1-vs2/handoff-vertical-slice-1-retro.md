# 交接｜垂直切片 1 的复盘改进

**接手后的第一优先事项是读完复盘修订稿，按 P0 → P1 → P2 推进项目改进。** 游戏原型已能在 Windows 上试玩，下一轮应先把干净检出和打包后的实际行为纳入发布验证，再恢复垂直切片剩余功能的开发。复盘修订稿在交接时仍是工作区未跟踪文件。若从全新检出接手，先取得同一份修订稿。旧交接保留了开工前的状态。 [复盘修订稿](../retro/retro_%232-%2312_improvement.md) · [上一份交接](handoff-vertical-slice-1.md)

## 项目现况与启动计划进度

PixelGameDemo 是横版 2D 像素风动作冒险 Roguelike，使用 Godot 4.x、GDScript 和 Compatibility 渲染。当前验收基线为 Godot **4.3.stable**，`main` 位于 `f84bc4d`。Windows 原型已支持在 `room_01` 移动、跳跃、挥砍，以及敌人追击、接触伤害、受击与退场。#2–#12 已合并并关闭，发布候选全套 132 项测试通过，用户也实际试玩了 #12 并确认符合预期。 [运行与导出说明](../../README.md) · [引擎选型](../ADRs/0001-engine-choice.md) · [PR #22](https://github.com/Endercloud001/PixelGameDemo/pull/22)

| 启动计划 | 实际进度 |
|---|---|
| 步骤 1–5 | 已完成。首个垂直切片规格是 GitHub #1，实施票为 #2–#21。 |
| 步骤 6：手感原型 | 进行中。计划里的「尚未开始」已过时。Windows 试玩与首轮战斗已交付，#13–#21 仍开放，Android 实机验证尚未完成。 |
| 步骤 7：验证与收尾 | 已有 Windows 构建、自动测试与 #12 试玩证据。完整的移动端验证、性能与包体评估、原型去留和下一轮计划仍待收尾。当前 Windows 构建约 80.4 MiB，30 MB 包体目标仍未达成。 |

[最小启动计划](../plans/minimal_bootup_plan.md) · [垂直切片规格 #1](https://github.com/Endercloud001/PixelGameDemo/issues/1) · [GitHub 开放事项](https://github.com/Endercloud001/PixelGameDemo/issues?q=is%3Aissue+is%3Aopen)

## 接手后的实施顺序

1. **P0：发布验证与磁盘管理。** 从现有 PowerShell 测试、导出入口开始，补齐环境诊断和 JUnit 检查，再落地干净检出测试与 Windows 产物烟测。用真正的导出程序验证玩法，能打开窗口只覆盖了启动。磁盘方面先盘点正在使用的工具链、模板与工作区，避免后续运行继续产生重复副本。 [测试入口](../../scripts/run_tests.ps1) · [导出入口](../../scripts/export_windows.ps1)
2. **P1：交付流程。** 单票完成时留证据，整批集成后交给用户试玩。试玩结果和发布批准分别记录，PR 合并后再关票。接到人工测试任务时，可在 `docs/` 下临时写一份对应构建的 `.md`，列清操作与预期。测试结束后，暂存或提交前可删除这份临时说明。 [项目 Issue 约定](../agents/issue-tracker.md)
3. **P2：规则与技能。** 先把可确定验证的约束放进脚本、测试或 CI，再按复盘预注册的规则做盲法消融。失效规则的删除范围是常驻指令与技能。规格、ADR、访谈和历史交接继续作为按需查阅资料。 [复盘的实验方案](../retro/retro_%232-%2312_improvement.md)

## 实施边界

- **文件尽量留在项目内。** 构建和运行证据优先放在已忽略的 `build/`、`reports/`。Godot 默认保留原位。确需迁移时，可在 E 盘根目录按实际版本建独立目录，如 `E:/Godot_v4.3-stable`。先用匹配的导出模板通过测试与导出，再处理旧副本。清理前核对 Git worktree 与 Orca 会话，避免误删活跃目录或唯一工具链。
- **优先补缺失的验证。** 测试入口已导入资源并透传退出码，导出入口已创建目标目录，运行时脚本也已恢复入包。PowerShell 7.7 的一次 `127` 回报尚未复现，先收集实际环境和退出路径。gdUnit4 的退出清理警告已有基线，测试结果以真实退出码与 JUnit 为准。
- **区分拟议改进与既有行为。** 当前 `F2` 只切换判定框叠加，构建标识是待实现项。复盘中的 CI、迁移、清理和消融实验都还没有实施。若派发子代理，先读项目的 `subagent-dispatch`，以实际启动回报确认子代理收到了任务。上一批的 GitHub 发布授权对应 #2–#12，新批次按用户给出的授权执行。 [项目指令](../../AGENTS.md) · [派发技能](../../.claude/skills/subagent-dispatch/SKILL.md)

## 建议调用的技能（Suggested skills）

- `$tdd`：为脚本退出码、JUnit 为空和导出产物缺失等故障补可复现的回归检查。
- `$verification-before-completion`：从全新检出验证测试入口、Windows 导出及打包后的玩法烟测。
- `$writing-for-agents`：在 P2 修改 `AGENTS.md` 或技能时使用，以消融结果决定常驻文本的去留。
- `$orchestration`：需要使用 Orca 分派或监督子代理时，配合项目的 `subagent-dispatch` 使用。
