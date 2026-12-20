# Orca 协作工厂 · 阶段 7 Wave 1

工单依赖从已合入的 tickets JSON 与 GitHub 读取，Orca 保存 Run、Task、Dispatch 与签收闸门，项目脚本保存可复核的候选证据。主控在仓库根运行下列命令。所有实际报告留在忽略的 `reports/orca-factory/`。Bot 的回报只进入 Orca 私聊。

## P0 · 候选与 CI

```powershell
python -B scripts/tools/orca_candidate.py 169
python -B scripts/tools/orca_candidate.py <PR编号> --seal <验收输入JSON>
```

- PR 模式按完整 head 取 CI。每项保留 run、attempt、job，取最新作业作为当前结果。同 SHA 的重跑保留旧失败。CI 成功、本地取证齐全、PR 正文指向当前 SHA 分别检查。发布前以 `pr_summary_markdown` 的证据段更新正文，并在实际合入前重新核对 PR head。改正文、推送、CI 重跑、合入和关单按当次授权办理。
- `--seal` 输出至 `reports/orca-factory/pr-<PR>/<head>.json`。已合入后的共同签收候选可用 `--seal <验收输入JSON> --output <候选清单JSON>` 单独组包。
- 验收输入为单个 JSON 对象。顶层 `base`、`head` 都填完整 SHA，`worktree`、`test_manifest` 填本机绝对路径。 `reviews.Standards` 和 `reviews.Spec` 各含评审人员核验过的 `base`、`head`、`verdict="pass"`、原回执 `source`。逐轴复核后再填。 `packages.windows`、`packages.android` 各带实包记录的 `head`、`tree`、`file`、`sha256`。路径必须可读，证据守卫复算 JUnit，组包器复算双端文件哈希。
- 可选 `android_samples.emulator` 与 `android_samples.physical` 各含 `head`、`apk_sha256`、设备报告 `source`、验包报告 `build_report`。验包报告的构建提交允许是 GitHub 临时合并提交，要求同 Git 树且直接包含候选，随后核对安装 APK 哈希。最终物理机取证继续按 T5-1 和收口 skill 执行。

## P1 · 开工与接管

```powershell
python -B scripts/tools/orca_factory.py plan
# 新的波次仅建一次 Run。后续继续使用其 ID。
orca orchestration run-create --environment local --objective '阶段 7 Wave 1 标杆试点（Orca 工厂）' --json
python -B scripts/tools/orca_factory.py register <Run-ID>
python -B scripts/tools/orca_factory.py snapshot <Run-ID> --save
```

登记按任务名前缀和正式依赖边对账。已有任务复用原 ID。三个工单实施完成后，集成任务核对三票的已授权合入、双轴与双端证据。主控保存完整候选和签收材料后完成集成任务。签收任务依赖集成任务。

获准启动对应工单后，主控用显式模型及 effort 派发。每票使用独立子树，`dispatch_worker.py` 校验父树索引锁。示例模型须与当地 Orca 模型目录一致。

```powershell
python -B scripts/tools/orca_factory.py dispatch <Run-ID> 155 --agent codex --model gpt-6.2-sol --effort medium
```

接管时优先读 `snapshot` 和原 Run 的回执。快照列出现存 worker、Git HEAD、开工记录、当前 SHA 的测试清单、尚无完成清单的诊断报告和 Orca gates。只有实际收到了开工回执才认定开工。已有 dispatch 时普通派发返回原 ID。明确失败且已确认退出，使用 `--retry-of <原派发 ID>` 在原树恢复。传输结果未知时先核对 Orca。若回执给出原请求 ID，用相同模型参数和 `--retry-request <原请求 ID>` 重放。没有请求 ID 时保留待核查记录，由接管者根据现场处理。

## P2 · 人工签收一

```powershell
python -B scripts/tools/orca_signoff.py <Run-ID> prepare --candidate <候选清单JSON> --media <签收素材JSON>
python -B scripts/tools/orca_signoff.py <Run-ID> record --packet <签收材料JSON> --decision <用户决议JSON>
python -B scripts/tools/orca_signoff.py <Run-ID> downstream --head <完整候选SHA>
```

素材 JSON 填 `head`、`apk_sha256`、`devices.windows/android`、`issue_prs`（以 155、156、157 为键，值为各自合入 PR 编号）和 `items`。四组 `items` 分别是：

- `hermo_four_weapons`，赫默四武器实战与清场再进房。
- `forest_hud`，A/B/C 三张不同的 640×360 PNG 实拍，每份填 `theme`。
- `dual_touch`，双指来袭与弹心录像。
- `three_tracks`，三曲、切歌与混战录音。

每组为包含绝对 `path` 和 `sha256` 的列表。组包会查三票 PR 与共同候选的祖先关系、原始文件及实包，完成后在 Orca 注册人工闸门。主控拿到用户明确答复后填写决议 JSON 的 `head`、`apk_sha256`、`gate_id`、`owner_reference`、`decision`（`approved` 或 `changes_requested`）以及 `feedback` 的四个同名条目。后续内容量产前执行 `downstream` 对账。退回后修订会形成新候选，沿同一流程重新送签。

守望者签收二仍在 T3-4 合入前单独执行，候选使用正式暮色古城，并绑定第 36、44、52 帧实战。最终真机证据另走 T5-1，沿用项目性能门禁和物理机口径。 [阶段 7 签收与工单](../specs_and_tickets/stage-7-presentation.tickets.md)
