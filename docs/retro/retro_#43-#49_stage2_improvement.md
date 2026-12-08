# 复盘｜阶段 2 首层加深与三层回填（#43–#49 + D5 原型）

阶段 2 最该补的是**发布产物与集成接缝的机械门禁**：460 项源码测试通过，并不能证明 APK 带齐 JSON，也不能证明弓原型已经进入主线。现有检查确实拦住过错误，但多敌、驻留界面与数据驱动改造分别越过了旧辅助脚本的覆盖边界。

> 证据截止：2026-12-08。本次只产出复盘，以下「建议」均未实施；标为「已修复」的项目来自已有提交，不重复作为新功能立项。
> 方法：按 `retro/SKILL.md` 七类维度检查环境；按 `writing-for-agents/SKILL.md` 把机械约束交给脚本，把语义判断交给评审，把查找入口留给导航指针。

## 证据索引与口径

| 标记 | 本轮直接读取的一手记录 | 用途与边界 |
|---|---|---|
| S | `C:\Users\Endercloud\AppData\Roaming\orca\agy-sessions\8d6a92c16dd329c6df3a8bc8db9e0ff1\brain\7819c303-409f-4ba0-a799-eb669b817d21\.system_generated\logs\transcript.jsonl` | 下文 `S:L…` 为 JSONL 物理行；会话部分内容本身有截断，未将推测补成事实 |
| G | `git log 3d8bc71..c94d047`、相关提交 diff、`origin/prototype/d5-bow` | PR #50 的合并提交 `3d8bc71` 是区间起点，不在排除左端的日志输出里；另用 `gh pr view 50` 核验 |
| W | `orca orchestration worker-list --json`，以及 `worker-read` 的 `ctx_07249a24a5c8`、`ctx_671ceb770439`、`ctx_09ce82e8c86c`、`ctx_78263880a8c2`、`ctx_7b34680b1398`、`ctx_1e4e6faa1bd4`、`ctx_db64474f4c1d` | 列表有分页；仅判断实际读到的派发，不把首页当作全量记录。部分读取返回后续修复轮，提交号与 S/G 交叉核验 |
| T | `reports/test-20261207T230234-d41311e58ac942969df4970e1981ecd3/diagnostics.log` 与 `report_1/results.xml` | `junit_tests=460`、`failures=0`、`test native_exit=0`、`entry_exit=0`；这是既有运行证据，不是本轮重新运行测试 |
| A | `reports/android-20261207T230652Z/android_evidence.json` | 主工作区 MuMu 复测：12 场战斗，最低完整秒 60 FPS，平均 60.12 FPS，PSS 峰值 214,888 KiB，`gameplay_error=null`、`log_errors=[]`，有着色器缓存重编警告 |
| C | `.github/workflows/ci.yml`、`.githooks/pre-commit`、`scripts/run_tests.ps1`、`scripts/verify_android_apk.ps1`、`scripts/tools/test_run_android_24_nodes.py`、`AGENTS.md`、`docs/agents/subagent-dispatch.md` | 确认检查已存在及其接线位置；现有 CI 为 `Clean checkout tests` 与 `Windows export gameplay smoke`，并非没有 guardrail |

交付范围经 Git 与 tracker 核对：#43–#49 已关闭；PR #51–#57 分别对应 T1、T2、T6、T3、T4、T5、T7，合并提交依次为 `68cc4d9`、`86317c9`、`a74204b`、`682c92e`、`2f3d080`、`1bf50fe`、`c94d047`。PR #50 是 Issue 映射与依赖真源文档，不是第八张实现票。

**必须纠正的交付边界**：`git merge-base --is-ancestor 17c5c6b c94d047` 返回 1；D5 位于 `origin/prototype/d5-bow@17c5c6b`，没有合入该主线。该分支的 `docs/prototypes/d5_bow_findings.md` 明确保留 Android 真机实拍、帧率内存验证与用户手感裁定；S:L693 把阶段票与 D5 一并描述为「全部完成并合入」过宽，不能沿用。

## P0｜把数据表检查从源码推进到发布产物

### 1. JSON 导出缺口直到 T7 才封住

- **证据**：`523b899` 将 Windows/Android 的 `export_presets.cfg` 从 `include_filter=""` 改为 `include_filter="*.json"`，并在 `scripts/verify_android_apk.ps1` 加入经济规则、商店规则、商店物品、事件、契约 JSON 条目校验。此前 APK 校验有场景和脚本 remap 检查，却没有这些 JSON 检查；`all_resources` 字面看似全包，实际不能替代非资源文件纳入规则（G，S:L254、L668）。
- **现状**：具体遗漏已修复；`scripts/demo/attack_hit_demo.gd` 也已扩展必需资源清单。剩余缺口是双端清单分别维护，以及 C 中没有 Android 导出校验作业。
- **机械改进**：在既有导出校验链共享运行时必需数据清单；新增表时由确定性检查比对运行时数据目录与清单。Windows 在隔离产物中实际加载数据，Android 在 APK 中核验条目并解析 JSON；不能只检查源码存在或配置字符串包含 `*.json`。
- **接线与完成标准**：把现有 APK 校验接入具备 Android 工具链的 CI/候选发布任务；以遗漏一张必需表的测试夹具证明校验非零退出，并点名缺失路径。验收记录同时包含构建 SHA、产物 SHA-256 与清单结果，避免源码测试绿灯覆盖产物失败。
- **评审边界**：评审员只判断「新增数据是否属于运行时必需、跨表依赖是否完整」；逐文件找漏包交给脚本，不在 `AGENTS.md` 增加一段打包提醒。

### 2. APK 已有上限门禁，缺的是增长归因与提前曝光

- **证据**：阶段 1 复盘记录 APK 为 54,283,543 字节；T7 worker 的候选包为 54,413,134 字节，主线复测为 54,413,510 字节（W，S:L654、L685）。按既有 55,000,000 字节上限计算，裕量从 716,457 降为 **586,490 字节**；两次 T7 构建不能混用 SHA 或体积。
- **现状**：`verify_android_apk.ps1` 已有原始字节上限与三口径统计，阶段 1 的这项建议已经落地。再写「增加 55 MB 上限」会重复施工。
- **机械改进**：扩展既有报告，输出与上一可追溯基线的字节增量、剩余裕量、增长最大的 APK 条目，并在涉及字体、数据、资源或导出配置的候选上运行。基线必须携带产物 SHA，不能只写「上次包」。
- **完成标准**：超限候选继续硬失败；未超限也展示增长归因。预警阈值另由维护者明确设定，不用本轮数字臆造产品预算，更不自动删掉 `x86_64` 来换绿灯。

## P1｜让并行票的验收覆盖真实合流接缝

### 3. 多敌与驻留流程改变了测试前提，辅助脚本却仍按单敌推进

- **证据**：`004dfc2`、`8e2446b`、`b362d16` 分别修复锁血测试、导出烟测、商店测试的多敌击杀助手；旧 `_kill_enemy()` 仅调用 `room.get_enemy()`，合入 T6 后击杀一个敌人不足以结算。T1 的刻度变化也由 `237c75b`、`2e8b527` 追加修复烟测；商店驻留流程合入时又同步改 `scripts/demo/run_flow_smoke.gd`（G，S:L413、L476、L503）。
- **根因**：票内通过的 SHA 与合流后的 SHA 不同；测试助手缓存了「单敌即清场」「点一次就离开」「旧生命刻度」等业务假设。它们并不是纯基础设施。
- **机械改进**：为所有宣称「清场」的助手使用同一房间结算契约，等待明确胜利并在超时输出剩余敌人与当前阶段；保留单敌专用测试时明确其用途。补足多敌清场、商店购买后仍驻留、离开后再选节点的集成断言，运行既有 Windows 产物烟测。
- **接线与完成标准**：集成门禁绑定合并候选 SHA；合并或冲突解决后必跑受影响集成测试与产物烟测，worker 的旧基线通过结果只作为输入。恢复旧单敌助手或旧商店离开逻辑时，对应回归必须失败，而不是延长等待时间后侥幸通过。

### 4. 独立 View 减少冲突，不能消除共享控制器冲突

- **证据**：T4/T5 虽拆为独立休息与事件 View，T5 合流仍在 `scenes/run/run.tscn` 和 `scripts/run/run_controller.gd` 出现真实内容冲突（S:L593）。T6 冲撞卡在停止距离、T1 经济配置未被完整消费、T5 缺回血补给时汇率静默回落，也分别由评审推动 `d4b2fca`、`8102a85`、`85778d3` 修复（G/W）。
- **机械改进**：给共享场景和控制器建立最小集成用例：休息、事件、商店都能进入、完成、离开；同一次输入不穿透到下一节点。经济配置使用变值夹具验证实际消费，缺跨表引用使用负例验证拒收，冲撞以真实物理命中断言守住停止距离边界。
- **评审改进**：沿用 `docs/agents/subagent-dispatch.md` 已有「worker 实现、主控双轴评审」分工。评审员重点查配置到消费端是否闭环、状态清理是否覆盖相邻流程、合并是否保留双方接线；已能稳定复现的错误沉淀测试，不扩大常驻编码规约。
- **完成标准**：冲突解决后的 diff 与测试证据一并进入最终候选审查；只读评审结果必须注明 base/head SHA，不能用冲突解决前的 PASS 给新树背书。

### 5. Android 取证脚本已有离线测试，却未进入现有 CI

- **证据**：S:L538、L602 记录旧脚本按阶段 1 单屏按钮及单怪坐标编排；T7 修改 `scripts/tools/run_android_24_nodes.py` 适配新流程。`scripts/tools/test_run_android_24_nodes.py` 已覆盖纯函数和 CLI，而 C 的 Python discovery 仅指向 `scripts/hooks`；`run_tests.ps1` 执行 Godot 的 `res://tests`，没有运行该 Python 套件。
- **机械改进**：把现有 `python -B -m unittest scripts/tools/test_run_android_24_nodes.py -v` 接入 CI，先修接线，不另建重复测试框架。补充驻留页面、坐标映射、日志解析与异常采样夹具；涉及界面交互契约的变更再触发设备冒烟。
- **完成标准**：故意破坏坐标映射或完整秒分桶时 CI 失败；设备步骤等待有界、超时保留页面截图和状态日志。源码测试直接调用清场方法的成功，不替代触屏流程采样。

## P1｜隔离 hook 环境并固化派发恢复信息

### 6. 归档守卫不是多余检查，嵌套 Git 环境才是误报源

- **证据**：`ecd2b27` 在 `scripts/hooks/test_archived_readonly.py` 的临时仓库子进程中剥离 `GIT_DIR` 等变量；`f217993` 再修复单独构造环境的 `cp1252` 用例漏用隔离列表。T6 worker 曾因 hook 内失败而用 `--no-verify` 提交，独立运行测试却通过（S:L302、L339，G）。
- **现状**：两处具体漏洞已修复；不能把「cp1252 用例失败」笼统归为产品中文编码缺陷，也不能把绕过 hook 当成长期操作方式。
- **机械改进**：复用唯一的测试子进程环境构造入口；为该入口增加携带父仓库 `GIT_DIR`、`GIT_INDEX_FILE` 等变量的回归，并从 linked worktree 的真实提交 hook 路径验证。保留 `cp1252` 输出场景，覆盖中文路径与诊断文本。
- **完成标准**：临时仓库引用与索引始终属于临时仓库，父仓库 HEAD/索引未变；启用 hook 的正常提交能通过。CI 继续运行归档守卫，禁止用删守卫的方式处理环境误报。

### 7. 引号、模型余额、工作树选择器应各自分类恢复

- **证据**：T1 首次派发实际传入 `[deepseek-official,deepseek-flash]`，Harness 报 `unknown model option`；随后改用 `deepseek-official/deepseek-flash` 重试成功（S:L166–L170）。T4/T5 分别收到 `Insufficient Balance` 后改由 Codex 接续；恢复时还出现 `name:stage2-t4-47` 的 `selector_not_found`（S:L541、L544、L548，W）。S:L90 的长正文调用被解析为异常的 `Unknown command`，证明长文本经过 shell 的边界同样脆弱。
- **机械改进**：沿用 `scripts/hooks/dispatch_worker.py` 的参数列表调用方式，为适配层增加 argv 往返夹具，覆盖中文、空格路径、JSON 与正文内双引号。长任务正文走已支持的 `--spec-file`；其他正文传输先核实当前 CLI 支持方式，避免猜测参数。错误分类区分参数错误、余额不足、选择器失效和传输失败。
- **恢复契约**：派发记录保留 task/dispatch、精确 workspace 标识、实际模型、基线 SHA、当前 HEAD、未提交文件与最近证据路径。余额不足时停止旧 worker，再按本会话已授权顺序接续同一工作树；参数错误先修参数，不能误当余额问题轮换模型。
- **完成标准**：含双引号的正文在接收端逐字一致；同一失败重试不会新建重复实现树；新 worker 能从记录定位既有改动。`ready` 只证明派发状态，不等于任务完成。

## P2｜把导航和证据交接变成精确指针

### 8. 基线必须写成 SHA，分支名不足以说明新工作树起点

- **已核实**：S:L238–L240 在本地 `main@ecd2b27`、PR #51 尚待合流时启动 T2/T6/D5，其中 D5 显式使用 `new-child --base-branch main`；`origin/prototype/d5-bow` 的父提交确为 `ecd2b27`。本轮未找到足以证明 D5 实际切错起点的记录，因此不把「基线坑」写成已发生事故。
- **机械改进**：派发前解析目标 ref 为完整 SHA，回执后校验新树 HEAD 是否匹配约定基线，并记录 local/remote ref 差异。原型交付以分支、提交、入口场景为主指针；工作树路径仅作本机快捷入口，删除工作树后仍能从远端分支找回。
- **完成标准**：本地 `main` 领先 `origin/main` 的夹具中能明确选择预期起点并拒绝错配；原型清理后仍能读到 `origin/prototype/d5-bow:docs/prototypes/d5_bow_findings.md`，主线报告不会把原型自动记为已合入。

### 9. 只读评审也需要能访问准确快照，报告不能混算两轮设备结果

- **证据**：T2/T6 评审的 `git -C <worktree>` 曾报 `Permission denied`，T2 的 `gh issue view` 还遭 `config.yml: Access is denied`，最终从主仓取 diff 或读取本地规格（S:L268、L318）。这类访问失败不能通过修改业务代码解决。
- **导航改进**：给只读评审提供可访问的 base/head diff、对应文件快照及 Issue 规格快照，注明来源与 SHA；访问检查在派发前完成，失败时明确转入快照审查。评审员可访问的是哪一版，必须与最终合并候选对得上。
- **取证改进**：沿用 `reports/<run-id>/`，在释放工作树前由主控验证关键证据可读，并将必要报告保存在主工作区可追溯位置。A 中安装包 SHA 为 `ec570b2099ff16454e954b53545414e4d9289da2d95240ebf909698398b333ac`；它与 W 的候选包不是同一构建，不能拼接成一张「最好成绩」表。
- **采样边界**：A 的全部 12 场 `surfaceflinger_fps` 均为空，帧率来源明确为 `Godot RenderingServer.frame_post_draw`。这证明应用渲染完成帧计数通过，不能声称测到了显示合成器逐帧呈现；模拟器结果也不替代 D5 尚缺的真机试玩。
- **完成标准**：汇总器强制保留设备、采样源、包哈希、完整秒数量、警告列表和门禁结论；空 `SurfaceFlinger` 数据不能回填成实测值，只有刷新周期的记录不能算 FPS。资源退出诊断与 JUnit 失败分栏记录，既不隐去诊断，也不把退出码 0 的用例报告改写成失败。

## P2｜七类维度的去重结论与实施顺序

| 维度 | 本轮判断 | 落点与验收方式 |
|---|---|---|
| Navigation | 单凭 `main` 或已删除工作树路径不足以定位交付 | 在现有派发约定增加有触发条件的 SHA/原型指针；可从远端提交恢复阅读 |
| Automated checks | 有 hook 与 CI；主要缺口是 Android 产物链及离线采样测试接线 | 优先完成第 1、2、5 项；缺表、超限、解析回归均有确定退出码 |
| Coding standards | 跨表消费、共享状态和冲突接线需要判断；固定负例不需要散文规约 | 第 3、4 项由主控评审闭环，并把已复现问题转为回归测试 |
| Global AGENTS.md | 已读项目文件很短，仅有技术栈、语言和两条导航；未读取用户全局文件，不评价其体积 | 不新增常驻清单；运行/导出仍从 `README.md` 进入，派发从现有约定进入 |
| Tool economy | 主控曾递归搜索工具目录后取消；本轮直接输出大 JSON 也遭截断 | 按字段提取证据摘要，按关键词和行段取会话；保留原始日志路径，避免反复全量 worker-read |
| No-ops | 「加强检查」不能改变行为；阶段 1 的字体、包体、归档、取证落点已有具体实现 | 不重复新增同名门禁；把剩余工作限定到接线、反例、候选 SHA 和证据验证 |
| Information access | 沙箱不可读与证据留在可清理工作树都可能使评审只剩口头结论 | 第 9 项交接以文件实际可读为完成条件，不以 worker 的 succeeded 状态代替 |

| 优先级 | 可直接开工的改进项 | 完成时必须看到的证据 |
|---|---|---|
| P0 | 共享运行时数据清单，接通 Android 产物校验 | 漏包夹具失败，完整包通过，结果绑定 SHA |
| P0 | 输出 APK 增量与剩余预算 | 同基线字节差及增长条目，既有硬上限仍有效 |
| P1 | 合流后的多敌与驻留流程门禁 | 合并候选上的集成回归和 Windows 产物烟测 |
| P1 | 接入现有 Android 离线测试 | CI 实际执行 `scripts/tools/test_run_android_24_nodes.py` |
| P1 | 验证 linked worktree hook 与派发 argv 边界 | 带父 Git 环境仍正确；含双引号正文完整抵达 |
| P2 | 固化基线与证据交接记录 | 评审、构建、采样指向各自可读取的 SHA 与文件 |

