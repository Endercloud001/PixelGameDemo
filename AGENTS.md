# AGENTS.md

项目使用 Godot 4.3、GDScript 和 Compatibility 渲染器。

项目文档、Issue 和 Git 提交说明使用简体中文，代码标识符、引擎 API 和文件路径使用英文。

- 派发子代理前读[派发约定](docs/agents/subagent-dispatch.md)。
- 启动新阶段或收口阶段时使用项目级 skill：[阶段启动](docs/agents/skills/stage-start.md)（`pixelgame-stage-start`）与[阶段收口](docs/agents/skills/stage-closeout.md)（`pixelgame-stage-closeout`）。
- 运行、测试、导出或查找项目文档时读 [README](README.md)。

## 外部游戏开发技能边界（`awesome-gamedev-agent-skills`）

本项目可按需加载 `awesome-gamedev-agent-skills` 中的 Godot 2D、音频、着色器、UI、资产 QA 与性能调优技能，但必须遵守以下优先级与职责边界：

1. **流程控制权归本项目所有**：阶段推进、需求访谈（G1）、原型隔离（G2）、规格编写（G4）、拆票（G5）、TDD 实施（G6）、双轴评审（G7）与复盘（G8）严格遵循 `docs/plans/game_development_roadmap.md` 中的 Matt 工作流、p-stack 原则以及项目级 `pixelgame-stage-start` / `pixelgame-stage-closeout` 技能。
2. **禁止覆盖项目真相源与规范**：外部技能仅在具体子系统实现或技术调研时作为领域参考加载，不得替代或绕过 `docs/ADRs/`、`GLOSSARY.md`、`docs/guides/art_collaboration_pipeline.md`、GitHub Issues/PR 真相源以及 `scripts/run_tests.ps1` + `evidence_guard.py` 验收门禁。
3. **美术与测试管线以本项目为准**：使用 `create-game-assets` 时仅复用其 Raster QA 检查与资产许可/AI 披露记录规范，美术生产与预算门禁仍以 ADR-0008 与 `check_art_budget.py` 为准；自动化测试统一走 `scripts/run_tests.ps1`（gdUnit4），不引入平行测试框架。
4. **控制路由触发时机**：仅当任务涉及新子系统（如音频总线、`TileMapLayer`、2D Shader、UI 布局、性能定性或商店导出）时调用外部技能路由器；已处于单票实施上下文内且不切换领域时，不重复触发路由。

## 离线音频管线（`earshot`）边界

阶段 7 的 SFX 离线烘焙与音频质检使用 `Leonxlnx/earshot`，项目自有技能与覆写规则见 [earshot 技能](docs/agents/external-skills.md#earshot-技能与音频环境)。外部技能正文只在处理音频任务时加载，本节规则始终优先：

1. **隔离环境**：`earshot` 只装入仓库根目录已忽略的 `.venv-audio/`，从 GitHub `Leonxlnx/earshot` 安装 `earshot[mcp,measure]` 轻量档，不写入全局 Python，也不从 PyPI 安装同名无关包。
2. **BGM 红线**：`earshot` 不用于生成任何 BGM；BGM 由外部作曲、DAW 或 CC0 曲库产出，`earshot` 对 BGM 仅可用 `earshot measure` 做响度、频谱与循环缝质检。
3. **SFX 唯一落盘路径**：正式 SFX 先登记到 `data/audio_spec.json`，再由 `scripts/tools/bake_audio_sfx.py` 离线烘焙为 `22050 Hz / 16-bit Mono WAV` 写入 `assets/audio/`；临时 `.wav` 留在临时目录或 `reports/` 做候选试听。
4. **音频门禁**：每次修改 `data/audio_spec.json`、烘焙脚本或 `assets/audio/` 下的资产后，运行 `python -B scripts/tools/check_audio_budget.py`，退出码非零即停下修复。Godot 音频代码遵守下节 API 护栏（音量统一 `linear_to_db`）。
5. **技能分工与阶段 7 闸门**：`earshot` 只负责离线 SFX 生产与测量，`audio-design` 提供混音、响度与自适应音乐口径，`godot-audio` 提供 Godot 4.3 音频节点、总线与导入设置；G1–G8 仍由 Matt 工作流与 `pixelgame-stage-start` / `pixelgame-stage-closeout` 主持，`earshot` 只在 G2 候选试听、G4 契约、G6 烘焙与 G7/G8 证据中作为工具。

## Agent Sprite Forge（`third_party/agent-sprite-forge`）边界

1. **仅限美术生产与离线 QA**：制作母版、动画、色板、视差、TileSet 或特效前读 [ASF 美术操作手册](docs/guides/asf_art_pipeline.md)。中间产物仅放 `art_work/`。
2. **引擎与验收沿用项目规范**：禁用 ASF Godot 导出器。动画交给 `SpriteMetadataLoader`，巨型 Boss 交给 `ModularRigController`。ASF 检查不能替代 `scripts/tools/check_art_budget.py` 或下方 Godot 4.3 护栏。

## Godot 4.3.stable API 护栏

外部技能默认按 Godot 4.7.x 编写示例。本项目工具链锁定为 **Godot 4.3.stable + GDScript + Compatibility 渲染器**，任何生成代码与审查均须遵守以下兼容护栏，禁止引入 Godot 4.4–4.7 新增 API：

| 领域 | 禁止使用的 4.4–4.7 API / 假定 | Godot 4.3.stable 替代写法与规则 |
| --- | --- | --- |
| 音频音量 | `AudioStreamPlayer.volume_linear`、`AudioServer.set_bus_volume_linear()`（4.4+） | 使用 `volume_db = linear_to_db(v)` 与 `AudioServer.set_bus_volume_db(bus_idx, linear_to_db(v))` |
| GDScript 类型与语法 | 强类型字典 `Dictionary[K, V]`（4.4+）、`@abstract`（4.5+）、可变参数 `..._args`（4.5+） | 使用无类型参数 `Dictionary`、常规基类约定与显式参数列表或 `Array` |
| 资源拷贝 | `Resource.duplicate_deep()`、`DEEP_DUPLICATE_ALL`（4.5+） | 使用 `duplicate(true)`，并在涉及嵌套子资源时显式克隆需要隔离的字段 |
| 场景切换 | `SceneTree.scene_changed`（4.5+）、`change_scene_to_node()`（4.6+） | 使用 `change_scene_to_file()`、`change_scene_to_packed()` 或项目现有 `RunController` 节点切换机制 |
| 补间与动画 | `Tween.tween_await()`、`AwaitTweener.set_timeout()`（4.7+） | 使用 `await tween.finished` 配合显式 `SceneTreeTimer` 处理超时 |
| UI 控件与触屏 | `Control.pivot_offset_ratio`（4.6+）、`Control.offset_transform_*`（4.7+）、内置 `VirtualJoystick`（4.7+） | 布局完成后显式设置 `pivot_offset = size / 2`；触屏控件沿用 `scenes/ui/touch_controls.tscn` |
| 2D 单向碰撞 | `CollisionShape2D` / `CollisionPolygon2D.one_way_collision_direction`（4.7+） | 4.3 仅支持沿形状局部上方阻挡，需通过旋转形状节点调整方向 |
| 资源元数据 | 为 `.gd` / `.gdshader` 强行生成或校验 `.uid` 伴随文件（4.4+） | 4.3 不为脚本与着色器生成 `.uid` 文件，路径检查以 `res://` 实际存在为准 |
| 物理与渲染 | 默认 Jolt 3D 物理配置、`Forward+` 专属着色器特性 | 本项目为 2D + `Compatibility` 渲染器，所有 Shader 须在无头及 Compatibility 模式下验证通过 |

执行任何外部技能提供的代码或无头检查脚本前，先在 `project.godot` 的 `4.3` 语境下做静态核对，并通过 `scripts/run_tests.ps1` 验证无解析错误与孤儿节点警告。
