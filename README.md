# PixelGameDemo

《Qliphoth（克莱珀斯）》是一个横版、2D、像素风的动作冒险 Roguelike 小游戏。

- 目标平台：Windows PC 与 Android 手机（iOS 暂不考虑，见[访谈 Q2](docs/grilling/2026-12-04-grilling-session.md)）
- 画风：可爱、温馨的像素风
- 流畅优先。双端按[游戏内容体积门禁](docs/ADRs/0009-game-content-budget.md)验收，扣除引擎后 Windows ≤90 MB、Android ≤55 MB（1 MB = 10⁶ 字节）。
- 技术栈：Godot 4.3 + GDScript，Compatibility 渲染器。选型和排除的技术见[引擎 ADR](docs/ADRs/0001-engine-choice.md)。

## 文档结构

| 目录 | 用途 |
|---|---|
| `docs/plans/` | 构想、启动计划、迭代计划 |
| `docs/research/` | 技术调研，每条结论附一手来源 |
| `docs/ADRs/` | 架构与选型决策记录 |
| `docs/grilling/` | 需求访谈记录 |
| `docs/specs_and_tickets/` | 规格与任务拆分，当前任务进度以 issue tracker 为准 |
| `docs/created_by_human/` | 用户手写、不作为 agent 产出维护的原始资料 |
| `docs/archived/` | 只读冻结的历史快照；由 `.githooks/pre-commit` 与 CI 的归档只读守卫保护，常规文档更新不改动 |

## 当前状态

阶段 1–6 已合入并归档。主线支持三层 24 节点、四武器、3 栏位原子持久化（局外 `v2` / 局内 `v3` 与开局快照）、25 节点 / 55 M 科技树、176 契约与 31 事件（五款小游戏跨三层）、四角色选人、三栏状态卡、纯景观主界面、暂停与统一设置（三套 UI 主题/双音量/触屏微调）、图鉴书本目录、单视图三步重选武器及终局下滚结算。跨阶段平衡跟踪见 [#88](https://github.com/Endercloud001/PixelGameDemo/issues/88)（已按 [ADR-0010](docs/ADRs/0010-stage6-meta-progression-and-save-migration.md) 新口径完成阶段 6 双池最低验证）。[阶段 6 归档](docs/archived/stage-6/) · [G8 复盘](docs/retro/retro_%23124-%23133_stage6_meta_progression.md)

[PR #118](https://github.com/Endercloud001/PixelGameDemo/pull/118) 与阶段 5.5 已落地 96×96 猫娘、四武器叠层、2× 战斗房、ASF v0.7.0 与 earshot 离线管线。**阶段 7 已完成 [G1 访谈](docs/grilling/2026-12-17-stage7-grilling.md)**，用户已确认[三组 G2 原型方向](docs/plans/game_development_roadmap.md#67-阶段-7-g2-原型结论)。[G3 音乐调研](docs/plans/game_development_roadmap.md#68-阶段-7-g3-音乐调研)与[阶段 6 旧档取证](docs/research/stage7_save_compatibility.md)已完成。[阶段 7 正式规格](docs/specs_and_tickets/stage-7-presentation.spec.md)已确定 32,000 Hz 单声道 Ogg Vorbis 音乐和四个测试入口。正式开发前须先合入规格与路线图。 [路线图基线](docs/plans/game_development_roadmap.md#41-当前主线基线) · [科技树方案](docs/plans/tech_tree_v1.md)

- [阶段 6、7 设计基准](docs/plans/game_development_roadmap.md#66-阶段-67-设计基准) · [术语表](GLOSSARY.md) · [世界观](docs/worldbuilding.md) · [角色与 NPC](docs/characters_and_npcs.md) · [体验与交互](docs/game_experience_and_ux.md) · [美术与敌群](docs/art_bible.md) · [音频](docs/audio_spec.md)
- 构想：[`docs/plans/basic_idea.md`](docs/plans/basic_idea.md)
- 完整开发路线图：[`docs/plans/game_development_roadmap.md`](docs/plans/game_development_roadmap.md)
- 科技树与局外成长：[`docs/plans/tech_tree_v1.md`](docs/plans/tech_tree_v1.md)
- 实时任务进度与验收证据：[GitHub Issues](https://github.com/Endercloud001/PixelGameDemo/issues) · [Pull Requests](https://github.com/Endercloud001/PixelGameDemo/pulls)
- 引擎与技术调研：[`docs/research/engine_and_tech_survey.md`](docs/research/engine_and_tech_survey.md)
- 测试用例数与结果不在此处缓存，以 `scripts/run_tests.ps1` 的实际输出与 CI 检查为准。
- 历史快照（只读）：[阶段 1–5 与阶段 3.5](docs/plans/game_development_roadmap.md#31-主流程与现在在哪) · [切片 1–3](docs/archived/vs1-vs2/)

## 协作参考

- 新工作树按[外部游戏开发技能指南](docs/agents/external-skills.md)恢复 19 个项目级技能，使用前核对 Godot 4.3 兼容性。
- 处理 Issue 或发布工单时查 [Issue tracker](docs/agents/issue-tracker.md) 与 [triage 标签](docs/agents/triage-labels.md)。
- 讨论术语或架构决策时查[领域文档约定](docs/agents/domain.md)。
- 派发子代理时查[派发约定](docs/agents/subagent-dispatch.md)。涉及反复修复或多约束调参时，按[试错熔断与数值寻优契约](docs/agents/subagent-dispatch.md#试错熔断与数值寻优契约)执行。
- Orca 跟踪候选、接管 Wave 1 或准备人工签收时查 [Orca 协作工厂](docs/agents/orca-factory.md)。

## 运行

工具链版本：**Godot 4.3.stable**，**gdUnit4 4.3.1**（以 `addons/gdUnit4` 入库）。

- 用 Godot 4.3 打开本目录下的 `project.godot`，按 **F5** 从 `res://scenes/run/run.tscn` 打开主界面。点击「开始游戏」查看 3 个存档栏位，选择空栏位输入种子开局，或选择已有存档续跑。主流程战斗使用 `res://scenes/rooms/room_01_scale2x.tscn`（`world_scale = 2.0`、`zoom = Vector2(1, 1)`，见 [PR #118](https://github.com/Endercloud001/PixelGameDemo/pull/118)），也可单独启动该场景。1× 手感回归使用 `res://scenes/rooms/room_01.tscn`。桌面窗口默认 1280×720（`project.godot` 的窗口尺寸覆盖，即逻辑视口的 2 倍），可自由缩放，像素按整数倍放大保持锐利。
- 运行全部自动化测试（headless，不需要窗口）：

  ```powershell
  powershell -ExecutionPolicy Bypass -File scripts/run_tests.ps1
  ```

  首次在新检出的目录运行时，脚本会先做一次无窗口资源导入再执行测试；导入失败会直接以非零退出码结束，不会跑测试。Godot 不在 PATH 时用 `-Godot <Godot 可执行文件路径>` 指定。开发循环可用 `-Suite <res://tests/... 或相对路径>` 点跑单个套件（局部运行会在 `test_manifest.json` 中标记非全量范围，不可作为合并证据）。

  退出码 `0` 表示全部通过，`100` 表示测试有失败或错误，`101` 表示有孤儿节点警告，`127` 表示无法启动 Godot 或取得退出码。缺失、损坏或零用例的 JUnit 报告返回 `1`。
  每次运行的证据写在独立目录 `reports/test-*/`，其中 `report_1/results.xml` 是 JUnit 报告，`diagnostics.log` 记录环境、实际命令与退出码，`test_manifest.json` 绑定被测提交 SHA、树 SHA 与 JUnit 校验和供 `scripts/tools/evidence_guard.py --verify-manifest` 核验。

  定期清理无引用的临时运行报告、重复烟测可执行文件和 Gradle 中间产物。按候选 SHA 保留复盘、PR 或 Issue 引用的 JUnit、设备采样、校验和及对应产物。Android 构建缓存位于 `android/build/build/` 与 `android/build/.gradle/`，构建结束后可清理，模板与签名配置须保留。

- **gdUnit4 编辑器插件默认关闭**：启用后 Godot 4.3 在 `--headless --import` 退出时会段错误（导入本身已完成）。命令行测试不依赖该插件；需要在编辑器里用 gdUnit4 面板时，在「项目设置 → 插件」手动勾选即可。

### 房间手感调试

按 F1 打开面板，PgUp / PgDn 或左右按钮切换字段，输入数值后按 Enter 或 Apply。下方实时显示速度、着地、土狼与两种预存的剩余 tick、顿帧以及三池的活跃数与峰值。F5 保存整套键值到 `user://feel_parameters.json`，在新房间按 F9 可载入同一套设置。坏预设会保留当前数值。

F3 首次按下会暂停房间，之后每按一次推进一个 60 Hz 物理 tick。点击 Resume 恢复连续运行。R 和 Reset R 都会把房间复位，暂停时也能操作。手机上三指按住约 0.6 秒可开关面板，松开这组触点后可以再次触发。点数值框可输入，F2 或 Boxes F2 可显示判定框。

### 攻击命中演示

从默认房间与默认出生点跑一遍脚本输入演示：移动、跳跃、三次独立挥砍，敌人受击闪白与击退硬直，最后灰度淡出退场。

```powershell
# 无窗口：只输出确定性数值证据（命中事件、shader 参数、死亡淡出进度）
godot --headless --path . res://scenes/demo/attack_hit_demo.tscn --fixed-fps 60

# 有窗口：额外把关键帧截图写到 reports/demo_shots/
godot --path . res://scenes/demo/attack_hit_demo.tscn --fixed-fps 60
```

### 导出 Windows 构建

前置：安装与 Godot **4.3.stable** 匹配的官方导出模板（编辑器菜单「编辑器 → 管理导出模板」，或把 `Godot_v4.3-stable_export_templates.tpz` 解压到 `%APPDATA%\Godot\export_templates\4.3.stable\`）。

一条命令完成导入与导出，新检出的目录可直接运行（脚本会先创建 `build/windows/`）：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/export_windows.ps1
```

Godot 不在 PATH 时用 `-Godot <Godot 可执行文件路径>` 指定。

双击 `PixelGameDemo.exe` 进入当前主流程入口 `res://scenes/run/run.tscn`（主界面 → 栏位选种或续跑 → 三层 24 节点 → 终局入账与同种子重开）；2× 战斗房可用 `godot --path . res://scenes/rooms/room_01_scale2x.tscn` 单独启动。PCK 内嵌在 EXE 中，旁置 `BUILD_INFO.txt` 供试玩前核对完整 Git SHA、UTC 构建时间、Godot 版本和平台。按 F2 可查看包内记录与判定框。预设见 `export_presets.cfg`。`addons/`、`tests/`、`reports/`、`docs/` 不进入产物，运行时 GDScript 随包导出，`build/` 已被忽略。

本地导出与 CI 烟测共用 [PCK 计量脚本](scripts/measure_windows_content.ps1)，内嵌 PCK 含尾部合计 ≤90,000,000 字节。EXE 总大小仅供记录。

### 操作设置

桌面和触屏都可在战斗中打开右上角「操作设置」。自动瞄准默认在面朝方向两侧各 60 度内选取最近的可见敌人，也可切换为全向。两种模式都受实墙遮挡。

触屏布局可切换「摇杆」或「方向键」。方向键布局把跳跃放在左侧两个方向键之间，攻击仍在右侧，可用双拇指原地跳斩。方向键之间可以滑动换向，划过中间时松开方向，跳跃由直接点按触发。「跳跃高度」切换为固定后，点跳就会达到当前设置的满跳高度。首次启动使用摇杆和可变跳高，三项选择都保存在本机。

### 导出 Android debug APK

安装 Godot **4.3.stable** 的官方导出模板、JDK 17、Android SDK Platform 34 基础包（`platforms;android-34`）及 Build-Tools 34.0.0。按 Godot 的 Android 导出文档设置编辑器的 **Java SDK Path** 和 **Android SDK Path**，使用 Godot 生成的本地 Android debug keystore。首次 Gradle 构建需联网下载依赖。 [Godot 4.3 Android 导出文档](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_android.html)

在仓库根目录运行。将 `JAVA_HOME` 指向 JDK 17，并用 `ANDROID_HOME` 或 `-AndroidSdk <SDK 路径>` 指定校验工具所在的 SDK。Godot 不在 PATH 时加 `-Godot <Godot 控制台可执行文件路径>`。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/export_android.ps1
```

脚本会为新检出的工程安装 Gradle 构建模板，在本次导出中停用常驻 daemon，生成 `build/android/PixelGameDemo-debug.apk` 并输出字节数和 SHA-256。它检查包名 `org.pixelgamedemo.vs1`、最低 API 26（Android 8）、横屏、`arm64-v8a` 与 `x86_64`、debug 标记和签名，并核验默认场景、角色和触屏资源已打包。单独复查可调用 `scripts/verify_android_apk.ps1`。

APK 内的 `assets/BUILD_INFO.txt` 记录构建时的 Git SHA 和工作区状态。同目录的 `PixelGameDemo-debug.apk.json` 可作下一次导出的 `-BaselinePath`，按 APK SHA-256 对比原始字节差和增长最大的压缩条目。候选导出用 `-RequireClean`，复查候选包时用 `-BuildSha <完整候选 SHA>`，校验器会与包内 SHA 比对。旧包没有构建记录时，独立复查会显示 `build_sha=unknown`。

若脚本报告 Android 模板残缺，将现有 `android/` 改名备份后重跑命令，Godot 会重新解包。

```powershell
adb install -r build/android/PixelGameDemo-debug.apk
adb shell am start -n org.pixelgamedemo.vs1/com.godot.game.GodotApp
```

游戏内部以 640×360 的逻辑视口渲染，再按能放进设备屏幕的最大整数倍放大，屏幕多出的部分留黑边；设备的物理分辨率因机型而异，不等于 640×360。用左侧摇杆移动，右侧两个按钮跳跃和挥砍。官方模板中的两套 ABI 均会进入 APK。生成的 `android/`、签名文件和 `build/` 保留在本地。

双 ABI debug APK 扣除两套 Godot 与 C++ 运行库的包内压缩字节后，内容须 ≤55,000,000 字节。其他库、DEX 和封装开销计入。验包报告列出 SHA-256、整包、引擎、内容、限额和余量，另列压缩参考与未压缩条目总和。真机仍要求最低完整秒 ≥45 FPS、TOTAL PSS ≤250 MB，单次采样写入已忽略的 `reports/`。

### CI（GitHub Actions）

工作流 `.github/workflows/ci.yml` 在 `windows-2022` 上提供两个具名检查，每个作业都独立检出代码并检查 `.godot`、`build`、`reports` 尚未生成。

- **Clean checkout tests**：先校验派发入口，再调用 `scripts/run_tests.ps1` 并断言产生非空 JUnit。
- **Windows export gameplay smoke**：先做资源导入，再调用 `scripts/smoke_windows_export.ps1` 执行导出玩法与包内资源断言。

工具链从 [Godot 官方 4.3-stable 发布页](https://github.com/godotengine/godot-builds/releases/tag/4.3-stable) 下载，按脚本中固定的官方 SHA-512 校验。导出作业将 Windows release 模板安装到编辑器的自包含目录。两项检查都通过绝对路径调用 Godot，JUnit 和证据日志保留 7 天，工作流权限仅为 `contents: read`。

`Android candidate` 在影响运行时或导出链的 PR 和 `main` 推送上构建真实 debug APK，并下载最近一份可用的主线验包报告作为体积基线。没有历史报告时，首条 `main` 验包记录建立基线。API 34 x86_64 模拟器安装同一候选包后执行 24 节点触屏烟测，设备报告带 APK SHA-256 和分列的采样数据。FPS 和 PSS 的发布验收仍用目标设备运行取证脚本的默认模式。

### 派发校验

在仓库根目录使用 Python 3.10 或更新版本。Claude 项目 hook 检查匹配 `Agent` / `Task` 的调用是否显式填写模型和推理强度，内置子代理的豁免名单见 `scripts/hooks/require_agent_params.py`。Orca 通过下方包装脚本启动时复用参数校验，`--` 后原样传入 Orca 参数。直接调用 Orca 使用其原生参数规则。

```text
python -B scripts/hooks/dispatch_worker.py --agent codex --model gpt-6.2-sol --effort medium -- --task <task_id> --worktree current
python -B -m unittest discover -s scripts/hooks -v
```

本地可用 `git config --local core.hooksPath .githooks` 启用提交前检查。已有自定义 hooksPath 的检出应把上面的测试命令加入现有 pre-commit。CI 会运行同一测试命令，即使检出未启用本地 Git hook。
