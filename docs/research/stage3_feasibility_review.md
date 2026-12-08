# 阶段 3 持久化二次可行性调研

[首轮持久化与 Android 生命周期调研](persistence_and_android_lifecycle_survey.md) · [G1 访谈 Q1–Q10 与 `4](../grilling/2026-12-08-stage3-grilling.md) · [ADR-0004](../ADRs/0004-persistence-partition-and-atomic-save.md) · [持久化领域术语](../../GLOSSARY.md#持久化)

**阶段 3 可进入 G4，但终局入账、备份世代和未来版本档的行为需要先写清。** 单一 `last_settled_run_id` 会被另一栏覆盖，局外备份落后一代时也会在清除局内收据后丢失已结算的 `M`。Q1=B 的全部玩法阶段均能用当前状态模型恢复，主要缺口是控制器重建入口、事件结果页的关闭检查点，以及战前确实已有可提交的地图档。

核对基线为 `main@a5ff6e34148308ab261e89c44734c67d4b99da9b`，G1、ADR-0004 和术语来自当时工作区新落盘文本。下文中的事务模型和字形读表是本轮实测，Godot Windows 行为援引首轮的原生 4.3 探针。现有代码尚无持久化或新主界面，本轮没有阶段 3 APK 或设备恢复日志。

## 1. 三栏位结算与防复活 · 有边界缺口

**一个最近结算 ID 无法覆盖三个仍可能恢复的独立栏位。** 例如物理栏 0 的 A 胜利入账 `4 M` 后、清档前强杀。重启后若没把所有遗留候选处理干净，玩家完成物理栏 1 的 B 入账 `5 M`，`last_settled_run_id` 变为 B；此时 A 的主档或 `.bak` 再出现，可让 A 重走终局并再次入账。当前控制器在进结算页时只显示预览，状态公式也只读；这个反例针对 ADR 协议。独立 Python 状态模型复现 `A→B→A` 得 `13`，预期 `9`。 [ADR-0004 `4](../ADRs/0004-persistence-partition-and-atomic-save.md#决策) · [RunState 计算 M](../../scripts/run/run_state.gd#L369) · [RunController 结算页](../../scripts/run/run_controller.gd#L715)

### 最小方案

1. 改为 `settled_run_ids_by_slot`，局外载荷内为三个物理文件各记录最后一个已入账 `run_id`，和 `meta_currency` 同次替换。首版保留三条即可：前提是存档不在物理栏之间移动、同一个栏位清理完成才允许新建。`saved_at_unix` 倒序只改变 UI 顺序，所有按钮仍绑定物理栏号和当前 `run_id`，同秒存档用固定栏号打破并列。「最近 N 条」只有在可复活的旧 ID 不会被淘汰时才够用；按物理栏固定三条能避免 B 挤掉 A。模型同样执行 `A→B→A` 得 `9`。 [G1 Q7–Q8](../grilling/2026-12-08-stage3-grilling.md#第-2-轮多栏位主界面细节与跨阶段反馈)
2. 终局先提交局内收据，至少存物理栏、`run_id`、终局结果和最终应发的 `M`。恢复时能重放这笔金额，避免通过 `.bak` 的战前档再打一次。收据写盘成功才开始入账；收到相同物理栏/ID 时跳过加钱，但继续完成备份与清理。整个局外读改写串行化，避免 A、B 同时读取旧余额后分别覆盖。局内 I/O 失败时保留待结算状态并允许重试，界面不宣布入账完成。
3. **局外备份需要能恢复刚入账世代。** 普通 `.bak` 是上一代。若已经提交新局外主档并删光 A，再遇主档损坏，落后的备份同时失去 A 的余额和防重记录，局内也无收据可重放。清档前将入账后的已校验局外世代写到 `.bak.tmp`、验字节、替换局外 `.bak`，或者保留可重放的局内收据直到等价恢复条件满足。选前者时，镜像前中断由收据重放，镜像后中断由防重标记去重。本轮模型验证，两种备份恢复均保住 `4 M`，提前清档的控制组回到 `0 M`。若收据主档损坏而旧局内备份仍是可玩检查点，局外已入账标识仍须压过它；若尚未入账而要求终局完全不可反悔，可在入账前也保留可恢复的终局收据副本。
4. 启动和每次打开栏位列表时，按可信的局外状态检查主档和备份的身份。命中同栏已结算 ID 就隐藏续跑，清理属于该局的 `.tmp`、`.bak.tmp` 和 `.bak`，最后删除主档/收据。若删失败，留待清理并禁止复用该物理栏；未提交的临时文件永远不参与恢复。若只剩 `.bak`，仍执行相同身份判断；若主档是另一个合法新局，不能按旧 ID 批量删整栏。主动「放弃」不写入 `M`，建议先留可恢复的放弃标记再删备份和主档，或把成功反馈延迟到全部删除验证完毕。确定禁止覆写的未来版本档不得被此流程当成残档清扫。 [G1 Q4、Q7](../grilling/2026-12-08-stage3-grilling.md)
5. 局外主档和备份都不可信时，不能用空余额和空防重表批准任何自动结算或自动清除终局收据。保留 `.corrupt`，列表可展示可读的局内档，但结算应显示待处理。只有确认为首次启动（两份文件都不存在且无已保留损坏证据）才初始化新余额；未来若允许显式清零，应作为用户确认的恢复动作。

防重与结算收据是阶段 3 已启用的字段，不涉及预留科技树数据。按物理栏记录及清理顺序属于 ADR/G4 的实现修正；其三条记录覆盖正常进程中断和程序管理的回退，范围外的人工导入旧文件或跨设备历史合并没有防重保证。 [ADR-0003](../ADRs/0003-json-data-and-validation.md)

## 2. ADR-0004 第 5 条 · 建议微调

- **Windows 存在两个不同的空窗。** 「把主档移动到备份」时，Godot 4.3 覆盖已有 `.bak` 先删除旧备份，如果源被占用导致 `_wrename()` 失败，主档仍在，旧备份已消失。第一步成功后、第二步提交前，则只剩备份作为已提交副本，新主档缺失。若原主档其实已坏，直接轮转还会以坏主档覆盖有效备份。首轮 Windows 探针用 `FileShare.None` 锁定源，重命名返回 `FAILED` 且原目标已不存在；Android 的同文件系统 `rename()` 可覆盖目录项，显式先搬主档仍会自行制造空窗。 [Windows 驱动](https://github.com/godotengine/godot/blob/4.3-stable/drivers/windows/dir_access_windows.cpp#L267-L309) · [Unix 驱动](https://github.com/godotengine/godot/blob/4.3-stable/drivers/unix/dir_access_unix.cpp#L394-L408) · [首轮探针](persistence_and_android_lifecycle_survey.md#平台行为和已验证限制)
- **建议先备份有效主档，再提交候选。** 同目录 `.tmp` 写入、`flush()`、`close()`、重开并比对全量字节且验证载荷。主档有效则复制已验证字节到 `.bak.tmp`，验证后替换 `.bak`，成功才提交新主档；任一步失败都停止后续步骤。主档缺失或损坏而有效备份存在时保留备份。Windows 最后替换主档仍有缺失窗口，但对应栏位保有可读备份。`flush()` 用 `fflush()`，本协议验收进程强杀和短写恢复，术语中的「断电」需改成无法保证介质断电耐久。 [Windows FileAccess](https://github.com/godotengine/godot/blob/4.3-stable/drivers/windows/file_access_windows.cpp#L414-L446) · [Unix FileAccess](https://github.com/godotengine/godot/blob/4.3-stable/drivers/unix/file_access_unix.cpp#L285-L350) · [首轮写入步骤](persistence_and_android_lifecycle_survey.md#可落地的-gdscript-流程)
- **区分损坏、未来版本和访问失败。** 主档损坏或缺失可尝试同栏备份；能读出有效信封但版本高于当前支持时，标记「来自较新版本」，保留原文件并阻止该栏的新建/覆盖/回退旧档，待升回支持版本。若主档已坏但备份可识别为未来版本，同样保护备份。权限/占用等访问错误允许重试，不能触发自动清理。旧版本没有兼容迁移可单独提示。这个改动涉及 Q6「版本不兼容时清档」的玩家可见条款，应回传 G1 确认。 [G1 Q6](../grilling/2026-12-08-stage3-grilling.md#第-1-轮持久化核心边界q1q6)

## 3. Q1=B 检查点与续跑 UI

推荐持久化明确的续跑阶段和该阶段必要数据。加载应先查终局和已入账身份，再进入控制器专用续跑分支。`start_run()` 会重置状态、候选和计时，`_on_node_selected()` 会推进节点并触发初始化；二者都不能充当已有检查点的恢复入口。控件焦点、按键缓冲、纯展示面板页码和滚动位置可重新初始化，致死确认、事件结果页等会影响玩家决策的界面要恢复且能正常继续。 [RunController 启动](../../scripts/run/run_controller.gd#L76) · [节点进入](../../scripts/run/run_controller.gd#L445) · [RunState 快照](../../scripts/run/run_state.gd#L1147)

| 检查点 | 判定及恢复证据 |
| --- | --- |
| 新建、节点结算回地图 | **可行。** 选种确认后保存初始游标 `(-1,-1)` 及稳定 ID，节点离开/领取后保存已解锁地图态，再放开操作。`_show_map()` 可能直接触发总结，提交边界应基于实际玩法转移，避免把终局当普通地图档。`advance_to()` 会在跨层时重置收入/锁血并清理跨层失效的补给，恢复已提交节点不可再调用。 [RunState 推进](../../scripts/run/run_state.gd#L212) · [地图与总结](../../scripts/run/run_controller.gd#L692) |
| 战后三选一 | **有边界缺口。** `_on_battle_won()` 先提交血量、计数、奖励待领，再抽 `_offered` 和更新怜悯；抽定并更新怜悯后一次提交完整候选、`reward_index`、待领锁及计时。冷启只重建 `_awaiting_contract` 和 `ContractView`，不能再进该胜利回调。仅存候选 ID 会让热更新后的标价、印记或效果偏离已展示的奖励，当前候选含应用奖励所需的数据，可按稳定字段序列化。 [抽选与领取](../../scripts/run/run_controller.gd#L627) · [RunState 领取锁](../../scripts/run/run_state.gd#L380) |
| 进商店与购买、净化、刷新、离店 | **可行。** `begin_node_option()` 确保货架，`snapshot()` 已持有 `shop_state`、售罄/刷新/净化状态与余额/印记。成功的 `_submit_shop_action()` 后提交，拒绝操作不推进修订；离店由 `commit_node_leave()` 清货架并提交地图。恢复用 `show_shop(restored_state)`，当前 `from_snapshot()` 缺合法货架时会尝试补抽，磁盘读档须先按 schema 验证槽数、`node_key` 和条目数据，勿把坏档变成新货架。净化面板及页码可重置，已执行净化必须保留。 [商店控制器](../../scripts/run/run_controller.gd#L341) · [货架初始化](../../scripts/run/run_state.gd#L909) · [商店视图](../../scripts/ui/shop_view.gd#L80) |
| 休息处和 `BENEDICTION_REST_ANY` | **可行。** 新进入时保存待选锁；普通回血/强化结束后存地图，`REST_ANY` 下一次回血/强化仍驻留时保存用掉的 `_rest_heal_used` / `_rest_enhance_used`、血量/印记及待选锁。退出时保存地图。`RestView.show_rest()` 可从这些字段重建按键状态，强化选择面板可重新打开，应用过的强化不可再次可用。 [RunController 休息入口](../../scripts/run/run_controller.gd#L317) · [RunState 休息动作](../../scripts/run/run_state.gd#L1030) · [RestView](../../scripts/ui/rest_view.gd#L40) |
| 事件抽定、致死二次确认 | **可行，建议把确认和取消都列为写盘点。** `advance_to()` 已保存事件 ID、`seen_event_ids`，`begin_node_option()` 锁定进入。选择致死项仅记录 `lethal_choice_index`、尚未扣除生命；取消会清掉该字段。`EventView.show_event()` 已根据该索引打开确认。冷启按恢复状态显示，不能再次抽事件。若不在取消时写盘，强杀后会重新弹出已取消的确认；确认致死则直接走终局收据。 [事件抽定](../../scripts/run/run_state.gd#L212) · [确认/取消](../../scripts/run/run_state.gd#L561) · [EventView](../../scripts/ui/event_view.gd#L53) |
| 事件已结算、结果页未关闭 | **有边界缺口。** 扣费、发放、`result` 与 `choice_index` 已存入 `current_event_state`，此时 `node_settled=true`、`node_option_pending=false`。结果页还在时须保存控制器阶段并恢复 `_awaiting_event`，否则关闭回调会拒绝。点关闭后要再写地图阶段，收据仍可能存在，单靠 `has_event_result()` 会重新弹出已关闭页。无效果免费离开直接存地图，致死确认走终局。 [事件结果状态](../../scripts/run/run_state.gd#L631) · [结果页与关闭控制器](../../scripts/run/run_controller.gd#L234) |
| Boss 后重选 | **可行。** 前两层 `report_battle_result(true)` 后写入层数、已入账局内奖励、生命和 `_weapon_reselect_pending`，再显示重选；恢复只重建 `_awaiting_weapon_reselect` 并展示。确认后存地图，第三层胜利直接交给终局收据。当前重选是占位流程，阶段 3 只恢复此入口。 [Boss 状态转换](../../scripts/run/run_state.gd#L301) · [Boss 控制器](../../scripts/run/run_controller.gd#L627) |
| 后台暂停与战中强杀 | **有边界缺口。** 基线 `_physics_process(delta)` 每 tick 累加三组计时，无 Android `_notification` 冻结路径。暂停先冻结，以独立后台标志区分总结页的 `_timing_frozen`；恢复只解除后台冻结。非战斗态保存当前安全阶段及累计计时，避免由接连失焦/暂停重复轮换。基线进图无磁盘档，必须在新开局和回地图先提交可选择本场的快照，并保证首次进入及失败重试时该地图档存在；`_on_node_selected()` 调 `advance_to()` 前最后可保存此状态。`advance_to()` 后到 `begin_battle()` 前短窗口虽然 `battle_in_progress=false`，游标已经进入下一节点，禁止在这里按通用 `changed` 写盘。战中仅冻结，保留该地图档，冷启尝试中已经过的战斗时间随状态一同回滚，同进程返回前台则继续原房间。 [计时与节点选择](../../scripts/run/run_controller.gd#L394) · [进入房间](../../scripts/run/run_controller.gd#L547) · [Godot Android GL 队列](https://github.com/godotengine/godot/blob/4.3-stable/platform/android/java/lib/src/org/godotengine/godot/GodotGLRenderView.java#L114-L139) |

已经确认的防 SL 动作应以写盘成功作为继续推进的边界。若写失败还允许玩家离开已展示的三选一、商店或事件结果，随后强杀回到旧档就能重做动作；建议保留内存结果并提供重试，在恢复旧检查点前不重新执行动作。三个计时值复用现有累计口径，首页、选种、栏位界面与后台不累加；表单校验和时间表示在 G4 定义。

## 4. 主界面、栏位与现有验收 · 可行，入口波及面明确

| 入口 | 现有假定与改造接缝 |
| --- | --- |
| `tests/test_run_flow.gd` | `before_test()` 实例化 `run.tscn` 为 `RunController`，已显式 `start_run(SEED)`。地图、战斗、输入防穿透等断言可留在同一玩法接缝，注入临时档案根避免读写真实 `user://`。验证 `RouteView/SeedSubmit` 改写当前局、旧结算跳回地图改种的用例要改成新选种入口及返回首页流程。另有真实主入口用例覆盖有档/空档、读档、放弃与同种子重开。 [夹具](../../tests/test_run_flow.gd#L5) · [选种断言](../../tests/test_run_flow.gd#L590) · [计时与结算回退断言](../../tests/test_run_flow.gd#L1311) |
| `scripts/demo/run_flow_smoke.gd` | 在真实导出 EXE 内实例化 `run.tscn`，目前直接点 `RouteView/SeedSubmit` 后才走 24 节点。迁移开场为首页→栏位→选种，验证非法输入后仍停留有效选种页，再走原玩法流程。保持 `SMOKE_RUN` 既有出口证据，并为测试提供隔离路径；只有玩法回归可用预置检查点，导出入口覆盖须至少一次走玩家 UI。 [启动与选种](../../scripts/demo/run_flow_smoke.gd#L74) · [重开断言](../../scripts/demo/run_flow_smoke.gd#L232) |
| `scripts/smoke_windows_export.ps1` | 默认 EXE 冷启动只查退出码，完整链另启动 `run_flow_smoke.tscn`。如保留 `application/run/main_scene` 为 `run.tscn`，在其内部由独立主界面承接启动，可减少路径断言改动；冷启动烟测仍应有首页存在证据。若选择新根场景，Windows `attack_hit_demo.gd` 硬编码 `run.tscn` 的 `main_scene_ok` 必须更新；Android `verify_android_apk.ps1` 已通过 `project.binary` 动态解析入口，只需确认新资源能打包、固定资源清单仍与实际一致。 [Windows 启动](../../scripts/smoke_windows_export.ps1#L279) · [Windows 导出证据](../../scripts/smoke_windows_export.ps1#L360) · [主场景断言](../../scripts/demo/attack_hit_demo.gd#L217) · [Android 主场景验包](../../scripts/verify_android_apk.ps1#L270) |
| `scripts/tools/run_android_24_nodes.py` | 强杀后启动即等待 `ROUTE[0]` 解锁，首段 25 秒，即使干净安装也会停在新首页而超时。加入按控件边框/填充色识别的开场流程，再开始路线计时，可复用 24 节点路线和原坐标检测；结尾仍需验证点击同种子按钮后回第一节点。重复运行在已装真机上会看到上一轮栏位（脚本末尾会同种子重开），用测试档案隔离或显式选择已验证的测试栏，不能对用户设备默认清数据。 [启动与首节点等待](../../scripts/tools/run_android_24_nodes.py#L1122) · [结尾同种子证据](../../scripts/tools/run_android_24_nodes.py#L1250) |
| `.github/workflows/android-candidate.yml` | API 34 x86_64 真候选由 `android_touch_smoke.sh` 核对 APK SHA 后安装、运行同一 24 节点脚本。保持真实触屏和相同 SHA，脚本改好后工作流结构可沿用；补一条阶段 3 路径验证「进非战斗→杀进程→读档」及「战中杀进程→战前地图」。核查新增文件路径是否触发候选工作流，避免只改门面文件却跳过验包。 [工作流过滤](../../.github/workflows/android-candidate.yml#L4) · [候选设备任务](../../.github/workflows/android-candidate.yml#L119) · [安装与取证脚本](../../scripts/ci/android_touch_smoke.sh) |

**字库增量可控。** 本轮用 FontTools 直接读两份运行时 TTF 的 `cmap`。19 条候选文案（G1 按钮、标题，再加损坏/未来版/保存失败/重试/待结算等提示）合计 74 个唯一字符，其中 63 个非 ASCII，两个字号均无缺字。现有 10px、8px 文件分别为 `620,260`、`481,760` 原始字节，样稿增加的字形数为 `0`；若沿用候选字形，无需重新生成字体，新增量主要是 GDScript 和文本场景。`586,490` 字节是阶段 2 主线样本裕量，最终照同 SHA 的双 ABI 候选 APK 核对。 [字形覆盖测试](../../tests/test_ui_font_coverage.gd#L11) · [子集生成脚本](../../scripts/tools/subset_ui_font.py) · [阶段 2 包体记录](../retro/retro_%2343-%2349_stage2_improvement.md)

覆盖测试扫描全部 `scripts/`、`scenes/`、`data/` 的指定格式，生成器只扫描白名单，且额外收集的码位门槛是 `U+2E80`。新文案放在既有扫描根，新增低码点符号要进 `EXTRA`，不然测试发现缺字但重跑脚本仍补不出来。`cmap` 有字形也无法判断 320×180 实机可读性，G1 Q10 的可读性问题保持专项，阶段 3 门面可先用现有 `FONT_10` 配短标签和真机截图确认。 [子集范围](../../scripts/tools/subset_ui_font.py#L20) · [测试扫描范围](../../tests/test_ui_font_coverage.gd#L11) · [G1 Q10](../grilling/2026-12-08-stage3-grilling.md#第-2-轮多栏位主界面细节与跨阶段反馈)

## 5. 旧路线与内容演进 · 建议微调

- v1 可继续用 seed 重建，再保存同一份 24 节点路线的版本和摘要或直接保存节点条目。`RunState` 与 `RunController` 目前各自生成路线，恢复时必须共同使用同一权威路线，并校验位置、节点类型和层变体。推荐保留 v1 生成规则并用固定 seed 做跨构建向量；检测到不匹配先阻止该档继续并保留，未来明确迁移。路线上各抽取输入的顺序以及 Godot RNG 实现均可能变，`schema_version` 兼容不能证明同一局的内容还原。 [路线生成](../../scripts/run/route_generator.gd#L35) · [控制器路线](../../scripts/run/run_controller.gd#L109) · [状态路线](../../scripts/run/run_state.gd#L119) · [Godot RNG 4.3](https://docs.godotengine.org/en/4.3/classes/class_randomnumbergenerator.html)
- 已抽定的契约保存实际候选数据，已生成的商店保存货架、账面价格和购买状态，已结算事件保存收据。事件未完成时目前是 `event_id` 查当前目录、致死选择按数组索引读取，换序/删项即可能把「确认」指向另一代价。v1 至少存稳定 `choice_id`，校验当前目录事件/选项/结果版本；必要时保留旧事件定义或用明确映射迁移。改伤害或代价等内容也要改变兼容标记，不能只看 ID 还在。刷新店铺、后续事件抽选依赖当前内容与 RNG；若混合新旧规则没有明定，应在一局开始时绑定其兼容内容版本。已结算的 `M` 及历史收据不重新用新数值计算。 [事件目录查找](../../scripts/data/event_catalog.gd#L35) · [事件选择与结果抽样](../../scripts/run/run_state.gd#L561) · [店铺生成](../../scripts/run/shop_inventory.gd#L22) · [契约抽样](../../scripts/build/contract_draft.gd#L97)

## 6. 回传 G1 与 G4 验收

**建议 G1 向用户确认两项玩家可见的异常行为，构建与技术方案可同步规格化。**

1. Q6「版本不兼容清档」是否改为：高版本档保留并锁定，提示升级游戏；局内档只有确认损坏且无有效备份时才走原清理提示？
2. Q6「局外安全空状态」是否采用暂不可用/只读：允许查看可读局内栏位，终局收据暂存并等待重试或用户明确同意重置，避免异常时按零余额生成新的局外档？

**修 ADR、留 G4，无需重开产品选择。** 按物理栏记录结算 ID、定义何时可回收栏位、增加终局收据和当前世代备份、把强杀与断电能力写实、补齐事件确认/取消与结果页关闭提交点、定义写入失败时的重试与进度守卫。G4 再确定存档阶段枚举、排序平局、路线兼容与烟测接缝；保持三槽、显示次序、55 MB 门禁、既定计时/续跑粒度。

验收最低组合为「A 入账后立即杀进程→B 入账→A 旧备份独存」「局外主档损坏后分别从镜像前、镜像后恢复」「事件致死确认取消及结果页关闭后分别冷启」「战斗中途被杀回战前地图」。本轮基线 Android 24 节点工具单测 `57` 项、验包工具单测 `7` 项均通过。两项工具测试不覆盖新 UI，阶段 3 真实导出验收仍需新入口及落盘故障注入。
