# PixelGameDemo

一个横版、2D、像素风的动作冒险 Roguelike 小游戏。

- 目标平台：Windows PC 与 Android / iOS 手机
- 画风：可爱、温馨的像素风
- 第一原则：**流畅永远高于堆砌视觉效果**
- 技术栈：Godot 4.x + GDScript，Compatibility 渲染器

## 文档结构

| 目录 | 用途 |
|---|---|
| `docs/plans/` | 构想、启动计划、迭代计划 |
| `docs/research/` | 技术调研与一手来源记录 |
| `docs/ADRs/` | 架构与选型决策记录 |
| `docs/grilling/` | 需求访谈记录 |
| `docs/specs_and_tickets/` | 规格与任务拆分 |
| `docs/created_by_human/` | 用户手写、不作为 agent 产出维护的原始资料 |
| `docs/archived/` | 已废弃但保留追溯的文档 |

## 当前状态

工程骨架已搭好：Godot 4 工程、320×180 几何占位房间、gdUnit4 headless 测试链路。玩法尚未开始。

- 构想：[`docs/plans/basic_idea.md`](docs/plans/basic_idea.md)
- 启动计划：[`docs/plans/minimal_bootup_plan.md`](docs/plans/minimal_bootup_plan.md)
- 引擎与技术调研：[`docs/research/engine_and_tech_survey.md`](docs/research/engine_and_tech_survey.md)

## 运行

工具链版本：**Godot 4.3.stable**，**gdUnit4 4.3.1**（以 `addons/gdUnit4` 入库）。

- 用 Godot 4.3 打开本目录下的 `project.godot`，按 **F5** 直接进入本切片房间。窗口默认 960×540（320×180 的 3 倍整数缩放），像素保持锐利。
- 运行全部自动化测试（headless，不需要窗口）：

  ```powershell
  powershell -ExecutionPolicy Bypass -File scripts/run_tests.ps1
  ```

  首次在新检出的目录运行时，脚本会先做一次无窗口资源导入再执行测试；导入失败会直接以非零退出码结束，不会跑测试。Godot 不在 PATH 时用 `-Godot <Godot 可执行文件路径>` 指定。

  退出码：`0` 全部通过，`100` 有失败或错误，`101` 有孤儿节点警告。JUnit 报告写在 `reports/report<NN>/results.xml`（`reports/` 已被忽略）。

- **gdUnit4 编辑器插件默认关闭**：启用后 Godot 4.3 在 `--headless --import` 退出时会段错误（导入本身已完成）。命令行测试不依赖该插件；需要在编辑器里用 gdUnit4 面板时，在「项目设置 → 插件」手动勾选即可。
