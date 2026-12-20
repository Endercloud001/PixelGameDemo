#!/usr/bin/env python3
"""阶段 7 Wave 1 的 Orca 任务图、派发和接管入口。"""

import argparse
import json
import os
import subprocess
import sys
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

from orca_candidate import REPO, ROOT, git, github, read_json

STATE = ROOT / "reports" / "orca-factory"
MAPPING = "docs/specs_and_tickets/stage-7-presentation.tickets.json"
SIGNOFF = "S7W1/signoff"
INTEGRATE = "S7W1/integrate"


def orca(*args):
    cli = os.environ.get("ORCA_CLI_COMMAND") or ("orca.exe" if os.name == "nt" else "orca")
    process = subprocess.run(
        [cli, "orchestration", *args, "--json", "--environment", "local"],
        encoding="utf-8", capture_output=True, cwd=ROOT, timeout=45,
    )
    result = json.loads(process.stdout)
    if not result["ok"]:
        raise ValueError(json.dumps(result["error"], ensure_ascii=False))
    return result["result"]


def issue_key(number):
    return f"S7W1/issue-{number}"


def plan():
    local = git("rev-parse", "HEAD")
    remote = github("git/ref/heads/main")["object"]["sha"]
    if local != remote or git("branch", "--show-current") != "main":
        raise ValueError(f"主控树需先同步 main。local={local} remote={remote}")
    official = json.loads(git("show", f"{remote}:{MAPPING}"))["tickets"]
    wave = [ticket for ticket in official if ticket["key"].startswith("T1-")]
    if len(wave) != 3:
        raise ValueError("正式映射中的 Wave 1 工单数量与签收契约不符")
    selected = {ticket["issue"] for ticket in wave}
    external = {n for ticket in wave for n in ticket["blocked_by_issues"]} - selected
    issues = {i: github(f"issues/{i}") for i in sorted(selected | external)}
    tasks = []
    for ticket in wave:
        number = ticket["issue"]
        expected = set(ticket["blocked_by_issues"])
        actual = {i["number"] for i in github(f"issues/{number}/dependencies/blocked_by")}
        if actual != expected:
            raise ValueError(f"#{number} 依赖漂移：GitHub {sorted(actual)}，正式映射 {sorted(expected)}")
        for dependency in expected - selected:
            if issues[dependency]["state_reason"] != "completed":
                raise ValueError(f"#{number} 等待 #{dependency} 完成")
        if issues[number]["state"] != "open":
            raise ValueError(f"#{number} 已离开 Wave 1 开工队列，先复核现场")
        tasks.append({
            "key": issue_key(number),
            "title": issues[number]["title"],
            "deps": [issue_key(n) for n in sorted(expected & selected)],
            "issue": number,
            "spec": (
                f"工单 #{number}（{issues[number]['html_url']}），基线 {remote}。"
                "遵循 AGENTS.md、正式规格、工单写入范围和派发约定。"
                "同一问题三次假设失败或出现振荡即交接。只在本工单 worktree 实施和取证。"
                "开工报告 task、dispatch、模型/effort、实际 HEAD、分支与工作树。"
                "取证目录 reports/orca-factory/worker/，保存 start.json 与定向回归原始结果。"
                "只提交本地实施分支。同步、PR、合入与关单由主控按授权负责。\n\n"
                f"{issues[number]['body']}"
            ),
        })
    tasks.extend((
        {
            "key": INTEGRATE,
            "title": "三张标杆票合入后冻结共同签收候选",
            "deps": [task["key"] for task in tasks],
            "spec": (
                "核对 #155–#157 均已按授权合入且实施提交是共同候选祖先。"
                "执行双轴、全量、双端验包并备齐签收一材料；通过后交给人工签收任务。"
            ),
        },
        {
            "key": SIGNOFF,
            "title": "人工签收一 · Wave 1 同候选",
            "deps": [INTEGRATE],
            "spec": (
                "由用户在同一候选的 Windows 与 Android 包体验三张标杆票。"
                "按正式逐票表签收一记录逐项反馈、设备、候选 SHA 与 APK 哈希。"
            ),
        },
    ))
    return {"repository": REPO, "base": remote, "tasks": tasks}


def tasks_for(run):
    tasks = orca("task-list", "--run", run, "--full")["tasks"]
    for task in tasks:
        if isinstance(task["deps"], str):
            task["deps"] = json.loads(task["deps"])
    return tasks


def workers_for(run):
    workers = []
    cursor = []
    while True:
        page = orca("worker-list", "--run", run, "--full", *cursor)
        workers.extend(page["workers"])
        next_cursor = page["page"].get("nextCursor")
        if not next_cursor:
            return workers
        cursor = ["--cursor", next_cursor]


def run_path(run):
    if not run.startswith("run_") or not run[4:].isalnum():
        raise ValueError("需要 Orca Run ID")
    return STATE / run


def persist(path, record):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as output:
        json.dump(record, output, ensure_ascii=False, indent=2)
        output.flush()
        os.fsync(output.fileno())


def record_time():
    return datetime.now(timezone.utc).isoformat(timespec="microseconds")


@contextmanager
def exclusive(path):
    """锁随持有进程退出释放，接管者可以立刻重新核对持久回执。"""
    with path.open("a+b") as lock:
        lock.seek(0)
        if os.name == "nt":
            import msvcrt

            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def log(run, action, detail):
    path = run_path(run) / "decisions.tsv"
    if not path.exists():
        path.write_text("ts\tphase\tdecision\twhy\tevidence\tresult\n", encoding="utf-8")
    values = (record_time(), "G6", action, detail["why"], detail["evidence"], detail["result"])
    with path.open("a", encoding="utf-8") as output:
        output.write("\t".join(str(value).replace("\t", " ").replace("\n", " ") for value in values) + "\n")


def register(run):
    directory = run_path(run)
    directory.mkdir(parents=True, exist_ok=True)
    with exclusive(directory / "register.lock"):
        path = directory / "plan.json"
        desired = read_json(path) if path.is_file() else plan()
        if not path.is_file():
            persist(path, desired)
        orca("run-show", "--id", run)
        existing = tasks_for(run)
        mapping = {}
        for task in desired["tasks"]:
            title = f"[{task['key']}] {task['title']}"
            matches = [t for t in existing if (t.get("task_title") or "").startswith(f"[{task['key']}] ")]
            deps = [mapping[key] for key in task["deps"]]
            if matches:
                if len(matches) != 1 or set(matches[0]["deps"]) != set(deps) or matches[0]["spec"].strip() != task["spec"].strip():
                    raise ValueError(f"任务 {task['key']} 与原登记冲突")
                mapping[task["key"]] = matches[0]["id"]
                continue
            result = orca("task-create", "--run", run, "--task-title", title, "--deps",
                          json.dumps(deps), "--spec", task["spec"], "--full")
            task_id = (result.get("task") or result).get("id") or result.get("taskId")
            if not task_id:
                raise ValueError(f"任务 {task['key']} 返回未知，先重新核对 task-list")
            mapping[task["key"]] = task_id
            log(run, f"登记 {task['key']}", {
                "why": "按已合入映射登记依赖", "evidence": task_id, "result": "registered",
            })
        return {"run": run, "base": desired["base"], "tasks": mapping}


def worker_workspace(worker):
    resource = worker.get("resource") or {}
    selector = resource.get("worktreeId") or (worker["projection"].get("workspace") or {}).get("id")
    if not selector or "::" not in selector or worker["projection"]["host"]["kind"] != "local":
        return None
    path = Path(selector.split("::", 1)[1])
    if not (path / ".git").exists():
        return {"path": str(path), "availability": "missing"}
    head = git("rev-parse", "HEAD", cwd=path)
    manifests = []
    unfinished = []
    for file in sorted((path / "reports").glob("test-*/test_manifest.json")):
        try:
            data = read_json(file)
        except (ValueError, OSError):
            unfinished.append(str(file))
            continue
        if data["commit_sha"] == head:
            manifests.append({"path": str(file), "scope": data["scope"], "exit": data["entry_exit"]})
    for folder in (path / "reports").glob("test-*"):
        if (folder / "diagnostics.log").is_file() and not (folder / "test_manifest.json").is_file():
            unfinished.append(str(folder / "diagnostics.log"))
    start_path = path / "reports" / "orca-factory" / "worker" / "start.json"
    start = read_json(start_path) if start_path.is_file() else None
    if start and start.get("dispatch") != worker["dispatchId"]:
        start = None
    return {
        "path": str(path), "head": head, "branch": git("branch", "--show-current", cwd=path),
        "dirty": bool(git("status", "--porcelain", cwd=path)), "start": start, "manifests": manifests,
        "reports_without_completion": unfinished,
    }


def snapshot(run):
    directory = run_path(run)
    detail = orca("run-show", "--id", run)
    tasks = tasks_for(run)
    workers = workers_for(run)
    pending = orca("gate-list", "--run", run)["gates"]
    entry = {
        "observed_at": record_time(),
        "run": detail,
        "plan": read_json(directory / "plan.json") if (directory / "plan.json").is_file() else None,
        "tasks": [{"id": t["id"], "title": t["task_title"], "deps": t["deps"], "status": t["status"]}
                  for t in tasks],
        "workers": [{**w, "git": worker_workspace(w)} for w in workers],
        "gates": pending,
        "local_attempts": [str(path) for path in sorted(directory.glob("dispatch-*.json"))],
    }
    return entry


def dispatch(args):
    run = args.run
    directory = run_path(run)
    desired = read_json(directory / "plan.json")
    key = issue_key(args.issue)
    task = next((t for t in tasks_for(run) if (t["task_title"] or "").startswith(f"[{key}] ")), None)
    if task is None:
        raise ValueError(f"Run 中没有 {key}")
    task_id = task["id"]
    with exclusive(directory / f"{task_id}.lock"):
        history = [w for w in workers_for(run) if w["taskId"] == task_id]
        if history and not args.retry_of and not args.retry_request:
            return {"run": run, "task": task_id, "dispatch_exists": history[0]["dispatchId"]}
        if not history and not args.retry_request and task["status"] != "ready":
            raise ValueError(f"任务尚未就绪：{task['status']}")
        suffix = args.retry_of or "first"
        attempt = directory / f"dispatch-{task_id}-{suffix}.json"
        command = [
            sys.executable, "-B", "scripts/hooks/dispatch_worker.py",
            "--agent", args.agent, "--model", args.model, "--effort", args.effort,
            "--", "--task", task_id, "--run", run, "--environment", "local", "--json", "--full",
        ]
        if args.retry_of:
            previous = next((w for w in history if w["dispatchId"] == args.retry_of), None)
            if not previous or previous["projection"]["liveness"]["verdict"] != "exited":
                raise ValueError("恢复前须确认原派发已退出")
            if not args.retry_request and history[0]["dispatchId"] != args.retry_of:
                return {"run": run, "task": task_id, "dispatch_exists": history[0]["dispatchId"]}
            command.extend(("--retry-of", args.retry_of))
        else:
            if not args.retry_request and (git("rev-parse", "HEAD") != desired["base"] or
                    github("git/ref/heads/main")["object"]["sha"] != desired["base"]):
                raise ValueError("冻结基线已变化，先重新核对主线与工作树")
            command.extend(("--worktree", "new-child", "--name", f"s7-w1-{args.issue}",
                            "--base-branch", desired["base"]))
        if args.retry_request:
            past = read_json(attempt)
            if past["command"] != command or past.get("request_id") != args.retry_request:
                raise ValueError("请求重放必须使用原始命令与 Orca 回执的 requestId")
            command.extend(("--retry-request", args.retry_request))
        else:
            if attempt.exists():
                raise ValueError(f"已有发出记录，先查 Orca，再按原请求恢复：{attempt}")
            persist(attempt, {"command": command, "recorded_at": record_time()})
        try:
            process = subprocess.run(command, encoding="utf-8", capture_output=True, cwd=ROOT, timeout=90)
        except subprocess.TimeoutExpired as error:
            raise ValueError(f"派发结果待核实，勿重复建树。见 {attempt}") from error
        receipt_path = directory / f"receipt-{task_id}-{record_time().replace(':', '')}.json"
        if not process.stdout and (
                process.returncode == 127 or
                (process.returncode == 2 and "dispatch_worker.py: error:" in process.stderr)):
            persist(receipt_path, {"returncode": process.returncode, "stderr": process.stderr, "started": False})
            attempt.rename(receipt_path.with_name(f"local-rejected-{receipt_path.name}"))
            raise ValueError(f"派发入口在调用 Orca 前拒绝，核对回执后可继续：{receipt_path}")
        try:
            raw = json.loads(process.stdout)
        except json.JSONDecodeError as error:
            persist(receipt_path, {"returncode": process.returncode, "stderr": process.stderr, "stdout": process.stdout})
            raise ValueError(f"派发结果待核实，勿重复建树。见 {receipt_path}") from error
        persist(receipt_path, {"returncode": process.returncode, "stderr": process.stderr, "receipt": raw})
        if process.returncode:
            request_id = (raw.get("error", {}).get("data") or {}).get("requestId")
            if request_id:
                updated = read_json(attempt)
                updated["request_id"] = request_id
                with attempt.open("w", encoding="utf-8") as output:
                    json.dump(updated, output, ensure_ascii=False, indent=2)
            raise ValueError(f"派发失败，查回执：{receipt_path}")
        log(run, f"派发 {key}", {
            "why": "实施工单", "evidence": receipt_path, "result": "accepted",
        })
        return raw


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    actions.add_parser("plan")
    for action in ("register", "snapshot", "dispatch"):
        sub = actions.add_parser(action)
        sub.add_argument("run")
        if action == "snapshot":
            sub.add_argument("--save", action="store_true")
        if action == "dispatch":
            sub.add_argument("issue", type=int)
            for option in ("agent", "model", "effort"):
                sub.add_argument(f"--{option}", required=True)
            sub.add_argument("--retry-of")
            sub.add_argument("--retry-request")
    args = parser.parse_args()
    if args.action == "plan":
        result = plan()
    elif args.action == "register":
        result = register(args.run)
    elif args.action == "snapshot":
        result = snapshot(args.run)
        if args.save:
            name = f"snapshot-{record_time().replace(':', '')}.json"
            path = run_path(args.run) / name
            persist(path, result)
            result = {"snapshot": str(path), "tasks": len(result["tasks"]), "workers": len(result["workers"])}
    else:
        result = dispatch(args)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        main()
    except (ValueError, RuntimeError, OSError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
