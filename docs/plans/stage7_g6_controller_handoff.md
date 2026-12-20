# 阶段 7 G6 主控交接（2026-12-18）

GPT-6.2-Sol Medium 接任唯一主控。当前目标是修完 Wave 0 集成评审发现的两项阻断，在同一干净候选完成双轴复核、全量测试和双端验证，再推送集成分支并建中文 PR。**合入、关单和其他远端写操作均待另批。** PR 正文必须使用 `$pr`，用 Refs 引用 #150–#154，避免自动关单。

## 接管现有 Run

在主仓库 `E:\Learning Files\Codex Project\PixelGameDemo` 执行下列命令。Run 标题只写了 #150，实际承载五票和集成。先核对两条派发及接管期间可能已到达的结果，不重复派发或另建实施树。

```powershell
orca orchestration run-use --id run_41aebaa9d821 --json
orca orchestration run-current --json
orca orchestration worker-show --dispatch ctx_0479b4e36fab --json
orca orchestration worker-show --dispatch ctx_05962a84e057 --json
git worktree list
git status -sb
```

两位 Gemini 4 Hydrogen High 已回报实际开工，旧 GPT 终端已关闭。工作树位于 `.orca/workspaces/PixelGameDemo/s7-g6-<编号或 integration>`，分支均加前缀 `Endercloud001/`。交接时两个实施树各有前任留下的两处修改，保留现场。以下为快照，后续以 Git、Orca 和证据为准。

| 工单 | 任务与派发 | 本轮验收重点 |
| --- | --- | --- |
| #150 | `task_77c2dae6781d` / `ctx_0479b4e36fab`，起点 `90cdde3` | 运行时与门禁核对 SFX 的 id、note、priority，拒绝重复播放键，保留合法多音符和失败前有效配置。另已授权采用 Godot 原生总线序列化，核对限幅器阈值 0、上限 −1 dB。 |
| #152 | `task_0786f5b64c31` / `ctx_05962a84e057`，从 `bcf0709` 快进到 `df758c7` | 图鉴索引和四表拒绝重复 JSON 键含空键，错误定位文件、条目或位置、字段。提取美术严格解析器共用，复验 T0-2、T0-3、图鉴和字库。 |

## 现场与证据

- #168 已合入，映射提交 `9e4d6f1` 保留。主线基线 `9e62b8ce57ea52cf5f609858582354ba572c9505`。原有 18 票、39 条直接阻塞边已核验。重新拉取远端引用，核对祖先、GitHub 正文和评论，执行 `python -B scripts/sync_issue_deps.py --source docs/specs_and_tickets/stage-7-presentation.tickets.json --dry-run`。
- 集成树 `Endercloud001/s7-g6-integration` 当前为 `df758c7667bde51002776999863d73865cb31762`。已含 #153 `51889b7`、#154 `9456b33`、#152 `bcf0709`、#150 `90cdde3`、#151 `c34dfa2`。旧档经新装配进战通过。#153 父树同步仍须检查退出码。#154 将四处残留降至 gdUnit4 的 GdUnitSignals 一处，美术既有 WARN 三条。
- 旧集成全量 933/933、Windows 烟测通过，**Android 未通过**。见集成树 `reports/wave0-df758c76-20261218-182534/`。首次模板解压残留零字节 god1EFA.tmp，已移入证据目录并核齐模板。重试被总线文件自动重写触发 RequireClean，差异已保存并交 #150。旧树已恢复干净。#151 单票曾在事件 (0,6) 烟测偶发失败，复跑通过，原因未证实，若再现查日志、存档及截图。
- 主仓库证据目录 `reports/stage7-g6-takeover/` 保存交接回执、改动备份、`wave0.json`、`audio-key-probe.py`、`android-bus-retry.patch`。两票新证据各在原树 `reports/s7-g6-<编号>/integration-fix/`。主仓库未跟踪的用户补充建议、两组美术参考目录和本交接文档仅供本地使用，不覆盖、不随集成 PR 发布。所有 reports 均不提交。

## 接下来按此顺序执行

1. 独立检查两票新差异、失败反例、干净提交和证据哈希。集成由原 Gemini 工作树接续，最近派发 `ctx_991deeaae6ea`。先核祖先和预期合并树，再集成两笔修订。更新主仓库证据目录 `wave0.json` 各票 head 为实际完整 SHA。不要混用旧候选证据。
2. 依据 `code-review` 重做 Standards 和 Spec 两轴，重点复核上述阻断。主仓库的 `review-wave0.py` 旧配置含 GPT，先检查路由，优先 Gemini 4 Hydrogen High 与 DeepSeek Flash High。新派发经 `scripts/hooks/dispatch_worker.py`，写明完整基线、范围、命令、证据和三次失败或振荡熔断条件，核实开工回执。每票独立 Orca 树，TDD 红绿重构。
3. 用 `pixelgame-stage-closeout` 核验候选。主仓库证据目录的 `wave0-verify.py` 从集成树执行，参数依次为集成 HEAD 和五票完整 SHA。先审脚本，再跑全量、evidence_guard、归档/API/字库/美术/音频、源码烟测、Windows 与 Android 干净导出及实包检查。Godot 为 `E:\Godot_4.3\Godot_v4.3-stable_win64_console.exe`，音频隔离在主仓库 `.venv-audio/`。任一失败先定位，修订换 SHA 后重跑。全部通过才推送并建 PR，跟踪 CI。
4. 继续遵循 AGENTS、README、路线图 §3.2 和 §6.6–6.11、派发约定、阶段 7 正式 spec、tickets、ADR 和 GitHub 原生依赖。G1–G5 已完成，不重开访谈。Wave 1 三票合入后须同一候选人工签收，守望者合入前另需实战签收。短卡实战值随 T3 各层补齐。T5-2 按逐角色交图条件另行处理。真机仅在最终先行检查完成后请求，模拟器不能替代。
