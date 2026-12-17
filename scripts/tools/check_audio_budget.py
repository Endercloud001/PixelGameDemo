#!/usr/bin/env python3
"""校验音频清单、预算与质检。BGM 用 bgm_registry[].path 和清单 bgm[].path。
外部许可按 CREDITS 顶层条目的 path 或 files 关联，可按来源分组。
"""

import argparse
import configparser
import hashlib
import json
import math
import re
import sys
import wave
from pathlib import Path

if __package__:
    from .bake_audio_sfx import outputs
else:
    from bake_audio_sfx import outputs


def read_json(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("须为 JSON 对象")
        return data
    except (OSError, ValueError) as exc:
        raise ValueError(f"{path}: {exc}") from exc


def inventory(spec, manifest):
    registered, rows = {}, {}
    for kind, key in (("sfx", "sfx"), ("bgm", "bgm_registry")):
        entries = spec[key]
        records = manifest.get(kind, [])
        if not isinstance(entries, list) or not isinstance(records, list):
            raise ValueError(f"{kind} 登记与实测清单须为数组")
        for entry in entries:
            names = ([name for name, _, _ in outputs(entry)] if kind == "sfx"
                     else [entry.get("path", entry.get("output"))])
            if not names:
                raise ValueError(f"空输出 {entry}")
            for name in names:
                if not re.fullmatch(rf"assets/audio/{kind}/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.wav", name):
                    raise ValueError(f"非法音频路径 {name}")
                if name in registered:
                    raise ValueError(f"重复登记 {name}")
                registered[name] = entry
        for row in records:
            name = row["path"]
            if name in rows or name not in registered or not name.startswith(f"assets/audio/{kind}/"):
                raise ValueError(f"清单重复或未登记 {name}")
            rows[name] = row
    return registered, rows


def check_format(path, kind):
    rates = (22050,) if kind == "sfx" else (22050, 32000)
    try:
        with wave.open(str(path), "rb") as wav:
            if (wav.getframerate() not in rates or wav.getnchannels() != 1
                    or (kind == "sfx" and wav.getsampwidth() != 2)):
                return [f"WAV 格式错误 {wav.getparams()}"]
            frames = wav.getnframes()
            if not frames or len(wav.readframes(frames)) != frames * wav.getsampwidth():
                return ["WAV 数据为空或截断"]
        if kind == "bgm":
            config = configparser.ConfigParser(interpolation=None)
            config.optionxform = str
            config.read_string(path.with_suffix(".wav.import").read_text(encoding="utf-8"))
            # Godot 4.3 WAV 导入器的 IMA、前向循环为 1、2，运行时枚举为 2、1。
            return [f".wav.import 缺少 {key}={value}"
                    for key, value in (("compress/mode", "1"), ("edit/loop_mode", "2"))
                    if config.get("params", key, fallback=None) != value]
    except (OSError, EOFError, wave.Error, configparser.Error, ValueError) as exc:
        return [f"WAV 格式或导入失败 {exc}"]
    return []


def check_size(disk, errors):
    raw = {kind: sum(p.stat().st_size for n, p in disk.items()
                     if n.startswith(f"assets/audio/{kind}/")) for kind in ("sfx", "bgm")}
    bgm = (raw["bgm"] + 3) // 4
    summary = dict(files=sorted(disk), sfx_bytes=raw["sfx"], bgm_bytes=bgm, total_bytes=raw["sfx"] + bgm)
    for key, limit in (("sfx_bytes", 2_000_000), ("bgm_bytes", 8_000_000), ("total_bytes", 10_000_000)):
        if summary[key] > limit:
            errors.append(f"{key} 超出预算 {summary[key]} > {limit} B")
    return summary


def check_credit(credits, name, generated):
    allowed = ("CC0-1.0", "Public Domain", "Original")
    if generated:
        group = credits.get("audio_earshot_generated", {})
        files = group.get("files")
        if not isinstance(files, list) or name not in files:
            return ["CREDITS 缺少 audio_earshot_generated.files 登记"]
        if group.get("source_license") not in allowed:
            return ["CREDITS source_license 不在白名单"]
        return []
    matches = []
    for key, group in credits.items():
        if key == "audio_earshot_generated":
            continue
        for item in group if isinstance(group, list) else [group]:
            if not isinstance(item, dict):
                continue
            files = item.get("files", [])
            if item.get("path", key) == name or (isinstance(files, list) and name in files):
                matches.append(item)
    if len(matches) != 1:
        return ["CREDITS 缺少或重复登记外部许可"]
    record = matches[0]
    errors = [f"CREDITS 缺少 {field}" for field in ("source_url", "author", "verified_date")
              if not isinstance(record.get(field), str) or not record[field].strip()]
    if record.get("license") not in allowed:
        errors.append("CREDITS license 不在白名单")
    return errors


def check_quality(row, kind):
    limits = {"lufs": (-13, -10) if kind == "sfx" else (-17.5, -14.5),
              "true_peak_dbfs": (-math.inf, -1), "harsh_band_3k_6k_ratio": (0, 0.22)}
    if kind == "sfx":
        limits["onset_s"] = (0, 0.005)
    errors = []
    for key, (low, high) in limits.items():
        value = row.get(key)
        if (isinstance(value, bool) or not isinstance(value, (int, float))
                or not math.isfinite(value) or not low <= value <= high):
            errors.append(f"{key}={value} 不在 [{low}, {high}]")
    audit = row.get("audit")
    defects = {"clipping", "clicks", "dc", "edge", "truncated"}
    if (not isinstance(audit, dict) or audit.get("ok") is not True or audit.get("warnings") != []
            or not isinstance(audit.get("notes"), list)
            or any(note.get("code") in defects for note in audit["notes"])):
        errors.append(f"audit 缺失或质检失败 {audit}")
    return errors


def measure(path, entry):
    # 与 bake_audio_sfx 一致，频谱、真峰值在原采样率计算，响度和审计按 earshot 内部采样率。
    import numpy as np
    import soundfile as sf
    import soxr
    from earshot.forge.sfx import check
    from earshot.make import marks
    from earshot.sounds import registry
    from earshot.synth import master

    pcm, rate = sf.read(path)
    measured = soxr.resample(pcm, rate, master.SR)
    power = abs(np.fft.rfft(pcm)) ** 2
    freq = np.fft.rfftfreq(len(pcm), 1 / rate)
    if not power.sum():
        raise ValueError("全静音")
    harsh = power[(freq >= 3000) & (freq <= 6000)].sum() / power.sum()
    if entry.get("mode") in ("design", "pitch_scale"):
        audit = registry.audit(measured, registry.get(entry["sound"]), loop=entry.get("loop"))
    else:
        audit = check(measured)
    return dict(lufs=float(master.loudness(measured)), true_peak_dbfs=float(master.true_peak_db(pcm)),
                harsh_band_3k_6k_ratio=float(harsh), onset_s=marks(measured)["onset_s"],
                audit={key: audit[key] for key in ("ok", "warnings", "notes")})


def evaluate_audio_budget(repo_root, strict_measure=False):
    errors, summary = [], {}
    root = Path(repo_root).resolve()
    try:
        spec = read_json(root / "data/audio_spec.json")
        manifest = read_json(root / "assets/audio/audio_manifest.json")
        credits = read_json(root / "assets/CREDITS.json")
        registered, rows = inventory(spec, manifest)
        disk = {p.relative_to(root).as_posix(): p for p in (root / "assets/audio").rglob("*")
                if p.is_file() and p.suffix.lower() == ".wav"}
        for name in sorted(disk.keys() - registered.keys()):
            errors.append(f"未登记 WAV {name}")
        for name in sorted(registered.keys() - disk.keys()):
            errors.append(f"登记缺件 {name}")
        for name in sorted(registered.keys() - rows.keys()):
            errors.append(f"缺少实测清单记录 {name}")
        summary = check_size(disk, errors)
        try:
            import earshot
            live = True
        except ModuleNotFoundError as exc:
            live = False
            if exc.name != "earshot" or strict_measure:
                errors.append(f"无法加载 earshot 实测依赖 {exc}")
        summary["measurement"] = "earshot" if live else "manifest"
        for name in sorted(disk.keys() & rows.keys()):
            path, row = disk[name], rows[name]
            if path.resolve() != path:
                errors.append(f"非法音频路径 {name}")
                continue
            kind = name.split("/")[2]
            entry = registered[name]
            generated = kind == "sfx" and entry["mode"] != "external_processed"
            errors.extend(f"{name} {issue}" for issue in check_credit(credits, name, generated))
            issues = check_format(path, kind)
            errors.extend(f"{name} {issue}" for issue in issues)
            if hashlib.sha256(path.read_bytes()).hexdigest() != row.get("sha256"):
                errors.append(f"{name} sha256 不匹配")
                continue
            errors.extend(f"{name} 清单 {issue}" for issue in check_quality(row, kind))
            if live and not issues:
                try:
                    values = measure(path, entry)
                    errors.extend(f"{name} 实测 {issue}" for issue in check_quality(values, kind))
                except Exception as exc:
                    errors.append(f"{name} earshot 实测失败 {exc}")
    except (OSError, ImportError, ValueError, TypeError, AttributeError, LookupError, OverflowError) as exc:
        errors.append(f"音频登记错误 {exc}")
    return not errors, errors, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--strict-measure", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    ok, errors, summary = evaluate_audio_budget(args.repo_root, args.strict_measure)
    if args.json:
        print(json.dumps(dict(ok=ok, errors=errors, summary=summary)))
    else:
        print(f"Audio Budget Gate: {'PASS' if ok else 'FAIL'} | "
              f"{len(summary.get('files', []))} WAV | {summary.get('measurement', '-')} | "
              f"SFX {summary.get('sfx_bytes', 0)} B + BGM {summary.get('bgm_bytes', 0)} B "
              f"= {summary.get('total_bytes', 0)} B")
        for error in errors:
            print(f"  ERROR: {error}", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
