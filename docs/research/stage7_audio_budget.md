# 阶段 7 G3 音乐编码与双端预算

**G4 更新（2026-12-17）· 用户已批准仅将 BGM 的交付格式改为 Ogg Vorbis。** 保留 32,000 Hz 单声道、10 首核心和 3 首解锁变奏，按 705 秒编曲。SFX 仍用 22,050 Hz、16-bit 单声道 PCM WAV。保留 8 / 2 / 10 MB 分项和总额，Windows / Android 内容上限仍为 90 / 55 MB。交付以[音频规范 §4](../audio_spec.md)和[正式规格](../specs_and_tickets/stage-7-presentation.spec.md)为准。下文保留 G3 对照条件与备选方案。

**WAV 导入门禁已修正。** 基线门禁接受的设置实际会生成 **QOA 且不循环**，还会拒绝 G2 使用的 IMA ADPCM 前向循环。本轮已纠正枚举并补充回归测试。另一个误差来自把源 WAV 总字节除以四，脚本与 G2 估算相差 13,169 B，两者都超标。

2026-12-17，基线 `b410b16095cea1a2bdb4de429ff75b47c1573abd`。采用[路线图 §6.7 的人工决定](../plans/game_development_roadmap.md#67-阶段-7-g2-原型结论)，舍弃[原型初稿](https://github.com/Endercloud001/PixelGameDemo/blob/b951bb9ba29551750c5e0c11a9215526c1b5be73/docs/prototypes/stage7_audio_findings.md)的降采样建议。原型 `prototype/stage7-audio@b951bb9`，`merged_into_mainline=false`。本次只在报告目录导入、回放同一段 12 秒改编音乐，未运行正式工程或导出。以下 MB 均为 1,000,000 B。

## 1. 三条路径的代价

[曲目表](../audio_spec.md)取 7×60 秒、商店 45 秒、休息 30 秒、终局 75 秒，再按原型给三首变奏各 45 秒。核心已经占 570 秒。705 秒是比较基准，变奏时长还没有单独定案。

| 方案 | 可复算的边界 | 需要用户决定 |
|---|---|---|
| 维持 IMA 和 8 MB | 每秒 16,000 B，每首暂留 1,024 B。最多 499.168 秒，整秒最多 499 秒，至少剪 206 秒。留 2% 则最多 489.168 秒。即使删光变奏，核心仍超。 | 需批准重写时长表。即便把七首 60 秒都剪成 40 秒、三首变奏都剪成 23 秒，才刚好 499 秒。 |
| 维持 IMA 和 705 秒 | 11,293,312 B，超 3,293,312 B。给足 SFX 2 MB，合计 13,293,312 B。 | 需同时上调 BGM 和音频总额，例如 11.5 / 13.5 MB。双端总限不变，按新额度占满时其他内容只剩 78.5 / 41.5 MB。 |
| **改用 Vorbis，保留 705 秒** | 含所有开销最多平均 90.78 kbit/s。建议制作时先把 13 份导入资源合计控制在 7,600,000 B 内，给包内差分留 400,000 B。 | **已选定，调整 BGM 编码及配套验收方式**。先试听下文 0.40 档。若真机或听感不合格，再提交曲长或预算取舍。 |

WAV 的第三种导入模式 QOA 也装不下。按 [4.3 内置 QOA 常量](https://github.com/godotengine/godot/blob/4.3-stable/thirdparty/misc/qoa.h#L119-L126)和[头部与编码](https://github.com/godotengine/godot/blob/4.3-stable/thirdparty/misc/qoa.h#L346-L359)，单声道每曲为 `8 + 24×ceil(帧数/5120) + 8×ceil(帧数/20)` B。逐曲合计 9,129,944 B，尚未计资源封装。12 秒样本数据区实测 155,408 B，与公式一致。

## 2. 导入参数与运行时枚举相反

基线 `b410b16` 的[门禁](../../scripts/tools/check_audio_budget.py)和[单测](../../scripts/tools/test_check_audio_budget.py)把运行时数值写进了导入配置。用同一份 768,044 B 的源文件，逐项调用 `check_format`、`check_size`，再由 Godot `4.3.stable.official.77dcf97d8` 加载。表中两个参数依次是 `compress/mode` 和 `edit/loop_mode`。

| 导入参数 | 格式检查（基线 → 修复后） | 运行时 format / loop_mode | 数据区 B | .sample B | 脚本估算 B |
|---|---|---|---:|---:|---:|
| 1 / 2，G2 配置 | 两项被拒 → 通过 | 2 / 1，IMA、前向，帧区间 [0, 384000) | 192,004 | 192,402 | 192,011 |
| 2 / 1，原脚本要求 | 通过 → 两项被拒 | 3 / 0，QOA、禁用，起止均为 0 | 155,408 | 155,782 | 192,011 |

修复前后的对照见 `reports/stage7-g3-wav-gate/red-prototype.log` 和 `green-prototype.log`。两份 WAV 的 SHA-256 相同，仅导入配置不同。正式清单尚无 BGM，严格测量覆盖现有 3 条 SFX。此修复未启用 Vorbis。

- [WAV 导入器枚举](https://github.com/godotengine/godot/blob/4.3-stable/editor/import/resource_importer_wav.cpp#L89-L93)的压缩依次为 0 关闭、1 IMA、2 QOA。循环依次为 0 读文件、1 禁用、2 前向、3 往返、4 反向。[导入转换](https://github.com/godotengine/godot/blob/4.3-stable/editor/import/resource_importer_wav.cpp#L425-L464)会减一，结束帧 −1 映射到总帧数。[运行时枚举](https://docs.godotengine.org/en/4.3/classes/class_audiostreamwav.html#enumerations)和[QOA 分支](https://github.com/godotengine/godot/blob/4.3-stable/editor/import/resource_importer_wav.cpp#L518-L529)与表一致。
- [IMA 编码器](https://github.com/godotengine/godot/blob/4.3-stable/editor/import/resource_importer_wav.h#L70-L80)逐曲补齐奇数帧，再加 4 B。样本 [get_length](https://github.com/godotengine/godot/blob/4.3-stable/scene/resources/audio_stream_wav.cpp#L547-L565) 按数据字节乘二，读到 12.00025 秒。验循环应检查真实帧界。[IMA 不支持 seek](https://github.com/godotengine/godot/blob/4.3-stable/scene/resources/audio_stream_wav.cpp#L74-L79)，[已启用的循环会按前向播放](https://github.com/godotengine/godot/blob/4.3-stable/scene/resources/audio_stream_wav.cpp#L331-L337)。
- 基线 `check_size` 对所有 BGM 源文件求和后向上取整除以四。假设 13 份标准 44 B 头的 PCM16 WAV，得 `ceil((705×64000+13×44)/4) = 11,280,143 B`。G2 取 `705×16000+13×1024 = 11,293,312 B`。1,024 B 是规划预留，样本 .sample 比纯 4 bit 帧多 402 B。脚本对 BGM 还允许 22,050 Hz、未锁 16-bit，不能普遍按四分之一折算。

## 3. Vorbis 的体积和回环实测

样本取自 `reports/stage7-g2-6c8d620/audio/windows-ab/32000/proj/song.wav`，SHA-256 为 `7b87edf5c39db19bca2c1645a30464c1e1918302a68e9861d56ad6239e061f5b`。以 SoundFile 0.14.0 / libsndfile 1.2.2 从 PCM 各编码一次。先扫前 3 秒的 50 档 `compression_level`（0.02 至 1.00，步长 0.02，无随机选参），45 档按源大小乘 235 落在 7.6 MB 内。再取三档实测全段。该参数仅标识本次编码器设置，不代表固定码率。

| 档位 | .ogg B | .oggvorbisstr B | 导入多出 B | 按导入大小 × 705/12 外推 B |
|---|---:|---:|---:|---:|
| 0.40 | 70,990 | 75,482 | 4,492 | 4,434,568 |
| 0.60 | 51,902 | 56,198 | 4,296 | 3,301,632 |
| 0.80 | 45,822 | 50,050 | 4,228 | 2,940,438 |

三档解码均为单声道、32,000 Hz、384,000 帧。0.40 是所测三档中保留字节最多的试听起点。外推重复计算短片头部，也没有覆盖管弦乐、篝火与工业打击乐的复杂度。若全曲源文件含头平均 72 kbit/s，705 秒共 6,345,000 B，到制作线还剩 1,255,000 B 给导入增量。逐曲记录源和导入大小，用实际合计替换外推。

[官方导入说明](https://docs.godotengine.org/en/4.3/classes/class_resourceimporteroggvorbis.html)及[导入器源码](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/resource_importer_ogg_vorbis.cpp#L98-L116)支持 `loop=true`、`loop_offset=0.0`（秒），本次 `bpm=0`、`beat_count=0`，整曲剪到循环终点。引擎[把包序列存为资源](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/resource_importer_ogg_vorbis.cpp#L217-L244)，[到 EOF 回跳并继续填充缓冲](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/audio_stream_ogg_vorbis.cpp#L49-L143)。同时设置正 BPM 和拍数会走另一条按拍截断路径。

**0.40 档实播两次回环。** Windows 无头 Dummy、44,100 Hz Master 捕获 1,114,112 帧，丢帧 0。以左声道首个非零点起 12,000 帧，在理论重复位置 ±2,048 帧内做互相关。两次起音相距首音 529,205 和 1,058,410 帧，较理论累计多 5 和 10 帧。相关系数均超过 0.999，起音 ±5 ms 内最大相邻差 0.00717 以下（满幅 1）。仅证明此样本能回环。仍需逐曲听首尾爆音、残响截断与长循环漂移，尤其要听终局铜管和篝火底噪。

[Vorbis 构建配置](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/config.py#L1-L4)依赖 [Ogg](https://github.com/godotengine/godot/blob/4.3-stable/modules/ogg/config.py#L1-L3)，两者均无 Windows 或 Android 排除条件。[运行时类型注册](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/register_types.cpp#L40-L62)位于编辑器条件之外。[官方格式比较](https://docs.godotengine.org/en/4.3/tutorials/assets_pipeline/importing_audio_samples.html)及[解码循环](https://github.com/godotengine/godot/blob/4.3-stable/modules/vorbis/audio_stream_ogg_vorbis.cpp#L147-L196)表明 Vorbis 以播放时 CPU 换体积。只保留当前曲和过渡曲，在两端测 0.4 秒双曲交叉叠加八路 PCM 音效，记录掉音、切歌延迟、帧耗时、峰值和内存。G2 全增益已有 +13.57 dBFS，编码节省的字节无法解决混音过载。Android 真机解码负载、双端发行模板播放及主观听感尚未测。

## 4. 同一清单怎样验收

1. 实施时同步[规范](../audio_spec.md)、[数据契约](../../data/audio_spec.json)、[门禁](../../scripts/tools/check_audio_budget.py)及其单测。BGM 只登记 13 个唯一成品路径，区分 10 核心和 3 变奏。母带留在发布目录外，保留逐曲许可、作者、核验日期、改编说明和 SHA-256。修订路径正则、磁盘枚举和格式探测，拒绝漏登、重复、缺件、改扩展名伪装及同曲双份入包。SFX 继续只收 PCM16 单声道 WAV，检查关闭压缩和循环。
2. BGM 校验容器、Vorbis 编码、32,000 Hz、单声道、完整可解码帧、导入参数和运行时回读。对交付编码解码后复测响度、真峰、刺耳频段与接缝。沿用清单哈希、许可与严格实测，不接受跳过 OGG 或对 OGG 再除四。保留 WAV 路线时回归 1/2 通过、2/1 失败。基线[重烘脚本](../../scripts/tools/bake_audio_sfx.py)只写回 SFX，单条和全量重烘都应验证 BGM 与其他字段不变。
3. 基线门禁实跑为清单模式，只有 3 条 SFX、140,444 B、0 条 BGM。按 G2 的 60 条各 0.70 秒并每条暂留 1,024 B，SFX 估 `60×(44100×0.70+1024) = 1,913,640 B`。若音乐用满 7,600,000 B 制作线，合计 9,513,640 B。按此假设其余内容最多占 Windows 80,486,360 B、Android 45,486,360 B。若音频占满 10 MB，分别只剩 80 / 45 MB。制作预留不修改验收阈值。
4. 同一提交、模板、预设和非音频内容下，每平台分别取无音频 A、仅完整 SFX B、再加 13 曲 C。核查实际导出清单和文件哈希，记录各自内容字节，检查 `B−A ≤ 2,000,000`、`C−B ≤ 8,000,000`、`C−A ≤ 10,000,000`，再独立检查 C 的 90 / 55 MB。将清单静态检查、导入资源合计与实包差分分栏，差分异常须查条目、对齐和签名。已有三条音效的对照不能直接充当 A。

按 [ADR-0009](../ADRs/0009-game-content-budget.md)，[Windows x86_64 release](../../scripts/measure_windows_content.ps1) 数内嵌 PCK 全长含 12 B 尾部，[PCK 写入](https://github.com/godotengine/godot/blob/4.3-stable/editor/export/editor_export_platform.cpp#L255-L271)还有对齐。[Android 双 ABI debug](../../scripts/verify_android_apk.ps1) 仅扣 arm64-v8a 和 x86_64 各自唯一非空的 libgodot_android.so 与 libc++_shared.so 四项 ZIP 压缩字节。签名、DEX、目录和对齐仍计入。等于上限通过，多 1 B 失败。

| G2 最小工程，同三条 SFX | 无 BGM 内容 B | 加 22,050 Hz IMA 的增量 B | 加 32,000 Hz IMA 的增量 B |
|---|---:|---:|---:|
| Windows 后补同配置对照 | 144,224 | 133,056 | 192,768 |
| Android | 2,590,720 | 88,785 | 118,701 |

复算依据为 `reports/stage7-g2-6c8d620/audio/` 下 `windows-ab/report.json` 与 `empty-bytes.json`、`22050-bytes.json`、`32000-bytes.json`。原型初稿缺 Windows 差分，后补结果已载入[路线图](../plans/game_development_roadmap.md#67-阶段-7-g2-原型结论)。32 kHz 的 Android .sample 条目只占 118,210 B，整包增量还多 491 B。不能将该压缩比例套到 Vorbis 或其他曲目。完整游戏的分项、总额、双端余量均待实包验证。

## 5. 本机复核

证据目录 `reports/stage7-g3-codec/` 已忽略。用系统 Python 3.10 在该目录执行以下命令，脚本内的 Godot 仅指向独立的 `isolated/project.godot`。复算不需要正式工程导入或导出。

```powershell
python -B probe.py --short
python -B probe.py
python -B capture.py
python -B analyse.py
python -B calc.py
python -B ../../scripts/tools/check_audio_budget.py --json
```

上述命令本轮最终均退出 0。码率扫描见 `short.json`，格式与大小见 `result.json`、`read.log`，捕获见 `capture.log`、`capture.f32`、`loop.json`，预算见 `calc.log`、`baseline.json`。初次用音频虚拟环境写目录遭拒，改用已有 SoundFile 的系统 Python。隔离导入虽退出 0，`import.log` 留有编辑器设置保存错误，另起进程成功载入五份资源。捕获脚本首轮因额外的驱动名查询解析失败，退出 1，见 `capture-failed.log`。删除该查询后才取得上述两次回环数据。
