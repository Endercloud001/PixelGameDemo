# 复盘｜阶段 1 占位三层 24 节点贯通（#33–#38）

> **证据范围**：主控会话 `31b16415`、`#33`–`#38` 六个 worker 会话记录（`8aa745e9`、`af897f11`、`c7dfd3e6`、`aa273620`、`557032a0`、`eed6b5dc`）、本收口会话记录、真机原始取证 `android_evidence.json`、仓库脚本与 CI 运行日志（[PR #39](https://github.com/Endercloud001/PixelGameDemo/pull/39)、[PR #40](https://github.com/Endercloud001/PixelGameDemo/pull/40)）。
> **改进原则**：优先改造环境与确定性门禁，不靠根指令散文补救；单处权威事实源，避免跨文档状态缓存漂移。

本轮阶段 1 全部 6 张工单最终顺利交付并合入 `main`（34 套件 / 331 用例全过，小米真机 12 场完整战斗最低 `60 FPS`、`TOTAL PSS ≤ 243,620 KB`），但暴露出 **6 类可由环境、门禁或流程结构直接消除的摩擦与返工**：真机截图才发现字体豆腐块、Android 脚本缺包体上限门禁与环境兼容性、真机证据落于隔离 `scratch/` 目录、跨票状态锁需靠多轮审查手补、过时/已收口历史文档仍留在活跃目录导致被误维护，以及主工作区未提交文档导致的合入返工。

---

## P0｜把字体字符覆盖与 Android 包体上限写进确定性门禁

### 1. 字体缺字豆腐块在无头回归全绿后才在真机暴露

- **现象**：`#37` 引入「通关胜利」「货币」「局外」「预览」「阶段」「基线」「耗时」「—」「·」等中文与标点后，无头 330 项测试与 Windows 导出烟测全部绿灯；直到 `#38` 在小米 `22041211AC` 截出通关图才发现大面积豆腐块 `□`，随后不得不追加提交 `c56e90e` 扩展字库到 GB2312 一级（3,755 字）并重跑双端构建。
- **根因**：`assets/fonts/fusion-pixel-*-ui.ttf` 是静态子集字体，但没有任何自动化测试或脚本检查「代码/场景/配置中的 UI 字符是否全部被打包字体覆盖」。
- **改进建议（Automated checks）**：
  - 在 `tests/` 新增字体覆盖单测：遍历 `scripts/`、`scenes/`、`data/` 中的非 ASCII 文本与标点，加载 `UiFont.FONT_10` / `UiFont.FONT_8` 调用 `has_char()` 逐一断言为 `true`，纳入 `scripts/run_tests.ps1` 与 CI，在提交前拦住任何漏字。

### 2. Android 导出缺少 `≤ 55 MB` 硬门禁且校验脚本存在环境脆弱点

- **现象**：`scripts/smoke_windows_export.ps1` 已校验 EXE `≤ 90,000,000` 字节，但 `scripts/export_android.ps1` 与 `scripts/verify_android_apk.ps1` **仅打印 `bytes=...` 而无 `≤ 55,000,000` 字节断言**（`c56e90e` 扩充字库后 APK 升至 `54,283,543` 字节，距 `55 MB` 红线仅余约 `716 KB`）。同时，`verify_android_apk.ps1` 在未预设 `ANDROID_HOME` 时直接抛出异常（需手工翻 `%APPDATA%\Godot\editor_settings-4.3.tres` 找 `E:/Tools/android-sdk`），且脚本末行 `Get-FileHash` 在未自动加载模块的 PowerShell 5.1 会话中报错退出。
- **改进建议（Automated checks）**：
  - 在 `scripts/verify_android_apk.ps1` 加入 `≤ 55,000,000` 字节硬门禁，并与 Windows 一样直接通过 `.NET` `[Security.Cryptography.SHA256]::Create()` 与 `ZipArchive` 输出 **ADR-0002 三口径字节数**（原始产物、下载压缩、未压缩条目总和），移除对 `Get-FileHash` cmdlet 的依赖。
  - 当 `-AndroidSdk` 与 `ANDROID_HOME` 均为空时，由 `verify_android_apk.ps1` 自动回退读取 `%APPDATA%\Godot\editor_settings-4.3.tres` 中的 `export/android/android_sdk_path`。

---

## P1｜规范子代理取证落盘与跨工具可见性

### 3. 真机性能数据与可复用采样脚本留在私有会话 `scratch/`，主控难以直取

- **现象**：`#38` 子代理将真机取证 `android_evidence.json`、自动化脚本 `run_android_24_nodes.py` 及真机截图全部保存在其私有脑区 `brain/f02a4ffb-.../scratch/`，既未进入工作树 `reports/`，也未回写至 `docs/`。后续核查 `#33`～`#38` 完成度时，工作区与仓库内均无任何真机证据，只能通过 `orca agent list` → `orca agent read --limit 100` 翻找旧会话再跨目录读取 `scratch/`。
- **改进建议（Information access）**：
  - 在 `docs/agents/subagent-dispatch.md` 约定：所有真机/构建取证 JSON 与截图必须写入项目内已被忽略的 `reports/<run-id>/`（并由文档/Issue 汇总关键数字），私有 `scratch/` 仅存一次性临时脚本。
  - 将 `run_android_24_nodes.py` 通用化后收编至 `scripts/tools/`，统一支持真机与 MuMu 模拟器坐标映射，并以按钮边缘填充色或状态日志替代按钮居中文字像素判态（本轮在 MuMu 复测时因点击坐标落在白色文字上导致脚本末尾误报失败）。
  - **工具链小坑（`adb` 跨命令掉线）**：同一条命令行内先 `adb connect <host:port>` 再执行 `install` / `shell` / `screencap`；避免在 PowerShell 中用 `>` 重定向 `adb exec-out screencap -p`（会破坏二进制 PNG），改用文件 API 或 Python `check_output`。

---

## P1｜把跨票状态机与审查边界固化为矩阵测试与主控职责

### 4. `RunState` 跨阶段漏洞靠多轮审查发现，且 worker 与主控审查职责存在空转

- **现象**：`#33`、`#35`、`#36`、`#37` 均在首次 `worker_done` 后才由审查或复核揪出状态机边界漏洞（例如 `#33` 领奖后可再次 `begin_battle()` 刷货币、`#35` 双击「免费离开」误入下一节点与跨节点购买、`#36` 纯 `RunState` 跳过未结算节点与旧快照兼容、`#37` 保留 `allow_selection=false` 保护）。此外，`#34`/`#35`/`#36`/`#37` 的 worker 均受限于禁止嵌套派发子代理，只能在汇报中重复声明「未跑双轴 `code-review`」；主控 `31b16415` 派发 `issue37_standards`/`issue37_spec` 时也均触发了失败。
- **改进建议（Coding standards & Automated checks）**：
  - 在 `tests/test_run_state.gd` 增设**「阶段 × 动作」矩阵测试**：遍历所有节点阶段（未开局、待选、战斗中、待领契约、商店/休息/事件选项中、重选武器中、已通关、已败北），逐一断言所有非法方法调用均返回 `false`、状态字段零变动、`changed` 零触发，把状态机不变量从「审查员逐行盯」下沉为永久回归门禁。
  - 明确分工：worker 只交付实现、TDD 与单/集成测试证据，不承担且无需在汇报中复述「未跑双轴审查」；统一由主控在集成前执行双轴审查或验证矩阵测试。

---

## P1｜将过时与已收口文档迁入 `docs/archived/` 并设为只读，消除「僵尸文档」误维护

### 5. `game_development_roadmap.md` 确立新主线后，已被取代或已关单的历史文档仍停留在活跃目录且被重复改写

- **现象**：在 `game_development_roadmap.md` 确立后，本会话接到「根据当前项目实施情况和远端情况更新相关文档」指令时，不仅更新了 `README.md` 与路线图，还继续修改了已失去维护价值的四份阶段性/历史文档：`minimal_bootup_plan.md`（切片 1 启动计划，已完成）、`vertical_slice_3_plan.md`（已被路线图取代的未授权草稿）、以及已通过 PR #39 完成并关闭全部 Issue 的 `stage-1-placeholder-run.spec.md` 与 `stage-1-placeholder-run.tickets.md`。
- **根因（Navigation & No-ops / Sediment）**：
  1. **目录与生命周期脱节**：`README.md` 已定义 `docs/archived/ | 已废弃但保留追溯的文档`，但已完成或被取代的计划、规格、工单映射仍留在 `docs/plans/` 与 `docs/specs_and_tickets/`，且无统一的只读冻结标记或归档迁移。
  2. **活跃入口仍在引流**：`README.md` 与 `game_development_roadmap.md` 正文仍保留指向 `minimal_bootup_plan.md`、`vertical_slice_3_plan.md` 的链接；Agent 通过 `rg` 搜到「暂未实施」「尚未进入新的 spec」等旧状态词时，无法区分「冻结的历史快照（应只读）」和「当前活文档（应维护）」。
  3. **本地文档重复缓存 tracker 状态**：`README.md` 虽写明 `docs/specs_and_tickets/`「当前任务进度以 issue tracker 为准」，但本地 `.spec.md` 与 `.tickets.md` 仍内嵌大量状态字段与勾选框，导致每次远程合入或关单后都会诱发一轮「把 GitHub 状态抄回本地 Markdown」的冗余编辑（`PR #40`）。
- **改进建议（Navigation & Automated checks）**：
  - **建立物理分层与归档收口动作**：明确区分**长期活文档**（`README.md`、`GLOSSARY.md`、`docs/ADRs/`、`docs/plans/basic_idea.md`、`docs/plans/game_development_roadmap.md`、`docs/plans/tech_tree_v1.md`）与**一次性阶段快照**（`minimal_bootup_plan.md`、`vertical_slice_2_plan.md`、`vertical_slice_3_plan.md`、`vertical-slice-1.*`、已关单的 `stage-1-placeholder-run.*`）。阶段关单或被新路线取代时，直接 `git mv` 迁入 `docs/archived/`（如 `docs/archived/vs1-vs2/`、`docs/archived/stage-1/`），并从 `README.md` 的「当前状态」入口清单中移除。
  - **冻结目录只读守卫**：对标 `docs/created_by_human/`，明确 `docs/archived/` 默认只读冻结——常规「更新相关文档」任务不修改已归档文件；可在 `.githooks/pre-commit` 或 CI 加一条轻量检查，拦截对 `docs/archived/` 已有文件的非重命名（非 `R`）正文编辑（或要求显式豁免），从机制上杜绝维护过期文档。
  - **阶段内 spec/tickets 收口即冻结**：新阶段（如阶段 2）的 `.spec.md` 与 `.tickets.md` 在发布 Issue 后仅作发布快照或只在阶段收口时迁入 `docs/archived/`，实时进度与验收报告只保留在 GitHub Issue / PR（单一真相源），不再双向回写勾选框。

---

## P2｜消除文档状态缓存重复与「未提交规格 + 独立工作树」分裂

### 6. 阶段 1 文档停留在 `main` 未提交，且多份文档重复缓存同一状态导致二次 PR 同步

- **现象**：
  1. `stage-1-placeholder-run.spec.md`、`.tickets.md`、`game_development_roadmap.md` 等 10 份文件在 `#33`–`#38` 施工期间一直作为未提交改动挂在主工作区 `main`，导致 6 个并行 worktree 均不含最新规格，最后需在收口时人工搬运至 `stage1-integration` 并清理还原 `main`。
  2. 「暂未实施 / 已完成 / 入口说明 / 包体数字」同时散落在 `README.md`、`spec.md`、`tickets.md`、`game_development_roadmap.md`、`minimal_bootup_plan.md` 与 `vertical_slice_3_plan.md` 6 处。PR #39 合入后，因远端 CI 与 Issue 关闭状态滞后，又不得不单开 [PR #40](https://github.com/Endercloud001/PixelGameDemo/pull/40) 再同步一次文档。
- **改进建议（Navigation & Writing-for-agents）**：
  - **先入库规格再切开发 worktree**：`G5` 确认发布 Issue 前先把规格与路线图更新提交合并到 `main`，确保每个实施 worktree 从同一包含最新规格的基线切出。
  - **单一事实源与去缓存**：`README.md` 与 `game_development_roadmap.md` 仅保留指向当前活跃阶段主文档与 GitHub Issue/PR 的稳定指针，不再跨文件复写静态用例数、字节数或阶段中转状态词。

---

## 建议行动清单（供阶段 2 启动前优先落地）

| 优先级 | 事项 | 落点 | 消除的返工类型 |
| --- | --- | --- | --- |
| **P0** | 新增 UI 字体全字符 `has_char()` 覆盖测试 | `tests/` + `scripts/run_tests.ps1` | 字体缺字到真机截图才暴露 |
| **P0** | 为 Android 校验补充 `≤ 55 MB` 门禁、三口径统计与内置 SHA-256 / SDK 自动回退 | `scripts/verify_android_apk.ps1` | 超包体阈值无告警、PS 5.1 脚本报错 |
| **P1** | 规范真机取证落盘 `reports/` 并收编可复用真机测试脚本 | `docs/agents/subagent-dispatch.md` + `scripts/tools/` | 主控跨对话翻找 `scratch/` |
| **P1** | 补全 `RunState`「阶段 × 动作」矩阵参数化测试并清晰划分 worker/主控审查职责 | `tests/test_run_state.gd` + `docs/agents/subagent-dispatch.md` | 跨票遗漏状态锁、重复汇报噪音 |
| **P1** | 将已过时/已收口文档迁入 `docs/archived/`，清理 `README.md` 过期指针，并为 `docs/archived/` 增加只读拦截 | `docs/archived/` + `README.md` + `.githooks/`/CI | Agent 反复修改已废弃草稿与历史快照 |
| **P2** | 阶段启动先合入文档 PR 再开工作树；收缩跨文件状态缓存为单点指针 | 协作流程 + `README.md` / `docs/plans/` | 合并前搬运未提交文档、收口二次开 PR |
