# 阶段 3：持久化与多栏位续跑 —— 工单映射（已发布 `#62–#66`）

> **状态**：G5 拆票草案已获用户确认并发布为 GitHub Issues `#62–#66`（`ready-for-agent`，`sync_issue_deps.py --apply` 校验 `FAIL=0`，2026-12-08）；后续实时进度与验收证据只保留在 GitHub Issue / PR，本映射不在实施中双向回写。
> **来源规格**：[阶段 3 本地规格](stage-3-persistence.spec.md)（G4 4 条测试接缝与 G5 5 票粒度/阻塞边均已获用户确认）。
> **Issue 映射**（`T1–T5` → 真实 Issue 号与原生 `blockedBy`）：
> - `T1` → [#62](https://github.com/Endercloud001/PixelGameDemo/issues/62)（无前置阻塞）
> - `T2` → [#63](https://github.com/Endercloud001/PixelGameDemo/issues/63)（`blockedBy`: #62）
> - `T3` → [#64](https://github.com/Endercloud001/PixelGameDemo/issues/64)（`blockedBy`: #62）
> - `T4` → [#65](https://github.com/Endercloud001/PixelGameDemo/issues/65)（`blockedBy`: #63, #64）
> - `T5` → [#66](https://github.com/Endercloud001/PixelGameDemo/issues/66)（`blockedBy`: #65）

---

## 1. 依赖分层与阻塞边理由

### 分层依赖图（最小直接阻塞边，无传递边、无平切）

```text
L0    T1（持久化存储与原子写入底座：SaveStore、JSON 信封、Schema 迁移与故障回退）
      │
      ├─ L1a  T2（局外存档与三栏位终局幂等结算事务）                                   ← Blocked by: T1
      │
      └─ L1b  T3（RunState / RunController 局内检查点续跑核心与切后台生命周期）        ← Blocked by: T1
              │
L2    T4（简要主界面 TitleView 与 3 栏位选择层 SaveSlotView 端到端闭环 + 字库守卫）   ← Blocked by: T2, T3
      │
L3    T5（双端导出烟测、Android 24 节点与杀后台续跑适配及包体门禁验收）                ← Blocked by: T4
```

### 直接阻塞边必要性与去传递边说明

| 工单 | 直接 Blocked by | 为什么该直接依赖不可省 / 为什么不加传递边 |
| --- | --- | --- |
| `T1` (`#62`) | 无（可立即开始） | 建立双端安全原子写入（`.tmp` → 有效主档拷贝 `.bak.tmp` 校验替换 `.bak` → 替换主档）、五态读盘与信封迁移底座，是全部下游局内/局外持久化的共同基线 |
| `T2` (`#63`) | `#62` | 局外存档 `meta_save.json`（`meta_currency` + 3 槽 `settled_run_ids_by_slot`）、终局四步幂等结算与 `.bak` 镜像更新直接基于 `T1` 原子写与 `.corrupt` 保留能力；与 `T3` 无共享文件冲突，可并行 |
| `T3` (`#64`) | `#62` | `RunState` / `RunController` 的 9 态 `resume_phase` 校验、全前台写盘点、战中不落盘与 `NOTIFICATION_APPLICATION_PAUSED` 冻结计时补写直接复用 `T1` 底座；与 `T2` 并行 |
| `T4` (`#65`) | `#63`, `#64` | 在 `run.tscn` 内新增 `TitleView` 与 `SaveSlotView` 串联 `T2` 局外余额/对账/只读兜底与 `T3` 3 栏位续跑核心，并适配 `test_run_flow.gd` 与字库覆盖扫描；因 `T2`/`T3` 均阻塞于 `T1`，不重复列 `#62` 传递边 |
| `T5` (`#66`) | `#65` | 双端导出烟测（`run_flow_smoke.gd` / `smoke_windows_export.ps1`）、Android 24 节点与强杀冷启续跑脚本（`run_android_24_nodes.py`）及同 SHA 包体门禁必须基于 `T4` 完整主界面与 3 栏位入口验证；不重复列上游传递边 |

---

## 2. 规格故事覆盖对照

| 工单 | 覆盖的用户故事编号（见[阶段 3 本地规格](stage-3-persistence.spec.md)） |
| --- | --- |
| `T1` (`#62`) | 14, 15, 16, 17, 18 |
| `T2` (`#63`) | 12, 13, 16, 18 |
| `T3` (`#64`) | 6, 7, 8, 9, 10, 11, 17, 18 |
| `T4` (`#65`) | 1, 2, 3, 4, 5, 15, 16, 19 |
| `T5` (`#66`) | 18, 19（及 Testing Decisions 接缝 3、4 的双端真实导出与包体硬门禁） |

---

## 3. 工单摘要（完整验收标准与代码参考指导以 GitHub Issue 为准）

- **T1 → [#62](https://github.com/Endercloud001/PixelGameDemo/issues/62)**：纯 GDScript `SaveStore`、统一 JSON 信封、规避 Windows 4.3 `rename_absolute()` 双空窗的原子写入、五态读盘与 `vN -> vN+1` 显式迁移。
- **T2 → [#63](https://github.com/Endercloud001/PixelGameDemo/issues/63)**：`meta_save.json`（`meta_currency` + 3 槽 `settled_run_ids_by_slot`）、终局四步幂等结算、局外 `.bak` 镜像、启动自动对账与双损坏只读兜底。
- **T3 → [#64](https://github.com/Endercloud001/PixelGameDemo/issues/64)**：9 态 `resume_phase` 局内快照严格校验、Q1=B 全前台写盘与防 SL 守卫、`RunController.resume_run()` 冷启重建、战中强杀回战前地图态与后台暂停冻结计时补写。
- **T4 → [#65](https://github.com/Endercloud001/PixelGameDemo/issues/65)**：保留 `run.tscn` 主入口，新增 `TitleView` 与 `SaveSlotView`（倒序 3 栏、空栏选种、读档、二次确认放弃、高版本锁定、局外只读重置、结算真实入账与流转），全量适配 `test_run_flow.gd` 与 `test_ui_font_coverage.gd` 零缺字守卫。
- **T5 → [#66](https://github.com/Endercloud001/PixelGameDemo/issues/66)**：适配 Windows 导出烟测、Android 24 节点触屏与 `force-stop` 冷启续跑脚本、离线单测与 CI 触发覆盖，核对同 SHA 双端包体三口径并落盘 `reports/<run-id>/`。
