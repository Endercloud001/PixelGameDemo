# 阶段 6（局外成长与重开循环，Issues `#124–#133`）G8 复盘

- **复盘时间**：2026-12-16（第二轮深度复盘结合 Home Repo `mattpocock/retro`、`pstack/reflect`、`writing-for-agents` 与项目级 `pixelgame-stage-closeout` C7）
- **覆盖范围**：PR `#134`（G1–G5 规格与工单定稿）、PR `#135`–`#144`（`Stage6-T1a`–`T8`）及 PR `#145`（G8 归档），最终合入基线 `main@d9de6ee7`。
- **归档入口**：[`../archived/stage-6/`](../archived/stage-6/) · [G1 访谈纪要](../grilling/2026-12-16-stage6-grilling.md) · [ADR-0010](../ADRs/0010-stage6-meta-progression-and-save-migration.md)。

---

## 1. 做得好的做法（继续保持）

1. **先合入规格再切并行 worktree（S7 硬门禁）**：PR `#134` 先于全部开发 worktree 合入 `main`，Wave 2（`T1b`/`T4`/`T6`）与 Wave 3a（`T2a`/`T3`）按文件写范围严格隔离，全阶段 10 张 PR 几乎零合并冲突。
2. **`RunContent` 显式冻结阶段 5 兼容池**：`T1b` 将旧 134 契约与 21 事件楼层区间冻结于 `RunContent`，后续 `T2a`/`T2b`/`T3` 扩充至 176 契约 / 31 事件并放开五款小游戏跨三层时，旧 `v1`/`v2` 存档零破坏迁移。
3. **跨切片即时沉淀**：PR `#137` 踩中 `run_android_24_nodes.py` 坐标未同步后，在 `T5` 任务书中显式要求同步坐标与工具单测，使 PR `#141` 的 Android 24 节点触屏烟测一次通过。
4. **C6 真机与模拟器严格分列**：本阶段未连接物理 Android 真机，收口文档与复盘坚持将真机 `surfaceflinger_fps` / `TOTAL PSS` 保持为空（`null`），不拿 CI 模拟器 `frame_post_draw` 数据补位或换算。

---

## 2. 重复摩擦与沉淀规则（R6-1 至 R6-5）

| 编号 | 本阶段反复出现的问题 | 根因 | 固化为阶段 7+ 检查或规则 |
| --- | --- | --- | --- |
| **R6-1** | PR `#137`（T4）Android 烟测找不到标题页「开始游戏」；PR `#141`（T5）Windows 烟测在三步换武器处失败 | UI 布局或交互步数改动后，未同步核对 `run_android_24_nodes.py` 与 `run_flow_smoke.gd` | **规则**：凡改动主界面、选档、换武器、商店/安定点或结算 UI 的切片，提交前必跑无头 `run_flow_smoke.tscn` 与 `scripts/tools` 单测。 |
| **R6-2** | PR `#140`（T2a）Windows 烟测在 `(1, 4)` 商店购买槽 0 失败 | 初始契约池收窄后固定种子抽到弓冲突契约，旧烟测未处理二次确认弹窗 | **规则**：已在 `run_flow_smoke.gd` 固化冲突弹窗确认；凡修改抽池/权重/经济目录的切片，提交前必跑无头 `run_flow_smoke.tscn`。 |
| **R6-3** | Wave 3b 首次创建 `T5` worktree 报 `couldn't set refs/heads/...`；Wave 4 合入时 `git pull` 偶发 `unable to write new index file` | 主工作树后台 `git pull` 与新 `git worktree add` 并发抢占 `.git` 锁 | **规则**：合入 PR 并同步 `main` 的命令必须完全退出后再调用 `dispatch_worker.py --worktree new-child`。 |
| **R6-4** | PR `#143`（T7）860/860 全绿后 Godot 4.3 退出偶发 signal 11；PR `#138` Windows runner 偶发 `Safe save failed` | Godot 4.3 退出阶段已知 4 资源未释放/偶发崩溃与托管 Windows runner 文件锁抖动 | **规则**：先核对 JUnit 全绿与退出日志确认无业务失败，再单 job 重跑验证，绝不跳过门禁；阶段 7 安排轻量诊断定位 4 资源未释放根源。 |
| **R6-5** | 真机物理设备本轮未连接 | 仅在 CI API 34 `x86_64` 模拟器完成 24 节点触屏回归 | **规则**：严格按 `stage-closeout.md` C6 保持真机 `surfaceflinger_fps` 为空不补位，阶段 7 正式视听资产接入后统一安排真机 FPS/PSS 复验。 |

---

## 3. 工程环境审计（`mattpocock/retro` 维度，按严重度排序）

> 原则：凡属**机械规则**（固定 API 禁令、已存在但未接线的校验脚本、烟测漏跑），优先沉淀为确定性脚本/CI 检查，不堆砌散文规则；`AGENTS.md` 保持精简与渐进披露。

### P1 · 自动化检查（Automated Checks — 已有工具未接线或前置缺失）

1. **`run_flow_smoke.tscn` 未纳入提交前本地/CI 单元测试门禁**
   - **现场**：PR `#140`（`T2a`）与 PR `#141`（`T5`）均在 `run_tests.ps1` 全绿后才推送，却在 CI `Windows export gameplay smoke` 阶段暴露烟测失败，各多花一轮跟进派发与 CI 等待。
   - **建议**：提供轻量源码无头烟测入口（或并入 `ci.yml` 的 `clean-checkout-tests`），在 10 秒内快速拦截主流程断链，避免等到 30 分钟级导出烟测才发现。
2. **离线质量脚本已存在，但未全部接入 `.githooks/pre-commit` 与 `ci.yml`**
   - **现场**：核对 `.githooks/pre-commit`（仅跑 `check_archived_readonly.py`、`scripts/hooks`、`scripts/tools`）与 `.github/workflows/ci.yml`（仅跑 `check_audio_budget.py`），发现 `subset_ui_font.py --check`、`check_art_budget.py` 与 `check_art_quality.py` 均尚未接入 CI。阶段 6 全靠任务书人工叮嘱才跑字库检查；进入阶段 7（呈现层）后图集与文本高频变更，人工提醒极易漏检。
   - **建议**：在阶段 7 首个基线 PR 将 `subset_ui_font.py --check`、`check_art_budget.py`、`check_art_quality.py` 接入 `ci.yml` 的 `clean-checkout-tests`。
3. **Godot 4.3.stable 禁用 API 仍是散文表格，缺少静态检查**
   - **现场**：`AGENTS.md` 末尾维护了 9 类 Godot 4.4–4.7 禁用 API 对照表（如 `volume_linear`、`Dictionary[K, V]`、`duplicate_deep()`、`pivot_offset_ratio`、`one_way_collision_direction`、`tween_await`），属于纯机械规则，目前仅靠人工与评审员目视检查。
   - **建议**：在 `scripts/hooks/` 或 `scripts/tools/` 新增确定性静态扫描脚本覆盖 `scripts/`、`tests/`、`.gdshader`，接入 `.githooks/pre-commit` 与 CI，再将 `AGENTS.md` 中的长表下沉为 1 行导航指针。

### P2 · 导航与隐式耦合（Navigation）

4. **UI 场景坐标与 `scripts/tools/run_android_24_nodes.py` 存在隐式硬编码耦合**
   - **现场**：`T4` 修改 `TitleView` 按钮位置后，未察觉 `run_android_24_nodes.py` 中硬编码了 `TITLE_START_FILL`，导致 PR `#137` Android 烟测失败。
   - **建议**：在主界面、选档、换武器、结算相关 UI 脚本头部添加导航指针指向 `scripts/tools/run_android_24_nodes.py` 与 `scripts/demo/run_flow_smoke.gd`（或将触屏探针矩形外置为共享 JSON，消除双处硬编码）。

### P2 · 工具经济性与执行摩擦（Tool Economy）

5. **Windows PowerShell 5.1 下 `^{commit}` 未加引号触发解析失败**
   - **现场**：多次执行 `git rev-parse origin/main^{commit}` 时，PowerShell 5.1 将 `{commit}` 误判为脚本块导致报错重试。
   - **建议**：文档与技能中的 PowerShell 示例统一写为带单引号的 `'origin/main^{commit}'`。
6. **主仓同步与子 worktree 创建的 `.git` 锁串行化**
   - **现场**：父仓 `git pull` 与子 worktree 创建并发触发 `couldn't set refs/heads/...` 与 `unable to write new index file`。
   - **建议**：在 `dispatch_worker.py` 启动 `worktree add` 前检测 `.git/index.lock` 并在锁释放后执行，同时保持父仓同步严格串行。

### P3 · 引导文档卫生与信息获取（Steering Hygiene & Information Access）

7. **`subagent-dispatch.md`「审查边界」规则位于文末且为否定句，实际未生效（No-op / Negation）**
   - **现场**：阶段 6 中 7/10 个 worker 仍在 `worker_done` 中重复声明「双轴评审留给协调方」，说明第 85 行「不需要也不应重复声明」的否定式指令未改变默认行为。
   - **建议**：按 `writing-for-agents` 原则，将此条款以正向形式合并入「验收回报」5 项固定模板（只写实际产出、结论、拍板、阻塞、证据），删除文末重复的否定表述。
8. **Godot 4.3 无头退出阶段 4 个未释放资源 / `ObjectDB` 提示长期存在**
   - **现场**：全阶段 10 个切片均在测试退出时输出 `ObjectDB` 泄漏及 4 个资源仍在使用，PR `#143` 甚至在 860/860 全绿后触发 1 次退出段错误。
   - **建议**：阶段 7 安排轻量诊断票定位这 4 个未释放资源（优先排查 `autoload`/静态缓存/字体资源），从根源消除无头退出偶发崩溃与 CI 重跑噪音。

---

## 4. Skill 修订提案分流（`pstack/reflect` 口径）

> 可由脚本或 CI 强制执行的事项列入 **Backlog**。

### Accepted（A1–A3 已随本 PR 落地）

| 编号 | 问题 | 已落地改动 | 目标文件 |
| --- | --- | --- | --- |
| **A1** | PowerShell 5.1 执行 `git rev-parse <ref>^{commit}` 会把 `{commit}` 解析为脚本块 | 将 `stage-start.md`、`stage-closeout.md`、`subagent-dispatch.md` 中所有 `^{commit}` 命令示例加单引号（`'<ref>^{commit}'`） | `docs/agents/skills/stage-start.md`、`docs/agents/skills/stage-closeout.md`、`docs/agents/subagent-dispatch.md` |
| **A2** | 主仓 `git pull` 与 `worktree add` 并发抢占 `.git` 锁导致建树失败 | 在「基线与恢复契约」增加一条：合入 PR 后必须等待父仓 `git pull`/`reset` 退出 0 再建子 worktree | `docs/agents/subagent-dispatch.md` |
| **A3** | 「审查边界」的否定句位于文末导致 7/10 worker 忽略（重复声明“未跑双轴评审”） | 将审查职责与回报格式同处共置（co-location），以正向模板限定 `worker_done` 只报 5 项必填字段，删除文末否定句 | `docs/agents/subagent-dispatch.md` |

### Rejected（不纳入 skill 修订的原因）

| 项 | 拒绝原因 |
| --- | --- |
| 阶段 6 具体 SHA、PR 号、用例数（865）与字库字符数（3,886） | 随版本漂移的一次性事实，留在 `docs/retro/` 与 `reports/`，不写入长期 skill |
| CI 托管 Windows runner 杀毒文件锁（PR `#138`）与 GitHub TLS 瞬断 | 外部托管环境偶发抖动，现有单 job 重跑即可，不适合固化为永久 skill 步骤 |
| 阶段 6 `T1b`/`T4` 临时 UI 布局与皮肤配色细节 | 仅限阶段 6 的过渡细节，阶段 7 正式资产落地后即失效 |

### Backlog（应由确定性脚本/CI 接管，而非写进文档）

1. **CI 补接已有离线门禁**：在 `.github/workflows/ci.yml` 的 `clean-checkout-tests` 接入 `subset_ui_font.py --check`、`check_art_budget.py`、`check_art_quality.py`。
2. **源码无头烟测前置**：在 `run_tests.ps1` 旁增加轻量无头 `run_flow_smoke.tscn` 检查（或在 CI 导出前先行运行），提前 20+ 分钟拦截 UI/抽池断链。
3. **Godot 4.3 API 静态扫描脚本**：将 `AGENTS.md` 中的 4.4–4.7 禁用 API 机械规则转为 `scripts/hooks/` 确定性检查，随后瘦身 `AGENTS.md`。
4. **定位 Godot 4.3 无头退出 4 资源未释放根源**：消除 `ObjectDB` 退出警告与偶发 signal 11。
5. **`dispatch_worker.py` `.git/index.lock` 守卫**：建树前自动等待或清晰报错。

---

## 5. 遗留跟踪与阶段 7 继承清单

- **`#88`（跨阶段武器平衡跟踪）**：已按 ADR-0010 决策四补齐阶段 6 双池 8 局 24 节点 + 24 组往返反套利复查记录并评论至 Issue `#88`。
- **阶段 7（呈现层）直接继承项**：
  - 正式美术与音频：四位主角正式像素服饰与皮肤、10 首正式 BGM + 3 首变奏、27 普通 + 12 精英完整敌群与四套正式场景瓦片；
  - 继承阶段 5 遗留 **R5-3**（2400×1080 真机 `run.tscn` PSS ≤ 250 MB 按需实例化/卸载非活跃视图）与 **R5-4**（Android APK 内容体积余量与 AAB/分 ABI 评估）；
  - 继承本阶段 **R6-5**（真机物理设备 `surfaceflinger_fps` / `TOTAL PSS` 补测）与上述 Backlog 前 3 项自动化门禁加固。
