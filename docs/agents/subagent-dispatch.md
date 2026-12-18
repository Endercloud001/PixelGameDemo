# 子代理派发约定

## 选路由

架构和手感参数的取舍由主控决定。Claude 自定义子代理按下表显式填写 `model` 和 `effort`，在 `description` 开头标注 `[model/effort]` 供回看日志。

| 任务 | `model` | `effort` |
|---|---|---|
| 技术调研、方案撰写、规格、工单、实现 | `sonnet` | `medium` |
| 文件整理、格式化 | `haiku` | `low` |

Orca 按目标客户端支持的值和任务指定的配置选模型。支持模型与推理强度选择的新 worker 走 [README 的派发校验入口](../../README.md#派发校验)。项目校验检查显式参数是否为空，路由由主控核对。

### 用户直接交互式子代理

`/grill`（含 `/grilling`、`/grill-with-docs`）由主控派发独立子代理，保留会话供用户进入（Orca 可用 `--keep-open`）。用户直接在子代理会话完成问答。访谈结束后，主控取回纪要或结论文档，用户回到主会话继续后续闸门。见[路线图 §3.2](../plans/game_development_roadmap.md#32-每个阶段都要过的闸门)。

## 写任务

每次只派一个可验收的目标，最多列三项并列工作。首段说明任务在游戏项目中的实际用途，注明基线、工作树、改动范围、产出路径和验证命令。描述玩法时沿用规格与术语表的用词。

Orca 返回 `ready` 后，由 worker 开工时报告任务 ID、实际模型及推理强度、工作树路径和分支。任务涉及运行、测试或导出时带上实际 Godot 版本。主控收到报告并确认任务正文已送达后，再把任务视为开工。

切开发 worktree 前先确认规格已入库：`G5` 确认并发布 Issue 前，先把本阶段规格与路线图 PR 合入 `main`，让所有实施 worktree 从同一含最新规格的基线切出（见[路线图 §3.2](../plans/game_development_roadmap.md)）。

## 试错熔断与数值寻优契约

- 涉及反复修复或数值寻优的派发正文必须写明 `Iteration Budget`，与默认上限取更紧者。同一问题连续三次假设修复失败即熔断，禁止第四次。出现「修 A 坏 B，修 B 又坏 A」的耦合振荡时立即熔断。停手交接最后一次可复现命令、输入、原始退出码和证据路径，由主控决定复审哪条前提。
- 多约束数值寻优先写最小可复跑的本地确定性搜索脚本。让 CPU 批量执行约 50 组候选，可用网格扫描、坐标下降或敏感度分析。记录候选空间、种子、基线、可行解、失败项和敏感度。禁止用 LLM 手工扫描参数。
- Phase 1 先做 2–5 秒定向或低样本紧反馈，例如 `--only-failing`。预先定义安全缓冲带，例如验收 `0.90–1.10`、筛查 `0.93–1.07`。全部约束通过缓冲带后固定候选，仅执行一次慢速全量验收。
- 新增同类模拟器或压测工具默认紧凑输出，提供 `--compact` 和失败项视图。标准输出少于 10 行，仅展示越界项和聚合结果。全量证据写入 `reports/<run-id>/`。

## 基线与恢复契约

- 合入 PR 后，调用方负责在本地父工作树串行执行同步与派发。等 `git pull` 或 `git reset` 以退出码 `0` 结束，再从该树创建 `new-child`。在 Windows PowerShell 和 pwsh 中，紧跟 Git 命令检查退出码（`$taskId` 为已登记的任务 ID）。

  ```powershell
  git pull --ff-only
  if ($LASTEXITCODE -ne 0) { throw "父工作树同步失败，Git 退出码 $LASTEXITCODE" }
  python -B scripts/hooks/dispatch_worker.py --agent codex --model gpt-6.2-sol --effort medium -- --task $taskId --worktree new-child
  ```

- `dispatch_worker.py` 仅在从本地父树创建 `new-child` 时，用 `git rev-parse --path-format=absolute --git-path index` 定位当前父树的索引（含 linked worktree）。入口只能检测当下的锁，锁不存在不能证明同步成功。若对应的 `.lock` 存在，入口以退出码 `2` 报出路径，不启动 Orca。等持锁进程正常结束，确认同步成功后重跑，不手动删除锁。无法定位索引时同样拒绝创建。
- `new-top-level` 没有父树，还可指定另一仓库。顶层或异仓派发不在本地父树检查范围内，调用方须在实际目标仓库串行核验同步结果和索引锁，再派发。不得用当前仓库的索引代替目标索引，也不得借此绕过本项目的 `new-child` 流程。
- 派发前把目标 ref 解析为完整 40 位 SHA（`git rev-parse '<ref>^{commit}'`），不把 `main`、`origin/main` 或已删除工作树路径当基线。
- 回执后校验新树 `HEAD` 等于记录的基线 SHA，并记录 local/remote ref 差异：本地 `main` 领先 `origin/main` 时，派发记录必须写明起点是哪一个 SHA。
- 派发记录至少保留 task/dispatch、精确 workspace 标识、实际模型及 effort、基线 SHA、当前 HEAD、未提交文件与最近证据路径。
- `ready` 只表示派发状态，不等于开工或完成；以 worker 回执核对上述字段后才视为开工。
- 恢复分类：参数错误先修参数（不误当余额不足切模型）；余额不足先停旧 worker，再按本会话已授权顺序在同一工作树接续；选择器失效先核对精确 workspace/selector 后重试；传输失败先核查 `worker-list`/`request-show` 并保持 `--spec-file` 不变，避免新建重复实现树。对应校验见 `scripts/tools/evidence_guard.py`。
- 接续失败派发时，包装入口传 `--task <原 task_id> --retry-of <原 dispatch_id>`，Orca 据原派发恢复工作树。包装入口会拒绝同时指定 `--worktree` 或工作树创建参数。传输未知且 Orca 已给请求 ID 时，按 Orca 的回执使用 `--retry-request` 重放同一请求。

## 原型指针

- 原型交付以分支、提交 SHA 和入口场景为主指针，例如 `origin/prototype/d5-bow@17c5c6b` 与 `origin/prototype/d5-bow:docs/prototypes/d5_bow_findings.md`；工作树路径只作本机快捷入口，删除后仍能从远端分支找回。
- 原型分支未合入主线时，回报必须写明 `merged_into_mainline=false`，不能把原型记为已交付主线功能；`check_prototype_pointer` 负责核验分支指针、文档可读性与合入状态。

## 只读评审与取证交接

- 派发只读评审前先核验评审员能读取工作树与 `gh`；失败时明确转入带 base/head SHA 的 diff、文件快照与 Issue 快照审查，并在回报注明来源 SHA。
- 释放工作树前由主控核验 `reports/<run-id>/` 关键证据可读，并保留必要报告到主工作区可追溯位置。
- PR 的 `review-snapshot-attempt-*` 产物包含实测合并候选的 diff、源码快照、base/head 和测试证据。需要补 Issue 快照或转移 worker 报告时，在主工作区运行 `python -B scripts/tools/evidence_guard.py --review-base <完整 SHA> --review-head <完整 SHA> --review-output reports/<交接目录> --attachment <Issue 快照或报告路径>`。逐个用 `--attachment` 添加验收文件。路径缺失、不可读或重名会阻止发布交接目录。评审记录引用 `review.json` 的 base/head，冲突解决后重新生成。
- 测试证据绑定被测提交：`scripts/run_tests.ps1` 结束时写 `reports/<runName>/test_manifest.json`（UTF-8 无 BOM），字段含 `schema_version`、`commit_sha`、`tree_sha`、`worktree_clean`、`scope`、`godot_version`、`junit_path`、`junit_sha256`、`junit_suites/tests/failures/errors/skipped`、`import_exit`、`test_exit`、`entry_exit`。组包时加 `--test-manifest <清单路径>`：`evidence_guard.py` 会复算 JUnit SHA-256 与计数，并要求清单属于候选 head、`worktree_clean=true`、`scope="full"`、三项退出码为零且 JUnit 有正用例、0 失败/错误。旧报告、脏工作树或 `-Suite` 局部套件的结果只能作诊断附件（`--allow-dirty` / `--allow-partial` 仅用于诊断），不得作为合并证据。
- 不同 `installed_apk_sha256` 的设备成绩不得混算；设备、采样源、完整秒数量、警告列表与门禁结论必须随汇总保留。
- 采样源分列：`Godot RenderingServer.frame_post_draw` 与 `surfaceflinger_fps` 不得合并；空 `surfaceflinger_fps` 或只有 `refresh_ns` 的记录保持空值，不换算成实测 FPS。
- 测试门禁分栏记录资源导入/进程退出诊断（`native_exit`）与 JUnit 失败数：非零诊断不隐去，退出码 0 的 JUnit 报告不因诊断失败被改写。

## 取证落盘

所有真机、性能与构建取证（JSON、日志、截图、JUnit）必须写入项目内已被忽略的 `reports/<run-id>/`，例如 `reports/android-20261207T120000Z/`、`reports/test-*`。`reports/` 已在 `.gitignore` 中：原始证据不提交，关键数字在收口文档或对应 Issue/PR 中汇总，文件本身留在工作树供复核。

- 私有 `scratch/` 与私有脑区目录只存放一次性临时脚本或草稿，不得作为唯一证据位置；主控必须能在工作树直接读取证据。
- 真机 24 节点与性能取证的收编脚本是 `scripts/tools/run_android_24_nodes.py`，默认写入 `reports/android-<UTC 时间戳>/`，产出 `android_evidence.json`、`run.log` 与截图。
- 回报引用证据时写工作树相对路径，如 `reports/android-20261207T120000Z/android_evidence.json`。

## adb 与二进制流

- `adb` 连接跨命令可能掉线：同一条命令行内先 `adb connect <host:port>` 再执行 `install`/`shell`/`screencap`，或统一用 `adb -s <serial>` 固定目标。收编脚本的 `--connect` 在采样前连接，后续命令复用 `-s <target>`。
- 禁止在 PowerShell 中用 `>` 重定向 `adb exec-out screencap -p`，重定向会破坏二进制 PNG；改用文件 API 或 Python `subprocess.check_output` 直接取字节。raw `screencap` 的头部偏移要按实际 `(screen_w, screen_h)` 动态计算，不写死分辨率。
- 真机 24 节点脚本已收编于 `scripts/tools/run_android_24_nodes.py`；分辨率解析、整数缩放映射、按钮边缘像素判态与 FPS 分桶等纯函数由离线单测 `scripts/tools/test_run_android_24_nodes.py` 覆盖，不需要连接真实设备。

## 验收回报

worker 只交付实现、TDD 与单元和集成测试证据。`worker_done` 只填以下 5 项，总长不超过 25 行，过程细节写入产出文件。

1. **产出**列文件路径与行数，有提交时附 SHA。
2. **结论**最多五条，每条一行。
3. **需拍板**最多三条，每条附推荐项。
4. **风险或阻塞**为空时填「无」。
5. **验证证据**列实际命令、原始退出码或关键输出；有 JUnit、日志或截图时附 `reports/<run-id>/` 下的相对路径。

主控先读产出文件的前 30 行与回报点名的章节，再按验收缺口检查差异和证据。集成前，主控独立复核干净检出和发布候选，统一执行双轴 `code-review`（Standards + Spec）与「阶段 × 动作」矩阵回归，发现问题时决定回退或追加派发。
