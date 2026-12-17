# 阶段 7 G3 曲源核验与逐曲改编提案

推荐从 Komiku 自发的 CC0 曲集中取 9 份 MIDI，重写成 10 首核心循环和 3 首主界面变奏。标题、终局和三首解锁曲共用一份谱，保留玩家能认出的四音问句。其余 8 首各取不同谱段。**13 个槽位均有可改编、可随公开仓库和商业游戏分发的谱源**。本次只查谱和权利，尚无成品试听、混音或包体验收结论。

核验日为 **2026-12-17**。按 [G1 音乐决定](../grilling/2026-12-17-stage7-grilling.md)、[阶段 6 节点 24](../grilling/2026-12-16-stage6-grilling.md)、[音频规范 §1、§2、§4](../audio_spec.md) 和 [G2 人工结论](../plans/game_development_roadmap.md#67-阶段-7-g2-原型结论) 选材。固定 **32,000 Hz 单声道**。原曲、截取原录音、仅换音色、调响度或转码均不作为正式交付。G4 已确定单声道 Ogg Vorbis，正式登记将下表 G3 对照用的 `.wav` 后缀替换为 `.ogg`，保留文件主名。段落按[正式规格](../specs_and_tickets/stage-7-presentation.spec.md)的 705 秒基准规划。

## 一手证据和许可范围

- **作曲和制谱**。[Loyalty Freak Music 账户](https://opengameart.org/users/loyalty-freak-music) 在 [Helice Incredible Adventure 发布页](https://opengameart.org/content/helice-incredible-adventure-fantasy-disco-rpg-battle-music-and-midi-files-pack) 说明以 Komiku 名义发布该专辑，亲自制作包内 MIDI，允许使用和混编。署名栏原文为 “All music written by Komiku under Creative Commons 0 licence.” 页面 CC0 图标指向 1.0。逐项填作曲者 **Komiku**，保留上传账号便于核验。
- **下载**。全部槽位使用同一份 [作者 MIDI 直链](https://opengameart.org/sites/default/files/midi.zip)，页面附件编号 135610。实取 60,900 B，43 个 MIDI 成员，ZIP 的 SHA-256 为 `07aef441367426c79f550ff2823f2953c715f6870ee1d6ff1c22f3b888c79b79`。下表以直链加包内路径唯一定位。作者没有为每份谱提供独立 URL。
- **曲名和交叉核验**。[作者官网 Helice Awesome Dance Adventure !!](https://loyaltyfreakmusic.com/music/helice-awesome-dance-adventure/) 署名 Komiku，指向同一 CC0 1.0。读取[官网专辑 ZIP](https://loyaltyfreakmusic.com/wp-content/uploads/2020/09/Komiku-Helice-Awesome-Dance-Adventure-.zip) 末尾 32,768 B，核对 42 首录音的目录和内附 `Licence CC0.txt`，其中明确 “You can use it in a commercial way, remix it how you want, without attribution.” 同文反对将专辑据为独占，发行时排除对原素材的 Content ID 排他认领。官网录音编号仅作检索，#14、#33 等按曲名近似对应，未做录音比对。授权直接来自含 MIDI 附件的作者声明。
- **开放分发**。[CC0 1.0 摘要](https://creativecommons.org/publicdomain/zero/1.0/) 和[法律文本 §§1–4](https://creativecommons.org/publicdomain/zero/1.0/legalcode.en) 涵盖复制、改编、分发、表演和商业使用，放弃权利在当地不生效的部分有后备许可。可将谱、改谱及自制渲染随公开仓库和游戏发布。CC0 不强制署名，项目仍逐曲登记。新编曲与录音的权属另记，不能将外部谱源标为 `Original`。
- **避开额外权利**。仅导入音符、节拍和力度，自写声部并用自制合成音色或自录演奏重录。原录音、封面、预览、原音源库均不取用。轨名如 `onettbass` 只是文本，不能证明对应音色有再分发授权。CC0 §4 不清理第三方权利，也不授予商标权。若引入乐器库、鼓采样或篝火录音，另核游戏发行及仓库公开范围，未核清时只用自制声源。未发现所选 MIDI 另列第三方作曲者，作者声明无法排除未披露的引用。

## 九份谱的可复核定位

每行的编号取自官网专辑目录，包内路径按原始大小写书写。轨号 T 从 0 开始，T0 为元信息。括号给出源 BPM，数字串是所选轨前几个有力度的 Note On 音高号，60 为中央 C。9 份源谱均为 4/4、每四分音符 960 tick。以下定位来自上面的 [MIDI 包](https://opengameart.org/sites/default/files/midi.zip)，按成员读取，避免在 Windows 整包解压时覆盖两份仅大小写不同的 Journey 文件。

| 源 | 官网曲目 | ZIP 成员 | 取材位置与实测起音 | 成员 SHA-256 前 16 位 |
|---|---|---|---|---|
| K02 | Hélice's Theme | `midi/Hélice's Theme.mid` | T5 flute (90) 62 61 62 64 69 | `363442bf079d156f` |
| K18 | Little town before Big city | `midi/Little town before Big city.mid` | T6 flute (100) 67 67 79 74 76 | `0cc3f017b32cb0fb` |
| K36 | Dance with two or more | `midi/dance with two or more.mid` | T2 mellowpiano (100) 62 57 57 66 64 | `9e0a5cf241d4c53b` |
| K12 | Road 1 Chill | `midi/Road 1 Chill.mid` | T2 rhodes (125) 57 67 64 57 67 64 | `31cde69540963da8` |
| K33 | The Ruins | `midi/ruins.mid` | T2 acoustic (100) 43 50 55 50 59 | `10805ce2ba678135` |
| K14 | Shoe shop | `midi/shoes shop.mid` | T4 synthlead (120) 36 38 39 41 43 | `c98f06319c75027d` |
| K24 | A calm moment to remember before taking the dangerous road | `midi/A calm moment to remember before taking the dangerous road.mid` | T1 marimba (75) 50 54 66 54 64 | `7b5ec0dbfd170924` |
| K35 | The Test | `midi/the test.mid` | T6 sawtooth (180) 55 62 66 55 62 66 | `7c13df3ad6ab9244` |
| K40 | The biggest capitalist machine you've ever seen | `midi/The biggest capitalist machine you've ever seen.mid` | T3 xylophone (270) 72 80 79 77 79 | `0885e430356390a6` |

## 逐槽改编

[科技树数据](../../data/meta/tech_tree.json) 将节点 24 定名为「BGM 合集」。四个偏好值按[存档常量](../../scripts/persistence/meta_save_store.gd)与[标题页曲名](../../scripts/ui/title_view.gd)一一配对。[音频数据](../../data/audio_spec.json) 的 `bgm_registry` 当前为空。下列英文文件名是登记提案，均相对 `assets/audio/bgm/`。每行的 K 编号继承上表路径和同一作者、日期、下载与许可。末三行只在主界面使用，不替换战斗配乐。

标题问句 M 取 K02 的 T5 从 tick 15360 开始的前五音 D–C♯–D–E–A，删去回到 D 的第三音，重排为 **D–C♯–E–A**。3/4 中前两音各半拍，E、A 各一拍。新答句为 F♯–E–B–A。终局第一轮完整保留 M 的音序和节奏，让只听过默认曲的玩家也能认出它。

| 槽位与参考时长 | 源 | 建议文件 | 选取依据与改写方式 |
|---|---|---|---|
| 01 标题页 / 智慧协会 · 默认主旋律 `default` · 60 s | K02 | `default.wav` | 长笛半音回转适合做问句。改为 3/4，八音盒奏 M，钢琴左手低音加两次轻和弦。A 段用 Dmaj7–G6，B 段以 Bm7 托住答句，末尾 Asus4 接回 D。 |
| 02 L1 古生代原生林海 · 60 s | K18 | `forest.wav` | 同音后跳八度像树梢之间的呼应。拆为马林巴两次短击、长笛上行六度，改成 6/8。拨弦以 G–Cadd9 交替，第二段交换高低声部，末拍留给起句。 |
| 03 L2A 巴洛克幻想宫殿 · 60 s | K36 | `palace.wav` | 钢琴反复 A 可作舞步支点。移重音到三拍小步舞，羽管键琴把重复音改为邻音装饰，明亮弦拨在弱拍模仿。两组四小节对答，第二组从 Bm 经 A7 返回 D。 |
| 04 L2B 垂直森林实验室 · 60 s | K12 | `lab.wav` | 两击相同的电钢琴和弦可听成计时器。把齐奏拆为高声部 E–G–A 的错拍轮换，A 持续低音上移动 Am7–D6，柔脉冲每四小节漏一拍，B 段只留电钢琴与贝斯再逐层返回。 |
| 05 L3 跨时代古城 · 60 s | K33 | `city.wav` | 低 G 到 D 的空五度有空间感。取分解伴奏，删去与 K36 同形的钢琴首句。鲁特琴改奏 6/8 下行琶音，大提琴维持 G，圆号在 Gm–E♭–G 大调间写新长句，尾部只留 D。 |
| 06 商店 · 45 s | K14 | `shop.wav` | 快速级进适合做讨价还价的停顿。截取 C–D–E♭，抬高交给木琴做短短长，低音大提琴拨弦晚半拍回答。Cm6–Fm7 两段问答，末段少答一音，经 G7 接回。 |
| 07 休息处 · 30–45 s | K24 | `rest.wav` | 马林巴和弦乐有相同开头。去掉加倍声部，将连续击音疏成吉他 D 与八音盒高 F♯ 隔小节应答。Dadd9 转 Gmaj7，中段整句留白，自制低噪火星跨缝衔接。 |
| 08 通用 Boss · L1 兽孔融合兽 / L2A 羽蛇神 · 60 s | K35 | `boss.wav` | 三音循环可与四拍形成错位。取 G–D–F♯ 的跳进，改写成两拍弦乐冲刺和两拍圆号上行回答。G–A–D 大调落点配低通软方波，B 段抽掉低鼓，弱起接回冲刺。 |
| 09 L2B 粗野重工中央主机 · 60 s | K40 | `machine.wav` | 木琴大跳后半音下行，适合表现机械卡顿。将跳进压到低八度，改成 3+3+2 重音，E 持续音上交替 F/E 与 Em。合成重击替换原鼓，低通芯片脉冲在 B 段倒序，空半拍再启动。 |
| 10 L3 守望者三人组 · 75–90 s | K02 | `wardens.wav` | 从标题 M 出发。钢琴原节奏独奏，弦乐隔一小节模仿，圆号将末音延长一倍。中段转 Bm，用答句逆行推进，第三段铜管在 G–A–D 上齐奏 M，撤回钢琴接首拍。 |
| 11 节点 24 变奏一 `variation_1` | K02 | `variation_1.wav` | 取 M 的短短长起势，改 6/8 林间摇摆。马林巴奏前两音，长笛将后两音上移八度，Gmaj7–D/F♯ 交替。第二段以倒影答句回到弱起。 |
| 12 节点 24 变奏二 `variation_2` | K02 | `variation_2.wav` | 半音起句适合模仿。保留 M，羽管键琴和拨弦相隔一小节卡农，改用 Bm–Em–F♯7。中段改答句为低声部先行，末次取消追奏接回单声部。 |
| 13 节点 24 变奏三 `variation_3` | K02 | `variation_3.wav` | 把末音 A 当作持续音，电钢琴在 4/4 中将问句拉长到两小节。先奏答句再揭示 M，吉他泛音在 Dmaj9–G6 上填空，尾部只留共音 A。 |

## 登记与复核

按 [check_audio_budget.py 的 inventory、check_credit、check_format 和 check_quality](../../scripts/tools/check_audio_budget.py)，G3 按基线 WAV 规则做内存验证。正式交付每个 Ogg Vorbis 成品在 `bgm_registry[].path` 和 [清单](../../assets/audio/audio_manifest.json) 的 `bgm[].path` 各登记一次，后者绑定成品 SHA-256 和实测字段。为 [CREDITS](../../assets/CREDITS.json) 建顶层列表，每项用完整 `path` 唯一命中，也可用 `files` 分组但不可交叉命中。每项均填 `author=Komiku`、`verified_date=2026-12-17`、`license=CC0-1.0`、`source_url` 为上文 OpenGameArt 发布页。另留原曲名、成员、直链、完整哈希、许可 URL、改编者和实际改动。示例署名为「原作 Hélice's Theme，Komiku，CC0 1.0。标题版重新谱写三拍旋律及钢琴伴奏」。同源五首分别留痕，禁用 SFX 生成组。脚本接受的另两种值为 `Public Domain`、`Original`，也不会自动识别空泛的改编说明。

按 [G2](../plans/game_development_roadmap.md#67-阶段-7-g2-原型结论) 的 705 秒示例，IMA ADPCM 加预留共 11,293,312 B，超 8,000,000 B。先保住 M 与每曲问答，再按预算裁重复段。G4 已选定 Vorbis。G3 基线脚本也接受 22,050 Hz，制作复核须独立确认 32,000 Hz。按[编码实测](stage7_audio_budget.md)，若沿用 WAV，Godot 4.3 导入应设 `compress/mode=1`、`edit/loop_mode=2`（IMA ADPCM、前向循环）。旧检查值 2/1 会得到禁用循环的 QOA。以上 WAV 数值只供原型复核，正式曲目采用 Vorbis 循环配置。逐曲核对 −17.5 至 −14.5 LUFS、真峰值 ≤−1 dBFS 和 3–6 kHz 占比 ≤0.22。DAW 制作，earshot 仅质检，逐曲试听跨缝及混战余量。

本机证据在 `reports/stage7-g3-music/`，由 Git 忽略。保留作者页、发布页、官网页、CC0 摘要及正文、ZIP、官网包尾和许可文件。`tracks.json` 含全部成员哈希和各轨起音，`review.json` 将 13 项建议登记逐条关联到原文证据。仓库根目录复核命令如下。

```powershell
$d = 'reports/stage7-g3-music'
python -B -X utf8 "$d/fetch.py"
python -B -X utf8 "$d/notes.py"
python -B -X utf8 "$d/verify.py"
git diff --check -- docs/research/stage7_music_sources.md
```

联网复核以 `fetch.json` 中 6 个 HTTP 200 和 1 个 HTTP 206 为准，出现 `cached` 仅表示读取旧快照。离线复核跳过首条 Python 命令。干净检出可直接重新抓取 MIDI 包，按表核对路径与哈希，无需依赖本机脚本。

```powershell
python -B -X utf8 -c "import io,urllib.request,hashlib,zipfile; b=urllib.request.urlopen('https://opengameart.org/sites/default/files/midi.zip').read(); print(hashlib.sha256(b).hexdigest()); z=zipfile.ZipFile(io.BytesIO(b)); print(*[(n,hashlib.sha256(z.read(n)).hexdigest()) for n in z.namelist() if n.endswith('.mid')],sep=chr(10))"
```
