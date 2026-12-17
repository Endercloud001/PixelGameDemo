# 阶段 7 G2 音频原型

建议以 22,050 Hz 单声道 IMA ADPCM、13 首合计 705 秒进入下一轮试听。32,000 Hz 即使取最短组合也超过 8 MB。8 路同帧全增益会过载，单独重烘 UI 音效还会抹掉清单里的 BGM。Windows 候选 EXE 差分缺失，不能据此放行双端预算。

本地分支 `prototype/stage7-audio`，基线 `6c8d6202a0eb048ff204d9c21e2dd87089f4fb8a`，`merged_into_mainline=false`。一次性入口为 `prototype/stage7-audio/probe.py` 和 `listen.gd`。下文证据均相对本树 `reports/stage7-g2-audio/`，未提交。直接播放 `AB-22050.wav`、`AB-32000.wav`，约 12 秒回环、13 秒切歌。完整压力录音 `stress-*.wav` 统一除以 6 防试听削波。

## 曲库与改编

2026-12-17 核对 Tozan 的 [Rpg Vipraphone And Piano](https://opengameart.org/content/rpg-vipraphone-and-piano) 与 [原始 MIDI](https://opengameart.org/sites/default/files/tiutytcalm.mid)。作者标明 CC0、署名可选，[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) 允许改编、复制和商业游戏分发。页面快照 `source.html`，`source.mid` SHA-256 为 `e854ce1030934d2fa49afc8e184ee36099cb4ac54b4829388e329f2499251101`。

从第一音轨提取高声部动机，重排为 120 BPM 的 8 小节三拍子，另写低声部、弱拍拨音、八度应答与终止句。用衰减谐波合成八音盒和拨弦，首尾各收 10 ms。切歌目标重排四组乐句并叠低八度，仅供过渡测试。两档从同一 48 kHz 母带重采样。earshot 只测 BGM，初测 −9.1 LUFS 后整体降 6.9 dB。未写正式登记或资产。

## 源与引擎分测

Godot 4.3.stable.official.77dcf97d8、Compatibility、无头 Dummy、44,100 Hz Master 浮点捕获。两档均确认格式 2、单声道、前向循环，末帧边界 264600 / 384000。Music 双播放器线性幅值交叉 0.4 秒，SFX 八播放器按碎裂、拾取、翻页轮排，同帧触发两次。未连接设备，未测触屏、键鼠响应、扬声器、耳机或主观音质。

| 测项 | 22050 | 32000 |
|---|---:|---:|
| PCM WAV 字节 | 529244 | 768044 |
| earshot LUFS / 源采样峰 dBFS | −16.0 / −9.35 | −16.0 / −9.34 |
| 引擎独奏峰 dBFS | −9.33 | −9.34 |
| 首次重复间隔（帧，理论 529200） | 529201 | 529228 |
| 重复起音 ±5 ms 峰 dBFS | −21.68 | −21.66 |
| 切歌请求后 600 ms 峰 dBFS | −10.09 | −9.58 |
| 八路每声 1.0 / 0.125 峰 dBFS | +13.57 / −4.66 | +13.57 / −4.66 |

源首尾差均为 1 个 PCM 量化单位。对首个非零点起 12000 帧做互相关，定位重复起音，前一帧到该点差约 0.000031，窗口最大相邻差 0.014。32 kHz 多约 0.63 ms，单次回环不能推断长期漂移或听感。独奏、切歌及降增益压力窗均无满幅样本。全增益每档左声道 8330 个样本达到或超过满幅，捕获点位于最终输出钳位前。0.125 只作极端重叠对照，常规反馈仍需按单声与音乐峰差 3–6 dB 校准，并验证同 ID 冷却与限幅。

`initial-measure.json`、`measure.json`、`listen-*.log`、`*.f32`、`analysis.json` 保留源、标记与双声道原始数据。两次捕获丢帧均为 0，退出时各报 2 个资源仍在使用。补停播、释放和等待后，仅以 `listen/short.gd` 做缩时复核，`short.log` 无警告，未重复慢测。

## 同配置导出与预算

最小空场景固定三条现有 PCM 音效，对照无 BGM，候选只加一首同名 12 秒循环。复制项目导出预设，使用 4.3 模板、JDK 17、Gradle 双 ABI debug。试听脚本和应答曲在独立目录，不入包。按 ADR-0009 扣除两套 ABI 的四个库压缩字节，均为 51270164 B。三包均报未指定项目图标，退出 0，未做完整游戏验包。

| APK | 整包 B | 内容 B | 相对对照 B | 导入 .sample B |
|---|---:|---:|---:|---:|
| empty | 53860884 | 2590720 | 0 | — |
| 22050 | 53949669 | 2679505 | +88785 | 132702 |
| 32000 | 53979585 | 2709421 | +118701 | 192402 |

每组 `<组名>/bytes.json` 含 APK SHA-256 与 ZIP 条目，`game.apk` 可复核。压缩后单曲条目分别 88292 / 118210 B，整包差含目录、签名和对齐。Android 首次配置检查退出 1，补上项目 ETC2/ASTC 设置后成功，见 `first-android.log`。不得把该段的 ZIP 压缩率套到其他曲子。

Windows x86_64 release 最初对照 EXE 84358928 B，内嵌 PCK 含尾部 144144 B（`empty-pck.log`），早于 ETC2 配置补齐。补齐后两次导出在共享 packtmp 安全保存处退出 1，隔离 Godot 副本启动报 193，进程码 4294967295。按三次上限停止。见 `failed-win.log`、`control-win.log`、`22050-win.log` 和 `commands.txt`。两档 Windows 实际差分均缺失，替代证据仅为上表导入资源，不含 PCK 索引与对齐。复跑脚本保留原始 Godot 路径，去掉已失败的便携副本尝试。

- 按 4 bit/帧加每曲暂留 1024 B（样本资源实测固定开销 402 B），7×60 + 商店 45 + 休息 30 + 终局 75 + 变奏 3×45 = 705 秒，分别估 7785937 / 11293312 B。22.05 kHz 变奏全改 60 秒即达 8282062 B。
- `grid.json` 以两档采样率、休息 30/35/40/45 秒、终局 75/90 秒、变奏 45/60/75 秒穷举 48 组，无随机数。每行依次记录四参数、总秒、估算字节、是否留足 2%。5 组满足 8 MB，留 2% 后仅最短 22.05 kHz 组合通过。
- 现有 3 条 SFX 共 140444 B。按 44100 B/s，40 或 60 条各预留 1024 B 后平均上限约 1.11 或 0.73 秒。60 条按 0.70 秒估 1913640 B，合计 9699577 B。样本极短、未包含完整登记和正式工程，仍需全曲实包验证 8/2/10 MB 与 Windows 90、Android 55 MB 内容上限。

## 重烘风险和验证

只在副本清单插入 `bgm` 哨兵，不伪造曲目文件。执行 `--only ui_page_next` 后 `before.json` 的哨兵在 `after.json` 消失，`rebake.log` 退出 0。当前写回仅保留 schema_version 与 sfx。空 registry 下副本门禁依然通过。正式接入前应保留非 SFX 字段，补单条与全量重烘回归。未证明真实 BGM 文件被删除。

`commands.txt` 记录外部子进程参数和原始码。Python 3.10 注入 3.12 音频依赖时预算检查退出 1，清除混用后系统 Python 清单检查、3.12 earshot 实测和副本检查均退出 0，见 `status.txt`、`budget.log`、`live-budget.log`、`copy-gate.log`。门禁只覆盖正式 3 WAV。基线 `pwsh -File scripts/run_tests.ps1 -Godot E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe -Suite res://tests/test_action_input.gd` 退出 0，7 例、0 孤儿，退出时另报 1 个资源未释放。见 `gdunit.log` 与移入证据目录的 `test-*/test_manifest.json`，仅作诊断。

## 在本机另开证据目录复跑

从原型树根运行。Python 3.12 只读加载主树音频依赖，MIDI 解析器仅装到报告目录。脚本默认同时导出双端，以下设置只重放已成功的 Android 路径。Windows 熔断须由主控复核后再单独安排。

```powershell
$env:G2_RUN = Get-Date -Format yyyyMMddHHmmss
$r = "reports/stage7-g2-audio/$env:G2_RUN"
New-Item -ItemType Directory -Force $r | Out-Null
curl.exe -fsSL https://opengameart.org/sites/default/files/tiutytcalm.mid -o "$r/source.mid"
python -m pip install --target "$r/vendor" mido==1.3.3
$env:JAVA_HOME = 'E:/Tools/jdk17/jdk-17.0.21.1+2'
$env:ANDROID_HOME = 'E:/Tools/android-sdk'
$env:PYTHONPATH = 'E:/Learning Files/Codex Project/PixelGameDemo/.venv-audio/Lib/site-packages'
$env:PYTHONDONTWRITEBYTECODE = '1'
$env:G2_ANDROID_ONLY = '1'
$p = "$env:LOCALAPPDATA/Programs/Python/Python312/python.exe"
foreach ($step in 'arrange','empty','22050','32000','listen','analyse','rebake') {
    & $p -B prototype/stage7-audio/probe.py $step
    if ($LASTEXITCODE) { throw "$step exit $LASTEXITCODE" }
}
& $p -B -m earshot measure --light --json "$r/22050.wav" "$r/32000.wav" > "$r/measure.json"
& $p -B scripts/tools/check_audio_budget.py
```
