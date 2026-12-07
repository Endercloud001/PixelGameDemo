# 子代理派发约定

## 选路由

架构和手感参数的取舍由主控决定。Claude 自定义子代理按下表显式填写 `model` 和 `effort`，在 `description` 开头标注 `[model/effort]` 供回看日志。

| 任务 | `model` | `effort` |
|---|---|---|
| 技术调研、方案撰写、规格、工单、实现 | `sonnet` | `medium` |
| 文件整理、格式化 | `haiku` | `low` |

Orca 按目标客户端支持的值和任务指定的配置选模型。支持模型与推理强度选择的新 worker 走 [README 的派发校验入口](../../README.md#派发校验)。项目校验检查显式参数是否为空，路由由主控核对。

## 写任务

每次只派一个可验收的目标，最多列三项并列工作。首段说明任务在游戏项目中的实际用途，注明基线、工作树、改动范围、产出路径和验证命令。描述玩法时沿用规格与术语表的用词。

Orca 返回 `ready` 后，由 worker 开工时报告任务 ID、实际模型及推理强度、工作树路径和分支。任务涉及运行、测试或导出时带上实际 Godot 版本。主控收到报告并确认任务正文已送达后，再把任务视为开工。

切开发 worktree 前先确认规格已入库：`G5` 确认并发布 Issue 前，先把本阶段规格与路线图 PR 合入 `main`，让所有实施 worktree 从同一含最新规格的基线切出（见[路线图 §3.2](../plans/game_development_roadmap.md)）。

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

回报总长不超过 25 行，过程细节写入产出文件。

1. **产出**列文件路径与行数，有提交时附 SHA。
2. **结论**最多五条，每条一行。
3. **需拍板**最多三条，每条附推荐项。
4. **风险或阻塞**为空时填「无」。
5. **验证证据**列实际命令、原始退出码或关键输出；有 JUnit、日志或截图时附 `reports/<run-id>/` 下的相对路径。

主控先读产出文件的前 30 行与回报点名的章节，再按验收缺口检查差异和证据。批次集成前独立复核干净检出和发布候选。

## 审查边界

worker 只交付实现、TDD 与单/集成测试证据，不承担双轴审查；验收回报不需要也不应重复声明「未跑双轴 `code-review`」。双轴 `code-review`（Standards + Spec）与「阶段 × 动作」矩阵回归统一由主控在集成前执行，发现问题时再由主控决定回退或追加派发。
