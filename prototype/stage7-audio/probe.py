"""一次性 G2。仅在 reports 中生成素材、导入缓存和导出物。"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

R = Path("reports/stage7-g2-audio").resolve() / os.getenv("G2_RUN", "")
P = R / "probe"
P.mkdir(parents=True, exist_ok=True)
D = Path(__file__).resolve().parent
G = os.getenv("GODOT", "E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe")
sys.path.insert(0, str(R / "vendor"))


def run(name, *cmd):
    with (R / (name + ".log")).open("wb") as f:
        result = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT)
    with (R / "commands.txt").open("a", encoding="utf8") as f:
        print(name, result.returncode, subprocess.list2cmdline(cmd), file=f)
    result.check_returncode()


def export(label):
    target = R / label
    target.mkdir(exist_ok=True)
    args = [G, "--headless", "--path", P]
    run(label + "-import", *args, "--import")
    exe, apk = target / "game.exe", target / "game.apk"
    if os.getenv("G2_ANDROID_ONLY") != "1":
        run(label + "-win", *args, "--export-release", "Windows Desktop", exe)
        run(label + "-pck", "pwsh", "-NoProfile", "-Command",
            f". ./scripts/measure_windows_content.ps1; Measure-WindowsGameContent '{exe}' | ConvertTo-Json")
    os.environ["GRADLE_OPTS"] = "-Dorg.gradle.daemon=false"
    install = [] if (P / "android").exists() else ["--install-android-build-template"]
    run(label + "-android", *args, *install, "--export-debug", "Android debug", apk)
    with zipfile.ZipFile(apk) as z:
        entries = [a for a in z.infolist() if a.filename in {
            f"lib/{abi}/{lib}.so" for abi in ("arm64-v8a", "x86_64")
            for lib in ("libgodot_android", "libc++_shared")}]
        assert len(entries) == len(set(a.filename for a in entries)) == 4
        assert min(a.compress_size for a in entries) > 0
        engine = sum(a.compress_size for a in entries)
        details = {a.filename: a.compress_size for a in z.infolist()
                   if a in entries or "song.wav" in a.filename}
    (target / "bytes.json").write_text(json.dumps(dict(
        raw=apk.stat().st_size, engine=engine, content=apk.stat().st_size-engine,
        entries=details, sha256=hashlib.sha256(apk.read_bytes()).hexdigest(),
        exe_sha256=hashlib.sha256(exe.read_bytes()).hexdigest() if os.getenv("G2_ANDROID_ONLY") != "1" else None), indent=2))


def setup():
    (P / "project.godot").write_text('''config_version=5
[application]
config/name="G2 Audio"
run/main_scene="res://probe.tscn"
config/features=PackedStringArray("4.3", "GL Compatibility")
[rendering]
renderer/rendering_method="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
''')
    (P / "probe.tscn").write_text('[gd_scene format=3]\n[node name="Probe" type="Node"]\n')
    shutil.copy("export_presets.cfg", P)
    for path in Path("assets/audio/sfx").rglob("*.wav"):
        shutil.copy(path, P)
    assert not (P / "song.wav").exists()
    export("empty")



def arrange():
    import mido
    import numpy as np
    import soundfile as sf
    import soxr
    src = R / "source.mid"
    assert hashlib.sha256(src.read_bytes()).hexdigest() == "e854ce1030934d2fa49afc8e184ee36099cb4ac54b4829388e329f2499251101"
    motif = [a.note for a in mido.MidiFile(src).tracks[1]
             if a.type == "note_on" and a.velocity and a.note >= 60]
    hz = 48000
    x = np.zeros(12 * hz)

    def note(start, midi, amp, decay, upper):
        t = np.arange(2 * hz) / hz
        phase = 2 * np.pi * 440 * 2 ** ((midi - 69) / 12) * t
        v = np.sin(phase) + upper * np.sin(2.01 * phase) + .09 * np.sin(3 * phase)
        v *= amp * (1 - np.exp(-220 * t)) * np.exp(-t / decay)
        v[-960:] *= np.linspace(1, 0, 960)
        x[(int(start * hz) + np.arange(len(v))) % len(x)] += v

    for bar, root in enumerate([43, 41, 43, 38, 39, 41, 38, 43]):
        start = 1.5 * bar
        note(start, root, .65, .41, .22)
        for off in (.5, 1):
            note(start + off, root + 19, .24, .17, .2)
        for j, off in enumerate([0, .5, .75, 1]):
            pitch = motif[[0, 4, 8, 16, 24, 4, 20, 0][bar] + j]
            if bar == 7:
                pitch = [74, 70, 69, 67][j]
            note(start + off, pitch, .68, .26, .32)
            if bar in (2, 5) and j % 2:
                note(start + off + .125, pitch + 12, .19, .13, .45)
    x = 10 ** (-6.9 / 20) * .82 * np.tanh(x * 1.08)
    x[:480] *= np.linspace(0, 1, 480)
    x[-480:] *= np.linspace(1, 0, 480)
    for rate in (22050, 32000):
        sf.write(R / f"{rate}.wav", soxr.resample(x, hz, rate), rate, subtype="PCM_16")


def candidate(rate):
    shutil.copy(R / f"{rate}.wav", P / "song.wav")
    (P / "song.wav.import").write_text("""[remap]
importer="wav"
type="AudioStreamWAV"
[params]
edit/trim=false
edit/normalize=false
edit/loop_mode=2
edit/loop_begin=0
edit/loop_end=-1
compress/mode=1
""")
    export(rate)
    shutil.copy(P / "song.wav.import", R / rate)
    shutil.copy(next((P / ".godot/imported").glob("song.wav-*.sample")), R / rate / "song.sample")



def listen():
    room = R / "listen"
    room.mkdir(exist_ok=True)
    for f in ("project.godot", "probe.tscn", "last_stand_shatter.wav", "pickup_coin_c5.wav", "ui_page_next.wav"):
        shutil.copy(P / f, room)
    shutil.copy(D / "listen.gd", room)
    import soundfile as sf
    import numpy as np
    x, hz = sf.read(R / "22050.wav")
    # 第二段重排为四组两小节，低八度叠音，单独导入。
    y = np.concatenate([x.reshape(4, -1)[i] for i in (2, 3, 0, 1)])
    y = .72 * y + .28 * np.repeat(y[:len(y)//2], 2)
    sf.write(R / "answer.wav", y, hz)
    for name in ("22050", "32000", "answer"):
        shutil.copy(R / (name + ".wav"), room)
        params = (P / "song.wav.import").read_text().split("[params]")[1]
        (room / (name + ".wav.import")).write_text(
            '[remap]\nimporter="wav"\ntype="AudioStreamWAV"\n[params]\n' + params)
    args = [G, "--headless", "--path", room]
    run("listen-import", *args, "--import")
    for rate in ("22050", "32000"):
        run("listen-" + rate, *args, "--script", "res://listen.gd", "--", rate)



def rebake():
    tmp = R / "rebake"
    for name in ("data/audio_spec.json", "assets/CREDITS.json"):
        (tmp / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(name, tmp / name)
    shutil.copytree("assets/audio", tmp / "assets/audio", dirs_exist_ok=True)
    manifest = tmp / "assets/audio/audio_manifest.json"
    obj = json.loads(manifest.read_text(encoding="utf8"))
    obj["bgm"] = [{"id": "sentinel", "path": "assets/audio/bgm/sentinel.wav"}]
    manifest.write_text(json.dumps(obj), encoding="utf8")
    shutil.copy(manifest, R / "before.json")
    run("rebake", sys.executable, "-B", "scripts/tools/bake_audio_sfx.py",
        "--repo-root", tmp, "--only", "ui_page_next")
    shutil.copy(manifest, R / "after.json")
    run("copy-gate", sys.executable, "-B", "scripts/tools/check_audio_budget.py", "--repo-root", tmp)



def analyse():
    import re
    import numpy as np
    import soundfile as sf
    from scipy.signal import correlate
    report = {}
    for rate in ("22050", "32000"):
        log = (R / f"listen-{rate}.log").read_text()
        switch, loud, safe = map(int, re.findall(r"(?:switch|burst)=(\d+)", log))
        x = np.fromfile(R / f"{rate}.f32", "<f4").reshape(-1, 2)[:, 0]
        assert "discarded=0" in log and "mix=44100" in log
        start = np.flatnonzero(x)[0]
        ref = x[start:start+12000]
        seam = 527000 + correlate(x[527000:550000], ref, mode="valid").argmax()
        source, hz = sf.read(R / f"{rate}.wav")
        def peak(v):
            return round(float(20 * np.log10(abs(v).max())), 4)
        windows = {"solo": x[:seam], "seam_10ms": x[seam-220:seam+220],
                   "switch_600ms": x[switch:switch+26460],
                   "eight": x[loud:safe], "eight_pad": x[safe:]}
        report[rate] = dict(source_peak=peak(source), source_step=float(abs(source[-1]-source[0])),
            lag=int(seam-start), seam=int(seam), seam_step=float(abs(x[seam]-x[seam-1])),
            peaks={k: peak(v) for k, v in windows.items()},
            overload_samples={k: int(sum(abs(v) >= 1)) for k, v in windows.items()},
            max_steps={k: float(abs(np.diff(v)).max()) for k, v in windows.items()})
        sf.write(R / f"AB-{rate}.wav", x[:loud], 44100)
        sf.write(R / f"stress-{rate}.wav", x / 6, 44100)
    (R / "analysis.json").write_text(json.dumps(report, indent=2))
    # 7 首 60 s，加商店、休息、终局，另含 3 首等长变奏。筛查预留 2%。
    rows = []
    for rate in (22050, 32000):
        for rest in (30, 35, 40, 45):
            for boss in (75, 90):
                for variation in (45, 60, 75):
                    duration = 7*60 + 45 + rest + boss + 3*variation
                    size = (duration*rate + 1)//2 + 13*1024
                    rows.append([rate, rest, boss, variation, duration, size, size <= 7840000])
    (R / "grid.json").write_text(json.dumps(rows))
    print(sum(row[-1] for row in rows), "of", len(rows), "with reserve")


if __name__ == "__main__":
    action = sys.argv[1]
    if action in ("22050", "32000"):
        candidate(action)
    else:
        {"empty": setup, "arrange": arrange, "listen": listen,
         "rebake": rebake, "analyse": analyse}[action]()
