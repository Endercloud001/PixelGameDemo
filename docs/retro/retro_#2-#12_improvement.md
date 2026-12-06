# 复盘｜PixelGameDemo #2–#12

这轮最值得先改的是**发布门禁（干净检出验证与打包产物烟测）和本地环境卫生**。#12 已通过人工试玩，但 #2、#3 的首次交付各漏掉了全新检出才能暴露的问题，最后靠主控拿着干净副本复跑才发现。与此同时，本轮可识别的 C 盘产物已占 **5.38 GiB**，其中同一套 Godot 模板以压缩包、解压目录和安装目录三种形态留存。两件事都属于**基础设施与确定性门禁缺失**，比增加根指令更值得优先处理。

> **改进原则**：改环境优先于改提示词；能用代码、测试或 CI 表达的约束不写成散文；新增常驻文本先用盲法消融证明价值；完成声明以实际命令输出为证。原则来自本轮阅读的 Home Repo `retro`、`writing-for-agents` 技能与 `superpowers` 的 `verification-before-completion`；用户修订稿中提到的外部作者，本轮未能逐一溯源，故不在此坐实署名。

**证据范围**　核对了本主控对话、Orca 中 **11 个子代理的 15 份交付及返工回报**、本机产物、仓库检查入口和 PR #22。11 票均已合并并关闭，#12 有用户人工验收；本轮两次验证的 JUnit 均为 **132 条测试、0 失败**——主工作区是 `reports/report_74/results.xml`，从 `5a5b855` 重放的发布候选 worktree 是 `reports/report_1/results.xml`，两处编号不同，不能混用。Orca 能回读 7 份 Claude transcript 和 1 份不完整的 DeepSeek 终端尾部，其余 7 份 DeepSeek transcript 不可用。因此，本次能追溯各票的交付和复核，无法还原所有子代理逐个文件的读取历史。本文仅作只读复盘，文中的 CI、清理、迁移和实验都是建议。 [PR #22](https://github.com/Endercloud001/PixelGameDemo/pull/22)

---

## P0｜把「干净检出」和「打包产物」纳入门禁

| 已发生的问题 | 首次故障与当前状态 | 尚缺的确定性门禁 |
|---|---|---|
| #2 首次在已有 `.godot` 的目录通过，换全新目录后 gdUnit4 找不到类型；缺少 Godot 时测试脚本退出 `0`。 | **部分已修复。** `scripts/run_tests.ps1` 现在会在 `Get-Command` 找不到 Godot 时 `exit 127`，导入前重置并检查 `$LASTEXITCODE`，测试退出码原样返回。脚本保留 `$PSNativeCommandUseErrorActionPreference = $false`；主控在 PowerShell 5.1 与保持该开关为 `$false` 的 pwsh 7.7 下用 `cmd.exe /d /c 'exit /b 100'` 验证，均能读回 `100`，因此不能假定加 `$ErrorActionPreference = 'Stop'` 就会把正常失败变成异常。现状是真实退出码得以保留；改动配置前需覆盖异常路径并实测。 | 新建一个不含 `.godot`、`build` 的干净副本跑入口：退出 `0` 且 `results.xml` 的 `tests` 属性 **> 0**；把 Godot 移出 `PATH` 时退出 `127`。 |
| #3 首次导出依赖已有的 `build/windows`；补目录后 `scripts/*` 排除规则把玩家控制脚本挡在包外。 | **部分已修复。** `scripts/export_windows.ps1` 已用 `New-Item -Force` 创建 `build/windows`；`export_presets.cfg` 的 `exclude_filter` 现为 `addons/*, tests/*, reports/*, docs/*, .claude/*`，不再排除 `scripts/*`。主控与 worker 已做过一次脚本入包检查与打包演示，但缺的是写入发布门禁的可重复产物断言。 | 在没有 `build/` 的新副本上导出：断言打包产物含玩家/战斗等运行时脚本、不含 `tests/` 与 `reports/`；运行打包演示或实际场景输入，要求退出 `0`。 |
| #10 的 worker 报告 PowerShell 7.7 返回 `127`，主控在同版本、同入口复测成功。 | **无法复现，根因待确认。** `127` 有两个来源：`Get-Command` 找不到 Godot，以及调用后 `$LASTEXITCODE` 为空；两者都表示没有取到进程退出码。主控同版本复测成功，不能据此推断 `PATH` 比其它原因更可能。缺的是能定位差异的环境快照。 | 两个入口脚本开头统一打印环境头：OS、PowerShell 版本、Godot 路径与 `--version`、工作目录、完整命令、退出码，并写入日志。 |

**口径说明**

- **退出码**：PowerShell 用 `$LASTEXITCODE` 取原生命令退出码，每条命令前重置。`0` 成功、`100` 测试失败、`101` 孤儿节点警告、`127` 是脚本在未取到 Godot 退出码时的自定义值（`Get-Command` 缺失或调用后 `$LASTEXITCODE` 为空）。Windows 退出码是 32 位，超出 `Int32` 范围的值在 PowerShell 中可能显示为负数，本项目的这几个值不受影响。
- **测试 stderr**：gdUnit4 在退出清理阶段会向 stderr 写已知警告，测试判据应以**退出码 + JUnit 用例数**为准；stderr 只用于普通 headless 启动检查，二者不要混判。
- **干净检出 ≠ 密封构建**：干净检出指新建一个不含 `.godot/`、`build/` 等本地状态的副本，它仍依赖主机上已安装的 Godot 与导出模板；真正的密封构建要求工具链、模板和依赖都固定且可重建。
- **CI 落地面**：仓库当前没有 `.github/workflows/`，本机也没有启用的 Git pre-commit hook，PR #22 的检查列表为空。新增 `.github/workflows/ci.yml` 后，云端 Runner 天然是干净检出，但**不是**密封构建——仍需在 job 内固定 Godot 4.3.stable 与对应模板，否则会依赖 Runner 的预装状态。

**建议落地顺序**

1. 先在两个入口脚本内加环境头与 JUnit 用例数断言，本地即可验证。
2. 再加两阶段 CI：`Clean-Checkout Test`（全新检出 → 测试 → 退出码与 JUnit 断言）与 `Hermetic Export & Smoke`（固定工具链与模板 → 导出 → 产物断言 → 打包演示退出 `0`）。
3. 验收线：在 PR 上看到两项必需检查；故意制造一次测试失败与一次缺模板，确认流水线变红而不是「0 条测试也绿灯」。

[测试入口](../../scripts/run_tests.ps1) · [导出入口](../../scripts/export_windows.ps1)

---

## P0｜工具链单一事实来源与磁盘回收

**先对齐版本。** 本轮验收用的是 **Godot 4.3.stable**：`project.godot` 的 `config/features` 为 `4.3`，导出模板目录是 `%APPDATA%\Godot\export_templates\4.3.stable`，README 也写明 4.3.stable + gdUnit4 4.3.1。`E:\Godot_v4.5.1-stable_mono_win64` 是另一套 **4.5.1 Mono** 安装（目录 9.1 GiB，还含 `sts2mod`、`ModUploader-win-x64` 等与本项目无关的内容），不是本项目的工具链目录，也不应把临时产物写进去。用户修订稿中该路径被截断（`...win6` 后跟一个游离的 `4`），完整路径如上；把它当作 4.3 工具链目标属于版本混淆。

| 实测位置 | 文件逻辑大小 | 主要内容 |
|---|---:|---|
| C 盘 `%TEMP%\godot-toolchain` | 2.81 GiB | 1.00 GiB 模板压缩包、1.63 GiB 解压目录、4.3 程序及 gdUnit4 临时下载 |
| C 盘 `%APPDATA%\Godot\export_templates\4.3.stable` | 1.63 GiB | 已安装模板，与临时解压副本的文件总大小相同 |
| C 盘其余可识别的本轮临时产物 | 0.94 GiB | 30 个目录及独立文件，含干净检出、导出 EXE、发布 worktree 和日志 |
| **C 盘以上合计** | **5.38 GiB** | 盘点时 C 盘剩余 **39.53 GiB**，E 盘剩余 **279.09 GiB** |
| E 盘项目 `.godot/`、`reports/`、`build/`、`.orca/` | 约 184 MiB（复核时 187 MiB） | 根工作区缓存、报告、试玩包及 Orca 子工作区；复核增量来自 `build/` 重导出 |

这是一次逻辑字节盘点，未包括未识别的临时目录，也未测 NTFS 实际占用。**最大的可控增长项是重复下载、解压和保存 EXE**；每留一份当前 Windows 构建约再增加 80.4 MiB。开发机缓存与玩家收到的 30 MB 包体预算是两件事，分别追踪。

### 工具链、模板与每轮产物的职责

| 对象 | 职责 | 建议位置 | 清理规则 |
|---|---|---|---|
| 工具链（Godot 可执行文件） | 单一版本、只读、可验证 `--version` | 默认保持现状；若确实需要迁到 E 盘，在 E 盘根目录新建与实际版本对应的独立目录，如 `E:/Godot_v4.3-stable`（用户示例 `E:/Godot_v4.3.1` 只是命名样式；本轮验证版本为 4.3.stable） | 只保留一个在用版本；升级时整目录替换 |
| 导出模板 | 必须与引擎版本严格匹配；只保留一份已安装副本 | `%APPDATA%\Godot\export_templates\4.3.stable\`，或在预设中用 `custom_template` 指向固定路径 | 不随每轮清理；`.tpz` 仅在安装失败时保留 |
| 每轮临时产物 | 干净检出、导出 EXE、日志、JUnit | 项目内已被忽略的目录，如 `build/` 或 `reports/` 下按运行编号建子目录 | 保留最近 N 轮、最后一份可试玩构建与必要的失败证据；实际清理另行执行 |

除工具链本身外，新增文件与变更尽量留在项目目录内。Godot 是否接受目录联接/符号链接指向 E 盘，本轮未验证；若迁移，先做一次安装 + 导出验证再落地。模板位置以 Godot 实际读取为准，不能只把文件复制到自选目录就认为生效。

### 清理前提与顺序

1. **先查活跃工作区**：`git worktree list` 当前有 4 条登记——`main`、C 盘临时目录下的 `release/vertical-slice-1-core`，以及 `.orca/workspaces` 下的 `issue-3-windows-export`、`issue-6-camera`；同时确认 Orca 会话状态。直接删目录会留下 Git 记录。
2. **再处理唯一副本（若决定迁移）**：4.3 的可执行文件目前只存在于 `%TEMP%\godot-toolchain`，模板只有 `%APPDATA%` 一份。若迁到 `E:/Godot_v4.3-stable`，先复制并验证一次测试与导出；若暂不迁移，保持原位置。无论哪种，删任何临时副本前都要确认已有可用副本，否则会失去唯一的 4.3 工具链。本轮不执行迁移或清理。
3. **最后删可重建副本**：`Godot_v4.3-stable_export_templates.tpz`（1.00 GiB）、`tpl-extract`、重复的 `godot.zip` 与 `gdunit4.tar.gz`。
4. 删除已登记 worktree 用 `git worktree remove`；若已手动删目录，再用 `git worktree prune` 清元数据。

验收线：用不含 `.godot`、`build/` 的新副本完成一次「测试 → 导出 → 打包演示退出 `0`」；若迁移工具链，到位后再复跑同一流程。

---

## P1｜单票留证据、整批发布，并建立派发握手

| 环节 | 谁做 | 产出 | 容易混淆的地方 |
|---|---|---|---|
| 单票完成 | worker | 批次分支上的本地提交 + Issue comment（行为、实际命令与输出、证据路径） | comment 是证据记录，**不等于**验收通过，也不等于已交付 |
| 批次集成 | 主控 | 批次分支与一份试玩候选 | 候选构建**不等于**发布批准 |
| 试玩 | 用户 | 按临时测试说明给出通过/不通过 | — |
| 发布批准 | 用户 | 明确「通过」+ 构建标识 | GitHub comment 或 CI 绿灯都不能替代 |
| 合并 | 主控 | PR 合并进 `main` | 合并前不关票 |
| 关票 | 主控 | 合并后补 PR 链接、逐票关闭 | 不在 comment 时关票 |

- **分支节奏**：常规批次统一从远程 `origin/main` 切出批次分支（如 `batch/vs1-tickets-2-12`），只通过批次分支合入 `main`；紧急 hotfix 作为显式例外。#2、#3 曾单独直接发布，导致本地与远程出现三条内容相同、SHA 不同的提交，后来需重放 #4–#12 才得到干净 PR。批次内依赖由主控按**已验证的本地提交**推进，GitHub 的依赖边保留原义。
- **派发握手**：Orca 的 `ready` 只是会话/进程就绪，不是执行证据。#5 拿到 `ready` 回执时，实际规格还留在 DeepSeek 草稿区。子代理开工后应先回报一条结构化启动心跳（`task_id`、实际模型、引擎版本、worktree 路径、分支名），主控看到心跳且草稿为空才视为进入 `working`；完成时以退出码、JUnit 与证据路径落盘。主控重点复核干净环境、跨票组合和发布候选，减少每个 worker 与主控全量复述的成本。 [Issue 工作约定](../agents/issue-tracker.md)

---

## P1｜人工测试说明：随构建临时交付，不入库

**先区分现有能力与拟议功能。** 当前 `F2` 只切换判定框叠加（`scripts/debug/hitbox_overlay.gd`）：青色受击框、橙色攻击框，只在有效帧显示；它**不显示构建信息**。导出时写 `BUILD_INFO.txt`、在叠加层显示 Git SHA/构建时间/Godot 版本，是新增功能，需单独实现并测试，不能当作本轮已有行为写进验收步骤。

准备交付人工测试时，可临时在项目 `docs/` 下新建一份仅用于本次测试的说明性 `.md`（如 `docs/manual-test-<build>.md`），写明构建版本、操作步骤、预期和失败记录方式，并与同一份构建一起交付。人工测试结束且确认结果后，可在进入 Git 暂存或提交阶段时删除这份临时说明。正式需求、复盘与长期文档仍按项目约定维护。随构建交付时记录**构建 SHA、平台、构建链接、操作步骤、预期、实测、通过或不通过**。

| 用例 | 操作与预期 |
|---|---|
| 启动与缩放 | 双击 EXE 直接进房。默认客户区 960×540，放大后像素边缘清晰。 |
| 移动与镜头 | 方向键或 A/D 起步、松手、反向，再横穿房间。墙能挡住角色，镜头只水平跟随，两端不露白。 |
| 跳跃手感 | 空格短按与长按各一次，高度应明显不同。走出平台边缘立即按空格，再故意晚一点按，比较两次结果。精确帧边界看自动测试。 |
| 挥砍与判定 | 用 J 或鼠标左键挥砍，后摇中再按一次。F2 打开叠加，核对青色受击框与橙色攻击框、转身后的镜像；若该构建已包含构建标识，再核对画面中的 SHA。 |
| 接触与退场 | 等敌人停步，再主动靠近。接触扣一格并触发闪烁和击退。与敌人拉开距离后挥三剑，前两剑闪白，第三剑进入灰度淡出并退场。 |

失败记录带构建 SHA、复现输入、截图或发生时间；这样用户报告「第三剑没打中」时，主控能区分按键、距离、构建版本和实际结算问题。 [现有运行说明](../../README.md)

---

## P2｜先消除不可移植配置，再做实证指令消融

**入库边界**：源码、测试、导出预设、CI 与长期文档入库。单轮人工测试说明作为临时交付文件，不纳入提交，测试结果确认后可删除。`build/`、`reports/`、`.godot/` 已被 `.gitignore` 覆盖，`.orca/` 仍是未跟踪项，可按项目约定加入忽略。构建、JUnit、截图、Godot 缓存与 Orca 运行状态优先放在项目内的忽略目录。

**可移植入口**：`.claude/settings.json` 的 hook 仍写有本机 `E:/...` 绝对路径，且只匹配 Claude 的 `Agent` 工具；本轮实际使用的是 Orca 派发，完全绕过了它。优先改为相对路径或环境变量，并把核心校验下沉到与具体 Agent 工具无关的 CLI 包装脚本、Git hook 与 CI，让 Claude 与 DeepSeek/Orca 受同一套确定性门禁约束。 [项目指令](../../AGENTS.md) · [派发配置](../../.claude/settings.json)

### 现状清单

下表覆盖 `f84bc4d` 中项目自有的文档、指令和对应检查入口，共 **36 项、308,546 字节**（按 Git blob 大小计，不含图片、空占位、第三方依赖与运行产物）。分类是**拟议处置**，混合文档按内容拆分迁移。

| 类别 | 文件与字节 |
|---|---|
| **先转为代码或类型，再删重复说明** | `docs/agents/domain.md` 2,467、`docs/agents/issue-tracker.md` 2,206、`docs/agents/triage-labels.md` 1,057、`.claude/skills/subagent-dispatch/SKILL.md` 2,817、`docs/specs_and_tickets/vertical-slice-1.tickets.md` 3,939。域路径可由根指针表达，标签、依赖编号和回报结构可由配置、类型或脚本表达。 |
| **可由机制强制** | `.editorconfig` 151、`.gitattributes` 313、`.gitignore` 469、`.claude/settings.json` 295、`project.godot` 3,537、`export_presets.cfg` 1,476、`scripts/hooks/require_agent_params.py` 1,472、`scripts/run_tests.ps1` 1,564、`scripts/export_windows.ps1` 1,080、`scripts/sync_issue_deps.py` 3,159、`docs/specs_and_tickets/vertical-slice-1.tickets.json` 2,224。现有入口和数据优先复用。 |
| **保留简明判断与查阅入口** | `AGENTS.md` 2,241、`README.md` 3,963、`GLOSSARY.md` 8,385、`docs/ADRs/0001-engine-choice.md` 3,108、`docs/plans/basic_idea.md` 13,801、`minimal_bootup_plan.md` 7,807、`tech_tree_v1.md` 3,759、`docs/specs_and_tickets/vertical-slice-1.spec.md` 40,649。把已变成测试的重复约束从根指令迁出，保留设计理由、术语和入口。 |
| **保留按需证据与历史** | `docs/grilling/2026-12-04-grilling-session.md` 27,666、`docs/handoff/handoff-vertical-slice-1.md` 6,179、`docs/archived/retro-agent-collaboration.md` 9,281、`docs/retro/retro_agent_improvement.md` 10,108。旧交接仍写着「仓库只有文档」，应作为当时快照索引，当前进度以 tracker 为准。 |
| **保留按需调研** | `docs/research/` 下 `art_pipeline_survey.md` 25,460、`economy_system_plan.md` 18,277、`enemy_families_survey.md` 20,321、`engine_and_tech_survey.md` 25,680、`events_and_minigames_survey.md` 13,094、`shop_and_rest_survey.md` 13,586、`weapon_swap_build_carryover.md` 12,182、`web_build_cost_survey.md` 14,773。 |

仓库外另测得全局 Codex `AGENTS.md` **1,893 字节**、Claude `CLAUDE.md` **5,230 字节**；本轮涉及的 Home Repo 技能文件共 6 份（`orchestration` 4,350、`pr` 4,169、`verification-before-completion` 4,163、`dispatching-parallel-agents` 6,553、`retro` 4,369、`writing-for-agents` 10,967 字节）。**字节数衡量文件体积，真正的上下文成本要按实际注入和打开情况测**；例如全局指令里的命令过滤速查表是否被加载，现有日志无法证明它影响了这批工单。

### 盲法消融预注册草案

1. **选两项真实任务。** 复做 #3 的干净检出导出（隐藏检查覆盖输出目录缺失、运行时脚本随包、打包演示退出 `0`）与 #8 的跳跃输入预存（隐藏检查覆盖落地前第 8/9 帧、着地当帧起跳、同一次按下只消费一次）。两题都能区分「表面完成」和「正常入口可用」。
2. **固定实验条件。** 2 道题 × 3 个条件 × 3 次重复 = **18 次**。A 为完整指令与技能，B 只给域指令，C 只给最小根指令且零技能。历史成果、现成补丁和上一轮会话在所有条件下同样隔离；除待测文本外，冻结任务说明、模型、推理强度、时间预算、工具、依赖和工作区初始内容，随机运行顺序。
3. **先登记评分与淘汰规则。** 每次满分 10：自动行为检查 8 分，独立盲评的维护性 2 分；关键验收失败则该次最高 4 分。**硬失败直接淘汰**：任一条件在同一道题的 3 次重复中全部触发同一关键失败，则不论中位数一律出局。较大文本集只有在相对更小条件的汇总中位数**至少高 2 分**、且两题均无回退时才保留；先比 C 与 B，再让 A 与胜出者比较，避免先看分再改阈值。
4. **审计曝光，再动文字。** 记录每份材料是**自动注入、实际打开、仅存在，还是无法确认**。独立评估者只收到匿名成果文件，去掉分支名、SHA 和暴露实验组的注释，用相同隐藏测试评分。汇总时列出从未打开的候选文件、造成正负影响的文字和重复错误；重复错误转入测试或 lint。
5. **删除范围要收窄。** 淘汰对象是**常驻指令与技能**；`docs/archived/`、交接、规格、调研和访谈记录属于按需参考，保留链接与历史价值，不进入本轮删除清单。

**这一轮最适合作为回归样本的错误**是 #3 那条 `scripts/*`：它让导出命令返回成功，EXE 也能打开，却把玩家控制从包里剔掉。让打包后的 EXE 在发布前真正走一步，比在 `AGENTS.md` 再写一条「确认运行时资源已打包」更能挡住同类问题。

<details>
<summary>附录：指令审计与盲法消融提示词（用户修订稿附录，外部出处本轮未复核）</summary>

```text
Audit all unstructured agent-facing text in this repo (AGENTS.md, skills, cursor rules, architecture/spec markdown docs) and replace as much of it as possible with executable code, types, lints, and tests. Then prove empirically what text actually earns its context window.

1. Inventory: list every doc, rule, and skill file, its byte size, and classify each claim into:
  - Restates code or types (delete)
  - Mechanically enforceable (convert into a linter, compiler check, typed API, or test, then delete the prose)
  - Irreducible judgment call (candidate to keep, only if concise)

2. Prune and enforce: move enforceable rules into CI/lints/tests first, delete the dead prose, and shrink root instructions to only what automated checks cannot catch.

3. Run a blinded ablation eval before keeping any remaining instructions/skills:
  - Pick 1 to 2 representative real tasks from this repo with an objective rubric and stress tests.
  - Pre-register a prune rule before running (for example: drop the larger text set unless its median beats the smaller set by at least 2 points).
  - Run 3 fresh isolated replicates per condition on clean commits that differ ONLY in the text under test:
    - A: full current instructions/skills
    - B: domain-only instructions
    - C: minimal root instructions only (0 skills/extra docs)
  - Audit transcripts for leaks (verify which files were actually opened vs just sitting in the system prompt).
  - Grade blinded diffs + built artifacts only (strip branch names, SHAs, and notes) using a separate judge model + automated probe tests.

4. Report the scorecard, which docs/skills were never opened, where extra text hurt or helped, and delete everything that fails the pre-registered prune rule. Turn any recurring failure modes into tests or lints, not new prose.
```

</details>
