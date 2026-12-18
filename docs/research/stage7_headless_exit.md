# R6-4 无头退出诊断（#154）

干净基线 `9e62b8ce57ea52cf5f609858582354ba572c9505` 在 Godot 4.3.stable.official.77dcf97d8、gdUnit4 4.3.1 上有四条残留资源路径。两个测试回调形成自引用，解除两处后只剩框架的 `GdUnitSignals.gd`。没有改动游戏逻辑、第三方或测试门禁。没有复现阶段 6 的 signal 11，不能据此认定崩溃已修复。

## 复跑

在干净工作树根目录设置 `GODOT_BIN`。先跑 S4，保留控制台日志和该次 `reports/test-*/` 的清单、diagnostics.log、report_1/results.xml。单独记录每条命令的 `$LASTEXITCODE`，非零时先查相应日志。

```powershell
$env:GODOT_BIN = 'E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe'
pwsh -NoProfile -File scripts/run_tests.ps1 -Godot $env:GODOT_BIN
python -B scripts/tools/diagnose_headless_exit.py
```

诊断默认跑两个独立探针和 `test_run_state.gd`。最终候选另用 `python -B scripts/tools/diagnose_headless_exit.py --full` 取得全量路径。每次写入独立的 `reports/s7-g6-154/exit-*/`，包括原始 verbose 日志、JUnit 和记录命令、SHA、原生退出码、资源及实例类型的 summary.json。诊断返回 0 只代表与修复后的已知残留一致，返回 1 时逐项核对差异，框架升级消除残留也会触发差异。探针不运行套件，JUnit 为 null。正式验收只用 S4 清单。

原基线没有诊断工具。先用 New-Item -Force -ItemType Directory reports/s7-g6-154 创建证据目录。可在该版本经 S4 导入后直接取证，使用新的报告目录，去掉具体文件名并将 `-a` 设为 `res://tests` 可扩至全量。

```powershell
& $env:GODOT_BIN --headless --verbose --path . -s addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/test_run_state.gd --ignoreHeadlessMode -rd res://reports/s7-g6-154/state *> reports/s7-g6-154/state.log
$LASTEXITCODE
```

## 四条路径与释放时机

| 资源 | 持有链及释放点 |
| --- | --- |
| `res://scripts/run/run_state.gd` | 两个 RunState 实例通过 changed 信号持有闭包，闭包分别强捕获 state 和 won。改为 WeakRef 后，在测试最后一次观察完成、局部变量置空时立即释放，两处都断言 get_ref() 为空。 |
| `res://tests/test_run_state.gd` | 上述两条连接留下定义回调的套件脚本。只修一条时另一个实例仍保留同一脚本，两个环都解除后随套件卸载。 |
| `res://addons/gdUnit4/src/GdUnitTestSuite.gd` | test_run_state.gd 的基类。两条回调解除后退出不再列出，独立空套件也没有此项。 |
| `res://addons/gdUnit4/src/core/GdUnitSignals.gd` | Engine 元数据持有信号单例。CLI 退出经 GdUnitTools.dispose_all() 调用 dispose()。移除元数据并手工 unreference() 后，原实例 ID 仍有效，直到 ObjectDB 清理仍有 RefCounted 与脚本。 |

[上游 v4.3.1 GdUnitSignals.gd](https://github.com/godot-gdunit-labs/gdUnit4/blob/v4.3.1/addons/gdUnit4/src/core/GdUnitSignals.gd#L19-L35) 与入库文件 Git blob 均为 `a21c7953295cbed371733a7ba3d6bc597e7ad04d`。独立探针只创建单例、放掉局部引用，然后调用原版 dispose()。对照进程只移除元数据，实例 ID 当场失效，退出无残留。两个进程都没有游戏场景或测试套件。对照分支仅供定位，不接入运行时。

## 首次取证

`reports/s7-g6-154/` 下的 `baseline.log` 记录全量 75 套件、865 例，导入、测试、入口均为 0，退出仍报四处残留。`state.log` 记录定向 46 例的四条路径，`empty.log` 记录空套件 1 例。两套定向 JUnit 均零失败，原生码均为 0。为保持全量基线工作树干净，红绿循环在该目录用原套件副本执行。两次红灯均为预期 null 实得 RefCounted，原生码 100。第一次绿灯仍有四条路径，RefCounted 从 3 降至 2。第二次绿灯仅一条路径和一个 RefCounted。详见 `red1.log`、`green1.log`、`red2.log`、`green2.log` 及同名目录的 JUnit。
