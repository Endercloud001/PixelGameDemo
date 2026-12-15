# ADR-0009 游戏内容体积门禁

已采纳，2026-12-15。取代 [ADR-0002](0002-package-size-metrics.md) 全部体积限制。旧记录仅用于追溯。

## 决策

官方运行时曾占早期 Windows 包的 99.82% 和 Android 包的 95.28%。按整包限额验收会让游戏可用空间随模板和 ABI 数量变化。现按每个实际导出物扣除引擎后的字节数验收，1 MB = 1,000,000 字节。

| 产物 | 计入的内容 | 上限（含等号） |
| --- | --- | --- |
| Windows x86_64 release 单 EXE | 内嵌 PCK 全长，含 12 字节尾部 | 90,000,000 B |
| Android 双 ABI debug APK | APK 文件长度减去四个运行库条目在包内的压缩字节数 | 55,000,000 B |

两个平台均计入游戏脚本、场景、数据、字体、图像、音频和其他随包内容。不得按历史模板大小或固定百分比估扣。

- Windows 读取文件尾部的长度与 `GDPC` 标识，回查 PCK 起始标识。长度越界或标识错误即失败。前面的导出模板记为引擎。
- Android 只扣除 `lib/arm64-v8a/` 和 `lib/x86_64/` 下各自的 `libgodot_android.so` 和 `libc++_shared.so`。四项须齐全、非空且唯一。DEX、插件库、签名、ZIP 目录和对齐开销均计入内容，以免把未知代码一并豁免。
- 等于限额通过，超过 1 B 即失败。旧整包上限、下载目标和模板裁剪后的挑战值全部废止。整包、压缩参考和解压后大小只作诊断。现有交付格式、ABI 覆盖、签名、性能验收和独立美术、音频预算保持不变。

## 实施与复核

[Windows 本地导出](../../scripts/export_windows.ps1)与[CI 烟测](../../scripts/smoke_windows_export.ps1)共用 [PCK 计量脚本](../../scripts/measure_windows_content.ps1)。[Android 导出](../../scripts/export_android.ps1)调用[验包脚本](../../scripts/verify_android_apk.ps1)，其 `-MaxBytes` 参数用于指定内容限额。

两端报告 `raw_bytes`、`engine_bytes`、`content_bytes`、`max_content_bytes`、`headroom_bytes`。内容等于原始字节减引擎字节，余量等于限额减内容。旧 Android 基线仍可比较原始体积，旧余量不可直接比较。若切换到外置 PCK、签名后追加数据或其他分发形态，须先复核计量边界。
