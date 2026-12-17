# 阶段 7 机械门禁前置接线方案

本文承接阶段 6 G8 复盘（`docs/retro/retro_#124-#133_stage6_meta_progression.md:34-45,92-99`）的 Backlog，基于 `main@6c8d620` 核对现有 CI 与本地钩子的实际缺口。目标是在阶段 7 资产、文本与 UI 代码高频变更前，将已验证的机械规则全部交给确定性脚本与 CI 自动拦截。

## 现状核对（`main@6c8d620`）

| 门禁项 | 现有脚本 | `.githooks/pre-commit` | `.github/workflows/ci.yml` | 缺口说明 |
| :--- | :--- | :--- | :--- | :--- |
| 归档只读守卫 | `scripts/hooks/check_archived_readonly.py` | 已接入 | 已接入（PR） | 正常 |
| 音频清单与预算 | `scripts/tools/check_audio_budget.py` | 仅跑单测 | 已接入 | 正常 |
| 工具与钩子单测 | `unittest discover -s scripts/hooks / tools` | 已接入 | 已接入 | 正常 |
| 美术预算门禁 | `scripts/tools/check_art_budget.py` | 未直接运行 | **未接入** | 仅靠人工执行，超预算 PNG 可直接合入 |
| 像素质量门禁 | `scripts/tools/check_art_quality.py` | 未直接运行 | **未接入** | 非整数网格、错误留白或路径失配不会被 CI 拦下 |
| UI 字库子集检查 | `scripts/tools/subset_ui_font.py --check` | 未接入 | **未接入** | 阶段 6 靠任务书人工提醒，阶段 7 新增图鉴/UI 文本极易漏字 |
| Godot 4.3 API 护栏 | **无脚本**（仅 `AGENTS.md` 表格） | 未接入 | 未接入 | 外部技能按 4.7 编写，阶段 7 密集写音频/Shader/UI 易误引入 4.4+ API |
| 主流程无头烟测 | `scenes/demo/run_flow_smoke.tscn` | 未接入 | 仅在 30 分钟级 `windows-export-smoke` 运行 | UI 或抽池改动要等导出完成后才暴露断链（`R6-1`、`R6-2`） |

## 改造项 1：将 3 项已有离线门禁接入 CI

在 `.github/workflows/ci.yml` 的 `clean-checkout-tests` job 中，`Install sprite baking test dependency`（已安装 `Pillow==12.2.0` 与 `numpy==2.2.6`）之后、安装 Godot 之前，新增以下 3 步：

```yaml
      - name: Check art budget
        run: python -B scripts/tools/check_art_budget.py

      - name: Check art quality
        run: python -B scripts/tools/check_art_quality.py

      - name: Check UI font subset coverage
        run: python -B scripts/tools/subset_ui_font.py --check
```

### 配套检查点

- 确认 `check_art_quality.py` 在 `windows-2022` runner 仅安装 `Pillow` + `numpy` 的环境下零缺失依赖（若 `pixel_qa.py` / `sheet_qc.py` 需要额外包，在 `ci.yml` 锁定版本号）。
- 确认 `subset_ui_font.py --check` 是否依赖 `fonttools`；若需要，在 `ci.yml` 的 Python 依赖安装步骤一并锁定版本。
- 同步将这 3 条快速检查（均为毫秒至秒级）评估加入 `.githooks/pre-commit`，保证本地提交与 CI 门禁口径一致。

## 改造项 2：新增 Godot 4.3.stable 禁用 API 静态扫描脚本

将 `AGENTS.md` 中的机械规则转化为 `scripts/hooks/check_godot43_api.py`（附单元测试 `scripts/hooks/test_godot43_api.py`），扫描 `scripts/`、`tests/`、`prototypes/` 下的 `.gd` 与 `.gdshader` 文件，同时检查是否意外提交 `.gd.uid` / `.gdshader.uid` 伴随文件。

### 首批检测规则清单

| 规则 ID | 匹配模式（忽略注释行） | 报错提示与 4.3 替代写法 |
| :--- | :--- | :--- |
| `G43-AUDIO-LINEAR` | `\bvolume_linear\b`、`\bset_bus_volume_linear\s*\(` | 4.4+ API，改用 `volume_db = linear_to_db(v)` 或 `AudioServer.set_bus_volume_db()` |
| `G43-TYPED-DICT` | `\bDictionary\s*\[` | 4.4+ 强类型字典语法，改用无类型参数 `Dictionary` |
| `G43-ABSTRACT` | `@abstract\b` | 4.5+ 注解，改用常规基类约定 |
| `G43-DUP-DEEP` | `\bduplicate_deep\s*\(`、`\bDEEP_DUPLICATE_ALL\b` | 4.5+ API，改用 `duplicate(true)` 并显式克隆嵌套字段 |
| `G43-SCENE-API` | `\.scene_changed\b`、`\bchange_scene_to_node\s*\(` | 4.5+/4.6+ API，改用 `change_scene_to_file()` / `change_scene_to_packed()` 或 `RunController` 切换 |
| `G43-TWEEN-AWAIT` | `\btween_await\s*\(` | 4.7+ API，改用 `await tween.finished` |
| `G43-CONTROL-46` | `\bpivot_offset_ratio\b`、`\boffset_transform_`、`\bVirtualJoystick\b` | 4.6+/4.7+ API，改用 `pivot_offset = size / 2` 与现有 `touch_controls.tscn` |
| `G43-ONEWAY-DIR` | `\bone_way_collision_direction\b` | 4.7+ API，4.3 通过旋转碰撞节点调整方向 |
| `G43-SCRIPT-UID` | 仓库中出现 `*.gd.uid` 或 `*.gdshader.uid` | 4.4+ 元数据伴随文件，4.3 不应生成或提交 |

### 接入与文档瘦身

- 接入 `.githooks/pre-commit` 与 `.github/workflows/ci.yml` 的 `clean-checkout-tests`。
- 门禁生效后，可将 `AGENTS.md` 中的 9 行长表格压缩为指向 `scripts/hooks/check_godot43_api.py` 的简短说明，降低上下文占用。

## 改造项 3：前置源码无头 `run_flow_smoke.tscn` 烟测

### 问题背景

在阶段 6 中，PR `#140`（抽池改动）与 PR `#141`（三步换武器 UI 改动）都在 `scripts/run_tests.ps1` 全绿后推送，却在 20 分钟以上的 `windows-export-smoke` 阶段才暴露 `run_flow_smoke.tscn` 失败。

### 实施方案

- 在 `.github/workflows/ci.yml` 的 `clean-checkout-tests` 中，紧随 `Run tests (scripts/run_tests.ps1)` 之后，直接用已下载的 `$env:GODOT_BIN` 对源码工程运行一次无头 `run_flow_smoke.tscn`（使用临时目录作为 `smokeSaveRoot`，无需等待导出模板与打包）：

```powershell
$smokeSave = Join-Path $env:RUNNER_TEMP 'src-run-flow-smoke'
New-Item -ItemType Directory -Path $smokeSave -Force | Out-Null
& $env:GODOT_BIN --headless --path . --fixed-fps 60 res://scenes/demo/run_flow_smoke.tscn -- $smokeSave
```

- 校验退出码为 `0` 且标准输出包含通关/重开关键标记，在 10 到 20 秒内拦截主流程、UI 交互步数与抽池断链。
- 保留 `windows-export-smoke` 对最终导出 EXE/PCK 的完整验证，两者职责互补。

## 改造项 4：两项低成本稳定性补丁（可选同 PR 落地）

1. **`dispatch_worker.py` `.git/index.lock` 守卫（`R6-3`）**：在 `scripts/hooks/dispatch_worker.py` 调用 `git worktree add` 前检查 `.git/index.lock` 是否存在，等待短超时或输出明确错误，避免父仓同步与建树并发撞锁。
2. **定位无头退出 4 资源未释放根源（`R6-4`）**：在本地带 `--verbose` 运行单条 gdUnit4 用例，定位退出时残留的 4 个 `ObjectDB` / 资源引用（优先排查 `UiFont.FONT` 静态缓存、动态创建的 `ShaderMaterial` 或 `SpriteFrames` 缓存），消除全绿后偶发 signal 11 导致的 CI 重跑噪音。

## 前置 PR 验收命令清单

```powershell
# 1. 离线质量与静态检查
python -B scripts/hooks/check_godot43_api.py
python -B scripts/tools/check_art_budget.py
python -B scripts/tools/check_art_quality.py
python -B scripts/tools/check_audio_budget.py
python -B scripts/tools/subset_ui_font.py --check

# 2. 钩子与工具单测
python -B -m unittest discover -s scripts/hooks -v
python -B -m unittest discover -s scripts/tools -v

# 3. Godot 无头单测与源码烟测
pwsh -NoProfile -File scripts/run_tests.ps1 -Godot $env:GODOT_BIN
& $env:GODOT_BIN --headless --path . --fixed-fps 60 res://scenes/demo/run_flow_smoke.tscn -- "$env:TEMP\src-smoke"
```
