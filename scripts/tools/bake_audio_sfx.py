#!/usr/bin/env python3
"""按契约离线烘焙 SFX。外部条目用 source 指定仓库内的音频源文件。"""

import argparse
import hashlib
import json
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "data/audio_spec.json"
RATE = 22050


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
                    encoding="utf-8", newline="\n")


def axes(bias, overrides):
    return {key: max(-1., min(1., bias.get(key, 0) + overrides.get(key, 0)))
            for key in sorted(bias.keys() | overrides.keys())}


def output_path(root, name):
    path = (root / name).resolve()
    if (not path.is_relative_to(root / "assets/audio/sfx") or path.suffix != ".wav"
            or name != name.lower() or path.relative_to(root).as_posix() != name):
        raise ValueError(f"非法 SFX 输出路径 {name}")
    return path


def outputs(entry):
    if entry["mode"] == "pitch_scale":
        for note in entry["notes"]:
            yield entry["output_pattern"].format(note=note.lower()), note, 0
    elif entry["mode"] in ("design", "recipe", "external_processed"):
        count = entry.get("variations", 1)
        for index in range(count):
            name = entry["output"] if count == 1 else entry["output_pattern"].format(i=index + 1)
            yield name, None, index
    else:
        raise ValueError(f"未知 SFX 模式 {entry['mode']}")


def render(root, entry, defaults, path, note, index):
    from earshot.make import make

    seed = entry.get("seed", 0) + index
    controls = axes(defaults.get("axes_bias", {}), entry.get("axes", {}))
    if entry["mode"] == "recipe":
        # make(recipe=...) 只接受写在设计层内的音色轴。
        recipe = read_json(root / entry["recipe"])
        for layer in recipe["layers"]:
            if "sound" in layer:
                layer.update(axes(controls, {k: layer[k] for k in controls if k in layer}))
        options = {"recipe": recipe}
    else:
        options = dict(sound=entry["sound"], pitch=note, loop=entry.get("loop"), **controls)
    result = make(out=str(path), seed=seed, sr=RATE, mono=True, bits=16,
                  lufs=entry.get("lufs", -12), dur=entry.get("dur"), **options)
    return result["takes"][0]


def bake_one(root, entry, defaults, rules, path, note, index):
    import numpy as np
    import soundfile as sf
    import soxr
    from earshot.forge.sfx import check
    from earshot.make import marks
    from earshot.sounds import registry
    from earshot.synth import master
    from scipy.signal import butter, sosfiltfilt

    take = {}
    if entry["mode"] == "external_processed":
        source = (root / entry["source"]).resolve()
        if not source.is_relative_to(root):
            raise ValueError(f"外部音频源超出仓库 {source}")
    else:
        take = render(root, entry, defaults, path, note, index)
        source = path
    data, rate = sf.read(source, always_2d=True)
    mono = soxr.resample(data.mean(axis=1), rate, master.SR)
    if cutoff := entry.get("post_lowpass_hz", defaults.get("post_lowpass_hz")):
        mono = sosfiltfilt(butter(2, cutoff, fs=master.SR, output="sos"), mono)
    # Earshot 的 takes 在折叠声道之前测量。按单声道重新定标，保留原始时长。
    mono = master.finish(mono, peak_db=rules["max_true_peak_dbfs"] - .15,
                         lufs=entry.get("lufs", -12), low_cut=None, loop=True)
    pcm = soxr.resample(mono, master.SR, RATE)
    sf.write(path, pcm, RATE, subtype="PCM_16")
    pcm, rate = sf.read(path)
    measured = soxr.resample(pcm, rate, master.SR)
    timing = marks(measured)
    power = abs(np.fft.rfft(pcm)) ** 2
    freq = np.fft.rfftfreq(len(pcm), 1 / rate)
    harsh = float(power[(freq >= 3000) & (freq <= 6000)].sum() / power.sum())
    peak = master.true_peak_db(pcm)
    loudness = master.loudness(measured)
    low, high = rules["target_lufs_range"]
    if (not low <= loudness <= high or peak > rules["max_true_peak_dbfs"]
            or harsh > rules["max_harsh_band_3k_6k_ratio"]):
        raise ValueError(f"{entry['id']} 超标 {loudness:.3f} LUFS, {peak:.3f} dBTP, 3–6 kHz {harsh:.2%}")
    if entry["mode"] in ("design", "pitch_scale"):
        audit = registry.audit(measured, registry.get(take["id"]), loop=entry.get("loop"))
    else:
        audit = check(measured)
    if not audit["ok"]:
        raise ValueError(f"{entry['id']} 音频质检失败 {audit['warnings']}")
    row = dict(id=entry["id"], mode=entry["mode"], design_id=take.get("id"), seed=take.get("seed"),
               bytes=path.stat().st_size, duration_s=round(len(pcm) / rate, 7),
               sample_rate_hz=rate, bit_depth=16, channels=1, **timing,
               lufs=round(loudness, 4), true_peak_dbfs=round(peak, 4),
               harsh_band_3k_6k_ratio=round(harsh, 6),
               audit={k: audit[k] for k in ("ok", "warnings", "notes")},
               sha256=hashlib.sha256(path.read_bytes()).hexdigest())
    if "priority" in entry:
        row["priority"] = entry["priority"]
    if take:
        row["render_audit"] = take["checks"]
        row["render_lufs_max"] = take["lufs_max"]
    if note:
        row["note"] = note
    return row


def load_manifest(root, path):
    if not path.exists():
        return {"schema_version": "1.0.0", "sfx": []}
    data = read_json(path)
    if not isinstance(data, dict) or not isinstance(data.get("sfx"), list):
        raise ValueError(f"{path}: 须为含 sfx 数组的对象")
    bgm = data.get("bgm", [])
    if not isinstance(bgm, list) or any(not isinstance(row, dict) for row in bgm):
        raise ValueError(f"{path}: bgm 须为对象数组")
    paths = set()
    for row in data["sfx"]:
        if (not isinstance(row, dict) or not isinstance(row.get("path"), str)
                or not isinstance(row.get("id"), str) or not row["id"]
                or not isinstance(row.get("mode"), str) or type(row.get("bytes")) is not int
                or row["bytes"] < 0 or row["path"] in paths):
            raise ValueError(f"{path}: 非法或重复的 SFX 记录 {row}")
        output_path(root, row["path"])
        paths.add(row["path"])
    # 在覆盖 WAV 前拒绝 JSON 解码器默认接受的 NaN、Infinity。
    json.dumps(data, allow_nan=False)
    data.setdefault("schema_version", "1.0.0")
    return data


def bake(root=ROOT, spec=SPEC, only=None, clean=False):
    root = Path(root).resolve()
    config = read_json(root / spec)
    rules = config["format_rules"]["sfx"]
    if [rules[k] for k in ("container", "sample_rate_hz", "bit_depth", "channels")] != ["wav", RATE, 16, 1]:
        raise ValueError("仅支持 22050 Hz / 16-bit / Mono WAV")
    ids = [item["id"] for item in config["sfx"]]
    if len(ids) != len(set(ids)) or (only is not None and (only not in ids or clean)):
        raise ValueError("重复 ID、未知 ID 或同时指定 --only 与 --clean")
    manifest = root / "assets/audio/audio_manifest.json"
    credits_path = root / "assets/CREDITS.json"
    credits = read_json(credits_path) if credits_path.exists() else {}
    document = load_manifest(root, manifest)
    old = document["sfx"]
    rows = [r for r in old if only and r["id"] != only]
    seen = {r["path"] for r in rows}
    with tempfile.TemporaryDirectory() as tmp:
        pending = {}
        for entry in config["sfx"]:
            jobs = list(outputs(entry))
            if not jobs:
                raise ValueError(f"空输出 {entry['id']}")
            if only and entry["id"] != only:
                continue
            for name, note, index in jobs:
                dest = output_path(root, name)
                if name in seen:
                    raise ValueError(f"重复输出 {name}")
                seen.add(name)
                temp = Path(tmp) / f"{len(pending)}.wav"
                row = bake_one(root, entry, config["global_sfx_defaults"], rules, temp, note, index)
                rows.append(dict(path=name, **row))
                pending[dest] = temp
        if sum(r["bytes"] for r in rows) > config["budgets"]["sfx_max_bytes"]:
            raise ValueError("SFX 超出预算")
        rows.sort(key=lambda r: r["path"])
        credits["audio_earshot_generated"] = {
            "tool": "Leonxlnx/earshot", "code_license": "MIT",
            "source_url": "https://github.com/Leonxlnx/earshot",
            "description": "基于公有领域录音及参数模型离线生成的音效",
            "source_license": "CC0-1.0",
            "sources": ["BigSoundBank", "Kenney", "VCSL", "VSCO-2 CE", "Karoryfer", "Freesound CC0"],
            "files": [r["path"] for r in rows if r["mode"] != "external_processed"],
        }
        # 只清理由旧清单登记的过期文件，避免删除手工素材。
        stale = [output_path(root, r["path"]) for r in old
                 if (clean or r["id"] == only) and r["path"] not in seen]
        for dest, temp in pending.items():
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(temp.read_bytes())
        for path in stale:
            path.unlink(missing_ok=True)
        document["sfx"] = rows
        write_json(manifest, document)
        write_json(credits_path, credits)
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--spec", default=SPEC)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--only")
    group.add_argument("--clean", action="store_true")
    args = parser.parse_args()
    for row in bake(args.repo_root, args.spec, args.only, args.clean):
        print(row["path"], row["bytes"], row["lufs"], row["true_peak_dbfs"], row["harsh_band_3k_6k_ratio"])
