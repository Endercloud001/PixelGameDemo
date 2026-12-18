#!/usr/bin/env python3
"""校验音频清单、预算与质检。BGM 用 bgm_registry[].path 和清单 bgm[].path。
外部许可按 CREDITS 顶层条目的 path 或 files 关联，可按来源分组。
"""

import argparse
import configparser
import hashlib
import json
import math
import os
import subprocess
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


def _playback_key(entry_id, note):
    return entry_id if note is None else f"{entry_id}:{note}"


def _validate_sfx_row(name, entry, expected_note, row):
    entry_id = entry["id"]
    if row.get("id") != entry_id:
        raise ValueError(f"assets/audio/audio_manifest.json {name} id={row.get('id')!r} "
                         f"与登记 id={entry_id!r} 不匹配")
    if expected_note is None:
        if "note" in row:
            raise ValueError(f"assets/audio/audio_manifest.json {name} id={entry_id!r} "
                             f"不应包含 note={row.get('note')!r}")
    elif "note" not in row or row.get("note") != expected_note:
        raise ValueError(f"assets/audio/audio_manifest.json {name} id={entry_id!r} "
                         f"note={row.get('note')!r} 与登记 note={expected_note!r} 不匹配")
    expected_priority = entry.get("priority")
    actual_priority = row.get("priority")
    if expected_priority is None:
        if "priority" in row:
            raise ValueError(f"assets/audio/audio_manifest.json {name} id={entry_id!r} "
                             f"不应包含 priority={actual_priority!r}")
    elif "priority" not in row or type(actual_priority) is not int or actual_priority != expected_priority:
        raise ValueError(f"assets/audio/audio_manifest.json {name} id={entry_id!r} "
                         f"priority={actual_priority!r} 与登记 priority={expected_priority!r} 不匹配")


def inventory(spec, manifest):
    registered, rows = {}, {}
    for kind, key in (("sfx", "sfx"), ("bgm", "bgm_registry")):
        entries = spec[key]
        records = manifest.get(kind, [])
        if not isinstance(entries, list) or not isinstance(records, list):
            raise ValueError(f"{kind} 登记与实测清单须为数组")
        ids, playback_keys, expected_notes = set(), set(), {}
        extension = "ogg" if kind == "bgm" else "wav"
        for entry in entries:
            if not isinstance(entry, dict):
                raise ValueError(f"data/audio_spec.json {key} 条目须为对象")
            entry_id = entry.get("id")
            if not isinstance(entry_id, str) or not entry_id or entry_id.strip() != entry_id or ":" in entry_id:
                raise ValueError(f"data/audio_spec.json {key} 非法 id={entry_id!r}")
            if entry_id in ids:
                raise ValueError(f"data/audio_spec.json {key} 重复 id={entry_id!r}")
            ids.add(entry_id)
            if kind == "bgm" and entry.get("status") == "pending":
                continue
            if kind == "sfx" and "priority" in entry and type(entry["priority"]) is not int:
                raise ValueError(f"data/audio_spec.json {key} id={entry_id!r} 非法 priority={entry['priority']!r}")
            items = ([(name, note) for name, note, _ in outputs(entry)] if kind == "sfx"
                     else [(entry.get("path", entry.get("output")), None)])
            if not items:
                raise ValueError(f"data/audio_spec.json {key} id={entry_id!r} 空输出")
            for name, note in items:
                if not isinstance(name, str) or not re.fullmatch(
                        rf"assets/audio/{kind}/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.{extension}", name):
                    raise ValueError(f"非法音频路径 {name}")
                if name in registered:
                    raise ValueError(f"重复登记 {name}")
                if kind == "sfx":
                    if note is not None and (not isinstance(note, str) or not note or note.strip() != note or ":" in note):
                        raise ValueError(f"data/audio_spec.json {key} id={entry_id!r} 非法 note={note!r}")
                    pkey = _playback_key(entry_id, note)
                    if pkey in playback_keys:
                        raise ValueError(f"data/audio_spec.json {key} {name} id={entry_id!r} 重复播放键 {pkey!r}")
                    playback_keys.add(pkey)
                registered[name] = entry
                expected_notes[name] = note
        seen_keys = set()
        for row in records:
            if not isinstance(row, dict):
                raise ValueError(f"assets/audio/audio_manifest.json {kind} 清单条目须为对象")
            name = row.get("path")
            if not isinstance(name, str) or name in rows or name not in registered or not name.startswith(f"assets/audio/{kind}/"):
                raise ValueError(f"清单重复或未登记 {name}")
            entry = registered[name]
            if kind == "bgm":
                if row.get("id") != entry["id"]:
                    raise ValueError(f"assets/audio/audio_manifest.json {name} id={row.get('id')!r} "
                                     f"与登记 id={entry['id']!r} 不匹配")
            else:
                _validate_sfx_row(name, entry, expected_notes[name], row)
                pkey = _playback_key(row["id"], row.get("note"))
                if pkey in seen_keys:
                    raise ValueError(f"assets/audio/audio_manifest.json {name} id={row['id']!r} 重复播放键 {pkey!r}")
                seen_keys.add(pkey)
            rows[name] = row
    return registered, rows


def check_import(root, name):
    config = configparser.ConfigParser(interpolation=None)
    config.optionxform = str
    config.read_string((root / (name + ".import")).read_text("utf-8"))
    params = config["params"]
    if params.get("loop") != "true":
        raise ValueError(f"{name}.import 缺少 loop=true")
    for key in ("loop_offset", "bpm", "beat_count"):
        if float(params.get(key, "0")) != 0:
            raise ValueError(f"{name}.import 要求 {key}=0")
    dest = json.loads(config["remap"]["path"])
    if not re.fullmatch(r"res://\.godot/imported/[a-z0-9_.-]+\.oggvorbisstr", dest):
        raise ValueError(f"{name}.import 非法导入路径")
    imported = root / dest[6:]
    if (config["remap"].get("importer") != '"oggvorbisstr"'
            or config["remap"].get("type") != '"AudioStreamOggVorbis"'
            or json.loads(config["deps"]["source_file"]) != "res://" + name):
        raise ValueError(f"{name}.import 与源文件不匹配")
    # Godot 4.3 的导入缓存用 MD5 标记来源。交付物仍按清单 SHA-256 校验。
    stamp = imported.with_suffix(".md5").read_text("utf-8")
    fields = {}
    for line in stamp.splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(r'(source_md5|dest_md5)="([0-9a-f]{32})"', line)
        if not match or match[1] in fields:
            raise ValueError(f"{name} 导入缓存过期或哈希记录歧义")
        fields[match[1]] = match[2]
    for key, path in (("source_md5", root / name), ("dest_md5", imported)):
        if fields.get(key) != hashlib.md5(path.read_bytes()).hexdigest():
            raise ValueError(f"{name} 导入缓存过期或缺少 {key}")
    probe = Path(__file__).with_name("check_audio_import.gd")
    run = subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--path",
                          str(root), "--script", str(probe), "--", "res://" + name],
                         capture_output=True, timeout=30)
    if run.returncode or b"VORBIS_OK " not in run.stdout:
        raise ValueError(f"{name} Godot 回读失败 {run.stderr.decode('utf-8', 'replace')}")
    return imported.stat().st_size


def check_vorbis(path):
    # Ogg CRC 使用非反射多项式。解码器可能跳过损坏页，须先逐页验帧。
    data = path.read_bytes()
    table = []
    for i in range(256):
        crc = i << 24
        for _ in range(8):
            crc = ((crc << 1) ^ (0x04C11DB7 if crc & 0x80000000 else 0)) & 0xffffffff
        table.append(crc)
    start = sequence = 0
    eos = False
    while start < len(data):
        header = data[start:start + 27]
        if (eos or len(header) != 27 or header[:5] != b"OggS\0"
                or int.from_bytes(header[18:22], "little") != sequence
                or header[14:18] != data[14:18]):
            return ["Vorbis 页头或序号错误"]
        body = start + 27 + header[26]
        end = body + sum(data[start + 27:body])
        if end > len(data):
            return ["Vorbis 页截断"]
        if not sequence and (data[body:body + 7] != b"\x01vorbis" or data[body + 11:body + 12] != b"\x01"
                             or int.from_bytes(data[body + 12:body + 16], "little") != 32000):
            return ["要求 Vorbis 32000 Hz 单声道"]
        crc = 0
        for byte in header[:22] + bytes(4) + data[start + 26:end]:
            crc = ((crc << 8) & 0xffffffff) ^ table[(crc >> 24) ^ byte]
        if crc != int.from_bytes(header[22:26], "little"):
            return ["Vorbis 页校验失败"]
        eos = bool(header[5] & 4)
        sequence += 1
        start = end
    if not eos or sequence < 3 or int.from_bytes(header[6:14], "little", signed=True) <= 0:
        return ["Vorbis 缺少完整音频帧"]
    return []


def check_format(path, kind):
    if kind == "bgm":
        return check_vorbis(path)
    try:
        with wave.open(str(path), "rb") as wav:
            if (wav.getframerate() != 22050 or wav.getnchannels() != 1
                    or wav.getsampwidth() != 2):
                return [f"WAV 格式错误 {wav.getparams()}"]
            frames = wav.getnframes()
            if not frames or len(wav.readframes(frames)) != frames * wav.getsampwidth():
                return ["WAV 数据为空或截断"]
    except (OSError, EOFError, wave.Error, configparser.Error, ValueError) as exc:
        return [f"WAV 格式或导入失败 {exc}"]
    return []


def check_size(disk, errors):
    raw = {kind: sum(p.stat().st_size for n, p in disk.items()
                     if n.startswith(f"assets/audio/{kind}/")) for kind in ("sfx", "bgm")}
    return dict(files=sorted(disk), **check_limits(raw["sfx"], raw["bgm"], errors))


def check_limits(sfx, bgm, errors):
    if min(sfx, bgm) < 0:
        raise ValueError("包体差分为负")
    summary = dict(sfx_bytes=sfx, bgm_bytes=bgm, total_bytes=sfx + bgm)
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
    if name.startswith("assets/audio/bgm/"):
        for key in ("license_url", "original_title", "adaptation"):
            if not isinstance(record.get(key), str) or not record[key].strip():
                errors.append(f"CREDITS 缺少 {key}")
        if not re.fullmatch("[a-fA-F0-9]{64}", record.get("source_sha256", "")):
            errors.append("CREDITS 缺少 source_sha256")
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
    if path.suffix == ".ogg":
        frames = sf.info(path).frames
        if rate != 32000 or pcm.ndim != 1 or len(pcm) != frames:
            raise ValueError("Vorbis 解码帧不完整")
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


def evaluate_audio_budget(repo_root, strict_measure=False, packages=None):
    errors, summary = [], {}
    root = Path(repo_root).resolve()
    try:
        spec = read_json(root / "data/audio_spec.json")
        manifest = read_json(root / "assets/audio/audio_manifest.json")
        credits = read_json(root / "assets/CREDITS.json")
        registered, rows = inventory(spec, manifest)
        disk = {p.relative_to(root).as_posix(): p for p in (root / "assets/audio").rglob("*")
                if p.is_file() and p.suffix.lower() not in (".import", ".json")}
        for name in sorted(disk.keys() - registered.keys()):
            errors.append(f"未登记音频 {name}")
        for name in sorted(registered.keys() - disk.keys()):
            errors.append(f"登记缺件 {name}")
        for name in sorted(registered.keys() - rows.keys()):
            errors.append(f"缺少实测清单记录 {name}")
        summary = check_size(disk, errors)
        if packages:
            a, b, c = (Path(p).stat().st_size for p in packages)
            summary["package"] = check_limits(b - a, c - b, errors)
        summary["bgm_import_bytes"] = 0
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
            if kind == "bgm" and not issues:
                summary["bgm_import_bytes"] += check_import(root, name)
            errors.extend(f"{name} 清单 {issue}" for issue in check_quality(row, kind))
            if live and not issues:
                try:
                    values = measure(path, entry)
                    errors.extend(f"{name} 实测 {issue}" for issue in check_quality(values, kind))
                except Exception as exc:
                    errors.append(f"{name} earshot 实测失败 {exc}")
        imported = summary["bgm_import_bytes"]
        summary["warnings"] = ([f"BGM 导入资源 {imported} > 7600000 B"] if imported > 7_600_000 else [])
    except (configparser.Error, subprocess.SubprocessError, OSError, ImportError, ValueError, TypeError, AttributeError, LookupError, OverflowError) as exc:
        errors.append(f"音频登记错误 {exc}")
    return not errors, errors, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--strict-measure", action="store_true")
    parser.add_argument("--packages", nargs=3, metavar=("A", "B", "C"), help="无音频、仅音效、全量包")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    ok, errors, summary = evaluate_audio_budget(args.repo_root, args.strict_measure, args.packages)
    if args.json:
        print(json.dumps(dict(ok=ok, errors=errors, summary=summary)))
    else:
        print(f"Audio Budget Gate: {'PASS' if ok else 'FAIL'} | "
              f"{len(summary.get('files', []))} 音频 | {summary.get('measurement', '-')} | "
              f"SFX {summary.get('sfx_bytes', 0)} B + BGM {summary.get('bgm_bytes', 0)} B "
              f"= {summary.get('total_bytes', 0)} B")
        for warning in summary.get("warnings", []):
            print(f"  WARNING: {warning}", file=sys.stderr)
        for error in errors:
            print(f"  ERROR: {error}", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
