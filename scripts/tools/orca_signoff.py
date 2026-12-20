#!/usr/bin/env python3
"""阶段 7 签收一。组包、记录人工决定、核验后续开发入口。"""

import argparse
import json
import re
import struct
import subprocess
import sys
from pathlib import Path

from orca_candidate import checked_file, digest, git, github, read_json, validate_evidence
from orca_factory import INTEGRATE, SIGNOFF, exclusive, log, orca, persist, record_time, run_path, tasks_for

ITEMS = ("hermo_four_weapons", "forest_hud", "dual_touch", "three_tracks")
PNG_HEADER = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"


def png_size(path):
    with Path(path).open("rb") as source:
        header = source.read(24)
    if len(header) != 24 or header[:16] != PNG_HEADER:
        raise ValueError(f"林海实拍须为 PNG：{path}")
    return struct.unpack(">II", header[16:])


def media_evidence(path, head, apk):
    media = read_json(path)
    if media["head"] != head or media["apk_sha256"] != apk:
        raise ValueError("签收媒体的候选或安装包与交付包不符")
    if any(not media["devices"][platform].strip() for platform in ("windows", "android")):
        raise ValueError("签收一须记录 Windows 与 Android 设备")
    for item in ITEMS:
        files = media["items"][item]
        if not files:
            raise ValueError(f"签收缺少 {item} 的媒体")
        for file in files:
            checked_file(file["path"], file["sha256"])
            if Path(file["path"]).stat().st_size <= 0:
                raise ValueError(f"签收媒体为空：{file['path']}")
            if item == "forest_hud" and png_size(file["path"]) != (640, 360):
                raise ValueError(f"林海实拍须为 640×360：{file['path']}")
    forest = media["items"]["forest_hud"]
    if len({file["sha256"] for file in forest}) < 3 or not {"A", "B", "C"} <= {f["theme"] for f in forest}:
        raise ValueError("林海须有 A/B/C 三张不同的实拍")
    return media


def verify_merge_history(media, head):
    main = github("git/ref/heads/main")["object"]["sha"]
    subprocess.run(["git", "merge-base", "--is-ancestor", head, main], check=True, timeout=15)
    if set(media["issue_prs"]) != {"155", "156", "157"}:
        raise ValueError("签收一须关联三个标杆工单的合入 PR")
    prs = {number: github(f"pulls/{number}") for number in sorted(set(media["issue_prs"].values()))}
    for issue, pr_number in media["issue_prs"].items():
        pr = prs[pr_number]
        if not pr["merged"] or pr["base"]["ref"] != "main" or not re.search(
                rf"(?<!\w)#{issue}(?!\d)", pr.get("body") or ""):
            raise ValueError(f"PR #{pr_number} 缺少主线合入或 #{issue} 引用")
        subprocess.run(["git", "merge-base", "--is-ancestor", pr["merge_commit_sha"], head],
                       check=True, timeout=15)


def build_packet(candidate_file, media_file):
    candidate = read_json(candidate_file)
    head = candidate["head"]
    tree = git("rev-parse", f"{head}^{{tree}}")
    evidence = validate_evidence(candidate_file, head, tree)
    apk = evidence["packages"]["android"]["sha256"]
    media = media_evidence(media_file, head, apk)
    verify_merge_history(media, head)
    return {
        "head": head,
        "tree": tree,
        "apk_sha256": apk,
        "windows_sha256": evidence["packages"]["windows"]["sha256"],
        "artifacts": evidence["packages"],
        "candidate": {"path": str(candidate_file.resolve()), "sha256": digest(candidate_file)},
        "media_manifest": {"path": str(media_file.resolve()), "sha256": digest(media_file)},
        "media": media,
    }


def find_task(tasks, key):
    matches = [t for t in tasks if (t["task_title"] or "").startswith(f"[{key}] ")]
    if len(matches) != 1:
        raise ValueError(f"Run 须有唯一的 {key} 任务")
    return matches[0]


def task_gates(run, task_id):
    gates = orca("gate-list", "--run", run, "--full")["gates"]
    return [gate for gate in gates if (gate.get("taskId") or gate.get("task_id")) == task_id]


def prepare(run, candidate_file, media_file):
    tasks = tasks_for(run)
    task = find_task(tasks, SIGNOFF)
    integration = find_task(tasks, INTEGRATE)
    if integration["status"] != "completed" or integration["id"] not in task["deps"]:
        raise ValueError("集成任务完成并冻结共同候选后才能发起签收一")
    packet = build_packet(candidate_file, media_file)
    directory = run_path(run)
    path = directory / f"signoff-{packet['head']}.json"
    question = (
        f"签收一 {packet['head']} / APK SHA-256 {packet['apk_sha256']}\n"
        f"材料：{path}\n"
        "逐项试玩赫默四武器打甲虫、查看林海 A/B/C、验证双指来袭和弹心，"
        "试听三曲、切歌和混战。提交逐项意见与通过或退回结论。"
    )
    if path.is_file():
        if read_json(path) != packet:
            raise ValueError("同一 SHA 的签收材料发生变化，先保留原签收记录并复核")
    else:
        persist(path, packet)
    gates = task_gates(run, task["id"])
    matching = [gate for gate in gates if gate["question"] == question]
    if matching:
        return {"packet": str(path), "gate": matching[0]}
    if any(gate["status"] == "pending" for gate in gates):
        raise ValueError("当前任务已有其他候选的待决签收，请先记录旧候选撤回")
    gate = orca("gate-create", "--task", task["id"], "--question", question,
                "--options", json.dumps(["通过", "退回"], ensure_ascii=False), "--full")
    log(run, "发起签收一", {"why": "共同候选和实物校验通过", "evidence": path, "result": "pending"})
    return {"packet": str(path), "gate": gate["gate"]}


def verify_packet(path):
    packet = read_json(path)
    candidate = checked_file(packet["candidate"]["path"], packet["candidate"]["sha256"])
    media = checked_file(packet["media_manifest"]["path"], packet["media_manifest"]["sha256"])
    if build_packet(Path(candidate), Path(media)) != packet:
        raise ValueError("签收材料无法重现")
    return packet


def validate_decision(decision, packet):
    if decision["head"] != packet["head"] or decision["apk_sha256"] != packet["apk_sha256"]:
        raise ValueError("人工决议的候选或 APK 已过期")
    if decision["decision"] not in {"approved", "changes_requested"}:
        raise ValueError("签收结论须为 approved 或 changes_requested")
    if not decision["owner_reference"].strip() or any(not decision["feedback"][key].strip() for key in ITEMS):
        raise ValueError("缺少用户答复出处或逐项意见")


def record_decision(run, packet_path, decision_path):
    packet = verify_packet(packet_path)
    decision = read_json(decision_path)
    validate_decision(decision, packet)
    task = find_task(tasks_for(run), SIGNOFF)
    gates = task_gates(run, task["id"])
    gate = next((g for g in gates if g["id"] == decision["gate_id"]), None)
    binding = f"签收一 {packet['head']} / APK SHA-256 {packet['apk_sha256']}\n"
    if gate is None or not gate["question"].startswith(binding):
        raise ValueError("人工决议没有匹配的 Orca gate")
    resolution = json.dumps(decision, ensure_ascii=False, sort_keys=True)
    if gate["status"] == "pending":
        orca("gate-resolve", "--id", gate["id"], "--resolution", resolution, "--full")
    elif gate.get("resolution") != resolution:
        raise ValueError("Orca gate 已记录另一份决议")
    approved = {
        "decision": decision, "packet": str(packet_path.resolve()),
        "packet_sha256": digest(packet_path), "observed_at": record_time(),
    }
    path = run_path(run) / f"decision-{packet['head']}.json"
    if not path.is_file():
        persist(path, approved)
        log(run, "记录签收一", {"why": "用户逐项意见已绑定候选", "evidence": path, "result": decision["decision"]})
    else:
        prior = read_json(path)
        if prior["decision"] != decision or prior["packet_sha256"] != approved["packet_sha256"]:
            raise ValueError("已存在不同的签收记录")
    return {"record": str(path), "decision": decision["decision"]}


def downstream(run, head):
    if not re.fullmatch(r"[0-9a-f]{40}", head):
        raise ValueError("需要完整候选 SHA")
    path = run_path(run) / f"decision-{head}.json"
    if not path.is_file():
        raise ValueError(f"该候选尚未取得用户签收：{head}")
    record = read_json(path)
    packet = verify_packet(Path(checked_file(record["packet"], record["packet_sha256"])))
    decision = record["decision"]
    validate_decision(decision, packet)
    if packet["head"] != head or decision["decision"] != "approved":
        raise ValueError("该候选缺少有效的通过决议")
    task = find_task(tasks_for(run), SIGNOFF)
    expected = json.dumps(decision, ensure_ascii=False, sort_keys=True)
    if not any(g["id"] == decision["gate_id"] and g.get("resolution") == expected
               for g in task_gates(run, task["id"])):
        raise ValueError("Orca gate 上没有匹配的用户决议")
    return {"allowed": True, "head": head, "apk_sha256": packet["apk_sha256"], "record": str(path)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run")
    actions = parser.add_subparsers(dest="action", required=True)
    preparation = actions.add_parser("prepare")
    preparation.add_argument("--candidate", required=True, type=Path)
    preparation.add_argument("--media", required=True, type=Path)
    decision = actions.add_parser("record")
    decision.add_argument("--packet", required=True, type=Path)
    decision.add_argument("--decision", required=True, type=Path)
    release = actions.add_parser("downstream")
    release.add_argument("--head", required=True)
    args = parser.parse_args()
    if args.action == "downstream":
        result = downstream(args.run, args.head)
    else:
        with exclusive(run_path(args.run) / "signoff.lock"):
            if args.action == "prepare":
                result = prepare(args.run, args.candidate, args.media)
            else:
                result = record_decision(args.run, args.packet, args.decision)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        main()
    except (ValueError, RuntimeError, OSError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
