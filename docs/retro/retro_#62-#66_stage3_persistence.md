# 复盘｜阶段 3 持久化（#62–#66）

阶段 3 是首个完整受益于阶段 2 复盘硬化（双端运行时清单、APK 增量归因、托管 Android 模拟器烟测、派发校验包装器）的阶段：5 张实施票（`#62–#66`）**零合并冲突、零模型降级切换、零字库扩容**完成全量交付，并在 Windows 跨进程冷启、MuMu 12（Android 15）与 GitHub Actions Android API 34 模拟器上均通过两次 `adb shell am force-stop` 强杀冷启恢复与 24 节点闭环验收。

> 证据截止：2026-12-08。本文总结阶段 3（`#62–#66`）的一手交付证据、验证数据与下阶段可落地改进项；未在本轮实施的改进项明确标为「建议」。

## 交付范围与证据索引

| 票号 / PR | 范围 | 合并提交（`main`） | 核心产出 |
|---|---|---|---|
| G1–G5 文档 / [PR #67](https://github.com/Endercloud001/PixelGameDemo/pull/67) | 访谈、两轮调研、ADR-0004、规格与拆票 | `9f2cd48` | `docs/grilling/2026-12-08-stage3-grilling.md`、`docs/ADRs/0004-persistence-partition-and-atomic-save.md`、两份调研文档与规格工单 |
| T1 (`#62`) / [PR #68](https://github.com/Endercloud001/PixelGameDemo/pull/68) | `SaveStore`、`SaveSchema`、原子写入与五态读盘 | `47df0ca` | `scripts/persistence/save_schema.gd`、`save_store.gd`、`tests/test_save_store.gd`（+20 用例） |
| T2 (`#63`) / [PR #69](https://github.com/Endercloud001/PixelGameDemo/pull/69) | 局外存档与三栏位终局幂等结算事务 | `0062d7c` | `scripts/persistence/meta_save_store.gd`、`settlement_coordinator.gd`、`tests/test_meta_settlement.gd`（+12 用例） |
| T3 (`#64`) / [PR #70](https://github.com/Endercloud001/PixelGameDemo/pull/70) | 9 态局内检查点续跑与切后台生命周期 | `ed2db0b` | `scripts/persistence/run_save_codec.gd`、`run_controller.gd`、`run_state.gd`、`tests/test_run_persistence.gd`（+11 用例） |
| T4 (`#65`) / [PR #71](https://github.com/Endercloud001/PixelGameDemo/pull/71) | `TitleView`、`SaveSlotView`、终局入账与字库守卫 | `d2c6785` | `scripts/ui/save_menu_view.gd`、`title_view.gd`、`save_slot_view.gd` 及全套 UI/测试/入口适配 |
| T5 (`#66`) / [PR #72](https://github.com/Endercloud001/PixelGameDemo/pull/72) | 双端冷启烟测、Android 强杀续跑与包体门禁 | `59149b2` | `data/runtime_manifest.json`、`run_flow_smoke.gd`、`smoke_windows_export.ps1`、`run_android_24_nodes.py`、`android_touch_smoke.sh` |

- **全量自动化测试**（主线最终 `59149b2` / 候选 `221738d`）：Godot 无头测试 **54 套件 513/513 通过**（0 错误、0 失败、0 orphan，含 `test_ui_font_coverage.gd` 零缺字），`scripts/hooks` **26/26** 通过，`scripts/tools` **86/86** 通过。
- **双端包体三口径**（来源：`reports/stage3-t5-evidence/acceptance.md`，候选提交 `221738d`，`build_dirty=false`）：
  - **Windows 单 EXE**：原始产物 `85,063,488 / 90,000,000` 字节（Deflate ZIP `30,853,722` 字节；展开口径 `85,063,639` 字节）；双进程烟测通过主界面 → 3 栏位 → 非法种子拦截 → 24 节点 → 入账 12 M → 同种子重开 → 第二进程冷启恢复 12 M 与战前地图。
  - **Android 双 ABI debug APK**：原始产物 `54,477,301 / 55,000,000` 字节（余量 **`522,699` 字节**；Deflate ZIP `53,785,668` 字节；未压缩条目总和 `156,789,451` 字节）。对照阶段 2 主线基线 `8ef641f`（`54,413,510` 字节）仅净增 `63,791` 字节（持久化 `+31,726`、UI `+11,410`、运行控制 `+9,541`、演示脚本 `+7,016`、容器与其他 `+4,098`），**字体与原生库增量为 0**。
- **设备与模拟器实测**（`force_stop_resume` 明确区分于真实 LMK 回调顺序）：
  - **MuMu 12（Android 15）**：同包（APK SHA-256 `3219D72A...84C823D`）执行 `--gameplay-only --verify-force-stop-resume` 退出码 `0`：24 节点、12 场战斗、地图态与战中各一次 `adb shell am force-stop` 冷启读档恢复、同种子重开全部通过；89 个 Godot 完整秒最低 **53 FPS**（`≥ 45`），PSS 峰值 **235,124,736 字节**（`≤ 250 MB`），SurfaceFlinger 完整秒为 0（保持空值不回填）。
  - **GitHub Actions Android API 34 x86_64 模拟器**：PR #72 两轮 `Android touch gameplay smoke`（含 `--verify-force-stop-resume`）均通过（4m39s / 4m30s）。

## 做得好的地方（继续保持）

1. **G3 两轮实证调研彻底消灭了高成本返工**：
   - 首轮用 Godot 4.3 Windows 原生探针实测证实 `DirAccess.rename_absolute()` 覆盖前会先 `remove(dest)`，从源头否决了「直接 move 主档到 `.bak`」方案；
   - 二次调研用 Python 状态模型复现了单一 `last_settled_run_id` 在 `A→B→A` 跨栏场景下的重算漏洞（余额 `9 → 13`），推动改用固定 3 槽 `settled_run_ids_by_slot` + 局外 `.bak` 同代镜像；
   - 提前对 19 条极简候选文案（74 唯一字符）跑 TTF `cmap` 覆盖扫描，实现了全阶段 **0 缺字、0 字节字库增量**。
2. **严格的 DAG 拆票与零文件冲突并行**：
   - T1 先把 `SaveStore` / `SaveSchema` 的五态、镜像、隔离与按序删除契约落稳并合入 `main`；T2（纯局外结算）与 T3（纯局内检查点与生命周期）得以并行实施且零文件冲突。
3. **入口变更的 CI 烟测前置协同**：
   - 吸取阶段 2 教训，在 T4 改变 `run.tscn` 首屏为 `TitleView` 时提前识别出 PR 必跑的 `run_flow_smoke.gd` 与 `run_android_24_nodes.py` 入口依赖并在 T4 同步最小穿通，使 T4 PR 一次性 4/4 CI 全绿，T5 得以专注完善双进程冷启、两次 `force-stop` 强杀恢复与入包清单。
4. **统一 `dispatch_worker.py` 派发与 40 位基线 SHA 契约**：
   - 阶段 3 全部 5 轮实施 worker 均使用 `--spec-file` 与精确 40 位基线 SHA 派发，无一次出现引号转义、基线错配或工作树选择器失效。

## 暴露的问题与改进建议

### P1｜GitHub `windows-2022` runner 偶发 Godot `Safe save failed` 锁 `packtmp`

- **证据**：PR #72 首轮 CI 中 `Windows export gameplay smoke`（run `48077237745` / job `147515357285`）在 3 次导出重试中均报 `ERROR: Safe save failed... Cannot remove non-existent file or directory: .../editor_data/cache/packtmp`，而推送空提交重跑（run `48079187550`）后 59s 一次通过。
- **根因**：GitHub 托管 Windows runner 上的 Defender 实时扫描偶发短暂锁住 Godot 4.3 导出缓存 `packtmp`，而现有 3 次重试间隔较短，未能跨过同一次文件锁窗口。
- **建议（未实施）**：在 `scripts/smoke_windows_export.ps1` 的导出重试中加入短暂退避（如 3–5 秒）或清理残留 `editor_data/cache/packtmp`；同时在 CI 无头临时 `editor_settings-4.3.tres` 中评估关闭 `filesystem/on_save/safe_save_on_backup_then_rename`，降低托管 Windows 导出偶发抖动。

### P2｜阶段 4 前需拍板跨阶段高优议题：`320×180` 逻辑分辨率汉字清晰度

- **证据**：用户在本阶段 G1 访谈与实机体验中反馈 `320×180` 逻辑分辨率下汉字过糊、难以辨认（见 `docs/grilling/2026-12-08-stage3-grilling.md` Q10 与 `docs/plans/game_development_roadmap.md` §8）。
- **建议（未实施）**：在启动阶段 4（武器与构筑广度）前，先由用户确认是否单开 UI 呈现/视口清晰度专项评估（如高分 UI 层 vs 像素游戏层分离，或保持整数缩放同时评估字号与包体余量 `522 KB` 约束）。
