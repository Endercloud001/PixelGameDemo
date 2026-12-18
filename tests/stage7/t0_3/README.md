# #152 旧档回放

`fixtures/` 收录[阶段 6 取证](../../../docs/research/stage7_save_compatibility.md)在 `b410b16095cea1a2bdb4de429ff75b47c1573abd` 上生成的 18 份合成 JSON。固定时间、局 ID、计时与旧目录数据，避免用当前代码重算历史期望。测试从这些只读输入在独立临时目录生成主备、三栏和损坏变体，无需已有玩家存档或本地报告。

在仓库根执行 `pwsh -NoProfile -File scripts/run_tests.ps1 -Godot $env:GODOT_BIN -Suite res://tests/stage7/t0_3`。每份样本对应一个同名的 `test_<文件名>`，每对旧键对应一个 `test_<旧键>_to_<新键>`。

| 样本 | 独立期望 |
| --- | --- |
| empty / partial / partial22 / full22 | 0、4、4、16 条，分母 43。后两份完整可读。全量重遇不增加，首次遇见鹿角兔为 17 |
| full22_backup / unknown | 主档损坏回退 16 条，未知值原样隔离。旧键与鹿角兔新键重名仍只计海百合 |
| opening / later_purchase | 莉娜持弓，局外 1、2、13，局内只生效 1 |
| draft / shelf | 三选一首项 bow_attack_recovery_rare，六槽货架价格与状态按原件 |
| choice / result | 夜巡首选生命 14→8，古币 123→126，回执只结算一次 |
| reselect0 / reselect1 / fantasy | 两次重选后进入下一层，种子 11 走机械，种子 2 走幻兽 |
| door / interrupted / after_spawn | 门前与中断档逐字节相同，冷启回 (2,6)，进 (2,7) 才装配战斗。旧终局登记与新遭遇共计一条 |

局内回放两次重建控制器，对照整个快照、路线、计时、候选和磁盘原文。局外读取只在内存逐版迁移，首次实际变更沿用原子提交与镜像。进战通过公开的 `select_node` 触发，三实体招式与共享生命由 T3-4 验证。
