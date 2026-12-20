#!/usr/bin/env python3
"""只读汇总 GitHub PR 候选和本地验收清单，输出 UTF-8 JSON。"""

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

from evidence_guard import verify_test_manifest
from run_android_24_nodes import summarize_evidence, validate_evidence_report

REPO = "Endercloud001/PixelGameDemo"
ROOT = Path(__file__).resolve().parents[2]
AXES = ("Standards", "Spec")
CHECKS = ("Clean checkout tests", "Windows export gameplay smoke", "Android candidate gate")
RUN_URL = re.compile(r"https://github\.com/" + re.escape(REPO) + r"/actions/runs/(\d+)/job/\d+")
SUMMARY_SHA = re.compile(
    r"(?:候选|candidate|Head SHA)\s*[:：]?\s*`?([0-9a-f]{40})(?![0-9a-f])",
    re.IGNORECASE,
)


def git(*args, cwd=ROOT):
    return subprocess.check_output(
        ["git", *args], cwd=cwd, encoding="utf-8", timeout=15
    ).strip()


def github(path, collection=None):
    args = ["gh", "api", "--method", "GET", f"repos/{REPO}/{path}"]
    if collection:
        args.extend(("--paginate", "--slurp"))
    result = subprocess.run(args, capture_output=True, encoding="utf-8", timeout=90)
    result.check_returncode()
    data = json.loads(result.stdout)
    if collection:
        return [row for page in data for row in page[collection]]
    return data


def read_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


def digest(path):
    checksum = hashlib.sha256()
    with Path(path).open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            checksum.update(chunk)
    return checksum.hexdigest()


def checked_file(path, sha256):
    actual = digest(path)
    if actual != sha256:
        raise ValueError(f"文件哈希不符：{path}")
    return str(path)


def ci_history(pr, api=github):
    head = pr["head"]["sha"]
    checks = api(f"commits/{head}/check-runs?filter=all&per_page=100", "check_runs")
    run_ids = set()
    for check in checks:
        match = RUN_URL.fullmatch(check.get("details_url") or "")
        if match:
            run_ids.add(int(match[1]))
    jobs = {}
    for run_id in sorted(run_ids):
        run = api(f"actions/runs/{run_id}")
        if (
            run["event"] != "pull_request"
            or run["head_sha"] != head
            or run["head_branch"] != pr["head"]["ref"]
            or (run["pull_requests"] and pr["number"] not in {p["number"] for p in run["pull_requests"]})
        ):
            continue
        for job in api(f"actions/runs/{run_id}/jobs?filter=all&per_page=100", "jobs"):
            if job["head_sha"] != head:
                continue
            jobs[(run_id, job["run_attempt"], job["id"])] = {
                "run_id": run_id,
                "attempt": job["run_attempt"],
                "job_id": job["id"],
                "workflow": run["path"],
                "name": job["name"],
                "status": job["status"],
                "conclusion": job["conclusion"],
                "url": job["html_url"],
            }
    history = [jobs[key] for key in sorted(jobs)]
    latest = {}
    for job in history:
        latest[(job["workflow"], job["name"])] = job
    return history, list(latest.values())


def validate_evidence(path, head, tree):
    return verify_evidence(read_json(path), head, tree)


def verify_evidence(evidence, head, tree):
    if evidence["head"] != head or evidence["tree"] != tree:
        raise ValueError(f"验收清单属于 {evidence['head']}，当前候选为 {head}")
    repo = Path(evidence["worktree"]).resolve()
    if not repo.is_dir() or git("rev-parse", f"{evidence['base']}^{{commit}}", cwd=repo) != evidence["base"]:
        raise ValueError("候选基线无法核验")
    subprocess.run(
        ["git", "merge-base", "--is-ancestor", evidence["base"], head],
        cwd=repo, check=True, timeout=15,
    )
    tests = verify_test_manifest(repo, evidence["test_manifest"], head)
    if tests["junit"]["skipped"]:
        raise ValueError("候选全量 JUnit 存在跳过用例")
    reviews = {}
    for axis in AXES:
        record = evidence["reviews"][axis]
        if record["head"] != head or record["base"] != evidence["base"] or record["verdict"] != "pass":
            raise ValueError(f"{axis} 评审与当前候选或基线不符")
        reviews[axis] = {**record, "source": checked_file(record["source"], record["source_sha256"])}
    packages = {}
    for platform in ("windows", "android"):
        record = evidence["packages"][platform]
        if record["head"] != head or record["tree"] != tree:
            raise ValueError(f"{platform} 实包与当前候选不符")
        packages[platform] = {**record, "file": checked_file(record["file"], record["sha256"])}
    samples = {"emulator": None, "physical": None}
    for kind, record in evidence.get("android_samples", {}).items():
        if kind not in samples or record["head"] != head:
            raise ValueError(f"Android 采样来源或候选不符：{kind}")
        checked_file(record["source"], record["source_sha256"])
        actual = read_json(record["source"])
        problems = validate_evidence_report(actual, require_complete_seconds=(kind == "physical"))
        measured = summarize_evidence(actual)
        if problems or not actual["gate"]["passed"]:
            raise ValueError(f"Android {kind} 样本未通过门禁：{problems}")
        if kind == "physical" and (
                not actual["gate"].get("performance_required")
                or not measured["surfaceflinger_fps"]["complete_seconds"]):
            raise ValueError("真机证据缺少发布采样，不能用模拟器或仅玩法报告填充")
        checked_file(record["build_report"], record["build_report_sha256"])
        build = read_json(record["build_report"])
        build_sha = build["build_sha"]
        parents = git("show", "-s", "--format=%P", build_sha, cwd=repo).split()
        if (
            actual["installed_apk_sha256"].lower() != record["apk_sha256"]
            or build["apk_sha256"].lower() != record["apk_sha256"]
            or git("rev-parse", f"{build_sha}^{{tree}}", cwd=repo) != tree
            or (build_sha != head and head not in parents)
        ):
            raise ValueError(f"Android 安装包哈希不符：{kind}")
        samples[kind] = {**record, "metrics": measured, "total_pss_kb": actual["total_pss_kb"]}
    return {
        "base": evidence["base"],
        "tests": tests,
        "reviews": reviews,
        "packages": packages,
        "android_samples": samples,
    }


def seal(inputs, head, output):
    """从主控选定的原始证据计算完整清单。"""
    data = read_json(inputs)
    repo = Path(data["worktree"]).resolve()
    head = head or data["head"]
    tree = git("rev-parse", f"{head}^{{tree}}", cwd=repo)
    if git("rev-parse", f"{head}^{{commit}}", cwd=repo) != head or data["head"] != head:
        raise ValueError("组包需要与输入一致的完整候选 SHA")
    record = {**data, "worktree": str(repo), "tree": tree}
    for review in record["reviews"].values():
        review["source_sha256"] = digest(review["source"])
    for package in record["packages"].values():
        actual = digest(package["file"])
        if package["sha256"] != actual:
            raise ValueError(f"无法重现实包校验哈希：{package['file']}")
    for sample in record.get("android_samples", {}).values():
        sample["source_sha256"] = digest(sample["source"])
        sample["build_report_sha256"] = digest(sample["build_report"])
    verify_evidence(record, head, tree)
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.is_file():
        if read_json(output) != record:
            raise ValueError(f"同候选已存另一份清单：{output}")
    else:
        with output.open("x", encoding="utf-8") as target:
            json.dump(record, target, ensure_ascii=False, indent=2)
    return {"head": head, "tree": tree, "evidence": str(output)}


def body_evidence(body, head):
    recorded = sorted({value.lower() for value in SUMMARY_SHA.findall(body or "")})
    if not recorded:
        return {"status": "missing", "heads": []}
    return {"status": "current" if recorded == [head] else "stale", "heads": recorded}


def summary(head, evidence):
    if evidence is None:
        return None
    junit = evidence["tests"]["junit"]
    return "\n".join((
        "## 候选验收证据",
        "",
        f"- 候选 `{head}`",
        f"- Standards 和 Spec 均通过。JUnit {junit['tests']}/{junit['tests']}，SHA-256 `{junit['sha256']}`。",
        f"- Windows 本机包 SHA-256 `{evidence['packages']['windows']['sha256']}`。",
        f"- Android 本机 APK SHA-256 `{evidence['packages']['android']['sha256']}`。",
    ))


def receipt(pr, evidence_path=None, api=github):
    head = pr["head"]["sha"]
    tree = api(f"git/commits/{head}")["tree"]["sha"]
    history, latest = ci_history(pr, api)
    ci = {}
    for name in CHECKS:
        matches = [job for job in latest if job["name"] == name]
        ci[name] = matches[0] if len(matches) == 1 else {"status": "missing" if not matches else "ambiguous"}
    evidence = None
    evidence_error = None
    if evidence_path and evidence_path.is_file():
        try:
            evidence = validate_evidence(evidence_path, head, tree)
        except (ValueError, RuntimeError, OSError, KeyError, subprocess.SubprocessError) as error:
            evidence_error = str(error)
    return {
        "repository": REPO,
        "pr": pr["number"],
        "head": head,
        "tree": tree,
        "merged": pr["merged"],
        "ci": ci,
        "ci_history": history,
        "ci_passed": all(job.get("conclusion") == "success" for job in ci.values()),
        "local_evidence": evidence,
        "local_evidence_error": evidence_error,
        "pr_body": body_evidence(pr.get("body"), head),
        "pr_summary_markdown": summary(head, evidence),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pr", type=int, nargs="?")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--evidence", type=Path)
    mode.add_argument("--seal", type=Path, help="从选定的本地原始报告生成候选清单")
    parser.add_argument("--output", type=Path, help="组包输出；无 PR 的签收候选必须显式填写")
    args = parser.parse_args()
    if args.output and not args.seal:
        parser.error("--output 只用于 --seal")
    if not args.pr and (not args.seal or not args.output):
        parser.error("需要 PR 编号，或同时指定 --seal 和 --output")
    if not args.pr:
        print(json.dumps(seal(args.seal, None, args.output), ensure_ascii=False, indent=2))
        return 0
    pr = github(f"pulls/{args.pr}")
    default = ROOT / "reports" / "orca-factory" / f"pr-{args.pr}" / f"{pr['head']['sha']}.json"
    if args.seal:
        print(json.dumps(seal(args.seal, pr["head"]["sha"], args.output or default),
                         ensure_ascii=False, indent=2))
        return 0
    path = args.evidence or default
    result = receipt(pr, path)
    current = github(f"pulls/{args.pr}")
    if current["head"]["sha"] != result["head"]:
        raise ValueError("取证期间 PR 候选变化，请按当前 head 重新查询")
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 2 if result["local_evidence_error"] else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        sys.exit(main())
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
