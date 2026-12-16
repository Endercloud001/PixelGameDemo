# 阶段收口交接（G7–G8）

本文件是 `pixelgame-stage-closeout` 的唯一流程正文；`.agents/skills/pixelgame-stage-closeout/SKILL.md` 与 `.claude/skills/pixelgame-stage-closeout/SKILL.md` 只做薄入口，不复制本文件正文。

闸门的定义与通过条件以[路线图 §3.2](../../plans/game_development_roadmap.md#32-每个阶段都要过的闸门)为准。确定性判断由脚本承担：`scripts/tools/evidence_guard.py` 做基线解析、清单校验与评审组包，`scripts/hooks/check_archived_readonly.py` 做归档只读守卫。候选 SHA、清单路径、Issue 号一律按运行输入解析，不写死。

## 1. 运行输入

| 占位 | 含义 | 来源 |
| --- | --- | --- |
| `<候选 SHA>` | 40 位候选提交 | `git rev-parse '<候选 ref>^{commit}'` |
| `<清单路径>` | `run_tests.ps1` 写出的 `test_manifest.json` | `reports/test-*` |
| `<评审输出目录>` | 主控持有的快照交接目录 | `reports/<run-id>/review-<候选短 SHA>/` |
| `<base SHA>` | 候选的合入基线 | `git merge-base <目标基线 ref> <候选 SHA>` |
| `<PR 号>`、`<Issue 号>` | 本次验收的 PR 与纳入范围的 Issue | `gh` |
| `<证据目录>` | 本次收口证据目录 | `reports/<run-id>/` |

## 2. 执行顺序

### C1 冻结候选

```powershell
git rev-parse '<候选 ref>^{commit}'
git rev-parse HEAD
git status --short
```

完成判据：候选为 40 位；`HEAD` 与候选一致；`git status --short` 为空。脏工作树只能作诊断，不得当合并证据。三项写入 `<证据目录>/closeout.md`。

### C2 测试清单校验（硬停点）

```powershell
python -B scripts/tools/evidence_guard.py --verify-manifest <清单路径> --expected-head <候选 SHA>
```

- 退出 0 且输出 `测试门禁：PASS` 才继续。
- 退出非零即停。脚本会区分并报出：旧 SHA（清单 `commit_sha` 与候选不符）、局部套件（`scope` 不是 `full`）、脏工作树（`worktree_clean` 不是 true）、非零退出码（`import_exit`/`test_exit`/`entry_exit`）、JUnit 哈希或计数不符。任一项都不得放行合并或关单。
- `--allow-dirty` 与 `--allow-partial` 只用于诊断，标记过的清单不得作为合并证据。
- 清单由 `scripts/run_tests.ps1` 在测试结束时写出；旧报告或缺少被测提交身份的 JUnit 只能作诊断。

### C3 双轴评审与组包（硬停点）

```powershell
python -B scripts/tools/evidence_guard.py --review-base <base SHA> --review-head <候选 SHA> --review-output <评审输出目录> --test-manifest <清单路径> --attachment <Issue 快照或验收报告>
```

- `--test-manifest` 会按 C2 的同一规则复核清单；`--attachment` 逐个添加，路径缺失、不可读或重名会拒绝组包。
- 主控执行 Standards 与 Spec 双轴评审；任一轴未通过即停，不合入。
- 评审记录引用 `review.json` 的 `base_sha`/`head_sha`；冲突解决后重新组包。

### C4 归档只读守卫

```powershell
python -B scripts/hooks/check_archived_readonly.py --base origin/main --head <候选 SHA>
```

退出 0 才继续。非零表示存在对 `docs/archived/` 的正文改写、删除、移出或非 100% 相似度迁入；撤销这些改动后再跑。

### C5 CI 与关单状态

```powershell
gh pr checks <PR 号>
gh issue list --state open
gh issue view <Issue 号>
```

- CI 的具名检查（`Clean checkout tests`、`Windows export gameplay smoke`、`Android candidate gate`）与 PR 状态全部通过。
- 本阶段范围内的 Issue 逐条关闭；开放列表剩余项必须写明不属于本阶段。

### C6 证据分列口径

| 证据 | 分列口径 |
| --- | --- |
| 模拟器采样 | 采样源 `Godot RenderingServer.frame_post_draw`，不与真机数字合并 |
| 真机采样 | 采样源 `surfaceflinger_fps`；空值保持为空，不换算、不用模拟器数字补位 |
| APK 身份 | 不同 `installed_apk_sha256` 的成绩不得混算，每组成绩带设备、采样源、完整秒数量与警告列表 |
| 诊断退出码 | `import_exit`/`native_exit`/`entry_exit` 单列，非零不隐去 |
| JUnit 计数 | `tests`/`failures`/`errors`/`skipped` 与诊断分栏，JUnit 全绿不改写诊断结论 |

### C7 G8 复盘与归档（全部 Issue 关闭后才走）

- 本阶段 Issue 全部关闭后执行 `/retro`：把重复出现的错误变成检查或规则，写入 `docs/retro/`。
- 归档用 `git mv` 把规格与工单迁入 `docs/archived/<阶段号>/`，正文不再改写；归档只读守卫按「100% 相似度重命名迁入」放行。
- 路线图只更新阶段定义与归档索引，不缓存进度、用例数或字节数。

## 3. 硬停点

| 停点 | 触发 | 必须等到 | 不满足时 |
| --- | --- | --- | --- |
| 清单校验 | `--verify-manifest` 退出非零：旧 SHA、局部套件、脏工作树、非零退出码、JUnit 不符 | 绑定候选的全量清单校验通过 | 不放行合并或关单 |
| 双轴评审 | Standards 或 Spec 任一轴未通过 | 修复后重新组包评审 | 不合入 |
| 归档只读 | C4 退出非零 | 撤销对归档区的改写 | 不归档、不关单 |
| 关单 | 本阶段 Issue 未全部关闭 | 关单或说明归属 | 不进入 C7 |

## 4. 产出与证据

| 产出 | 路径 | 判据 |
| --- | --- | --- |
| 收口记录 | `<证据目录>/closeout.md` | 候选 SHA、清单摘要、评审结论、CI、关单缺口、分列证据齐全 |
| 评审包 | `<评审输出目录>/review.json` | `base_sha`/`head_sha` 与清单复核结果可读 |
| G8 复盘 | `docs/retro/` | 重复错误已转成检查或规则 |
| 归档入口 | `docs/archived/<阶段号>/` | `git mv` 后正文未改，归档索引已登记 |

## 5. 完成判据

C2/C3/C4 全部退出 0、C5 的 CI 与范围内 Issue 全通过、C6 分列齐全、复盘与 `git mv` 归档完成，才算阶段收口完成。缺一项写 `blocked(<缺口>)`，不跳过。
