# 复盘｜阶段 4 武器与构筑广度（#75–#81）

阶段 4 于 `main@eae8c4f` 完成四武器、构筑转换、平衡筛查和双端验收。正式数值校准已移到 #88，待契约池扩充后再做。归档规格与工单保存原始范围和依赖关系，实际交付以本轮 PR 和关单记录为准。 [阶段 4 工单映射](../archived/stage-4/stage-4-weapons-and-build.tickets.md) · [数值复查 #88](https://github.com/Endercloud001/PixelGameDemo/issues/88)

## 交付与验收

| 范围 | 交付证据 |
|---|---|
| G1–G5 规格、调研、ADR 与拆票 | [#82](https://github.com/Endercloud001/PixelGameDemo/pull/82) |
| 四武器、契约目录、战斗机制与单屏换武器 | [#83](https://github.com/Endercloud001/PixelGameDemo/pull/83) · [#84](https://github.com/Endercloud001/PixelGameDemo/pull/84) · [#85](https://github.com/Endercloud001/PixelGameDemo/pull/85) · [#86](https://github.com/Endercloud001/PixelGameDemo/pull/86) · [#87](https://github.com/Endercloud001/PixelGameDemo/pull/87) |
| T6 筛查工具、报告和生产回归 | [#89](https://github.com/Endercloud001/PixelGameDemo/pull/89) · [#80 关单说明](https://github.com/Endercloud001/PixelGameDemo/issues/80#issuecomment-7561905020) |
| T7 双端终验和试错熔断契约 | [#90](https://github.com/Endercloud001/PixelGameDemo/pull/90) · [#81](https://github.com/Endercloud001/PixelGameDemo/issues/81) |

- **候选 `fad55a3`** 通过 Godot 634 项、Python 89 项以及四项 GitHub 检查。Windows 和 MuMu 都完成 24 节点与两次换武器。MuMu 的菜单使用触屏，战斗使用模拟器键盘，并完成地图和战中两次强杀续跑。 [#90 验收证据](https://github.com/Endercloud001/PixelGameDemo/pull/90)
- **同一 Android APK 的重负载**同时满足过热、充能、8 玩家弹道及敌弹减速区与灼烧区重叠。两个 Godot 完整秒为 61 和 60 FPS，窗口内 7 份 PSS 样本的峰值为 226,359 KiB。SurfaceFlinger 留空。Windows EXE 为 85,182,976 B，Android 双 ABI APK 为 54,542,494 B，3,873 字覆盖，字体压缩增量 +2 B。 [#90 验收证据](https://github.com/Endercloud001/PixelGameDemo/pull/90)

## 影响开发的三处问题

1. **平衡筛查占住实施路径。** 早期约 70 轮人工调参，修正口径后一次 500 样本全矩阵仍耗时约 606 秒。混合均值曾让个别换武器方向越界被遮住。旧候选留下 23/72 个方向越界和 4/36 组小幅往返优势，其中套利信号只来自两条前缀都存活的样本。项目判断小而不均的契约池容易放大个别契约影响。先扩池，把 Boss 时长作为玩法参考，观察指标和取证流程先交付。 [#80 原始复盘](https://github.com/Endercloud001/PixelGameDemo/issues/80#issuecomment-7557893429) · [#88 数值复查方案](https://github.com/Endercloud001/PixelGameDemo/issues/88#issuecomment-7561904304)
2. **报告能给出结论时，证据仍可能缺失。** 首版用提交成功推断重选界面数，也缺少能区分同数据哈希下不同模拟代码的标记。#89 将事务错误排除于有效套利组，单列死亡和中断，按 run-id 发布带候选 SHA、模型指纹、固定种子和数据哈希的报告。界面数及重复提交由生产控制器接缝验证。 [#89 复审与验证](https://github.com/Endercloud001/PixelGameDemo/pull/89)
3. **双端绿灯需要各自的真实入口。** Windows 已通关时，MuMu 双刃路线仍在首层 Boss 战败。复核后用已验证的长剑起步路线跑完整局，保留了两次武器切换和存档验证。重负载四条件仅重叠约 2.22 秒，原先约 3 秒间隔的进程内存采样无法对齐，最终记录设备时间并筛选起止都在窗口内的样本。 [#90 复审与验证](https://github.com/Endercloud001/PixelGameDemo/pull/90)

## 下阶段复用

- **派发时设预算。** 用仓库的熔断契约约束短反馈、确定性搜索与报告输出。派发收口时保留失败命令及候选指针，复审直接读取证据。 [派发约定](../agents/subagent-dispatch.md#试错熔断与数值寻优契约)
- **扩充契约后再定标。** #88 先用同种子对照检验池覆盖及稀有度配额，给临界项定向补样，再将固定候选送入一次全量复查。 [#88 研究顺序](https://github.com/Endercloud001/PixelGameDemo/issues/88#issuecomment-7561904304)
