#!/usr/bin/env python3
"""按 tickets JSON 幂等同步 GitHub issue 的依赖边。

用法：
    python scripts/sync_issue_deps.py --dry-run   # 只打印差异
    python scripts/sync_issue_deps.py --apply     # 补齐缺失边、清理多余边并复核
    python scripts/sync_issue_deps.py --source docs/specs_and_tickets/<stage>.tickets.json --dry-run

切片依赖边的真相源由各阶段 JSON 指定，用 ``--source`` 指向该阶段文件。默认读取已归档的
VS1 工单：``docs/archived/vs1-vs2/vertical-slice-1.tickets.json``。

退出码 0 表示 FAIL=0。任何读取或写入错误都会以退出码 2 报出，不静默跳过；指定的
``--source`` 文件不存在时同样以退出码 2 给出清晰报错。
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SOURCE = ROOT / "docs" / "archived" / "vs1-vs2" / "vertical-slice-1.tickets.json"


def gh(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["gh", *args], capture_output=True, text=True, encoding="utf-8"
    )


def die(msg: str) -> None:
    sys.stderr.write(msg + "\n")
    sys.exit(2)


def repo_name() -> str:
    r = gh("repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner")
    if r.returncode != 0:
        die(f"无法确定仓库；请在仓库目录内运行。gh 输出：{r.stderr.strip()}")
    return r.stdout.strip()


def actual_deps(name: str, issue: int) -> set[int]:
    r = gh("api", f"repos/{name}/issues/{issue}/dependencies/blocked_by")
    if r.returncode != 0:
        die(f"读取 #{issue} 的依赖失败：{r.stderr.strip()}")
    data = json.loads(r.stdout or "[]")
    return {int(x["number"]) for x in data}


def explicit_source(argv: list[str]) -> Path | None:
    """在 argparse 之前解析 --source，确保文件缺失时始终给出清晰报错。"""
    for i, arg in enumerate(argv):
        if arg == "--source" and i + 1 < len(argv):
            return Path(argv[i + 1])
        if arg.startswith("--source="):
            return Path(arg.split("=", 1)[1])
    return None


def main() -> int:
    argv = sys.argv[1:]
    if not any(a in ("-h", "--help") for a in argv):
        early = explicit_source(argv)
        if early is not None and not early.is_file():
            die(f"tickets 源文件不存在：{early}")

    ap = argparse.ArgumentParser(description="按 tickets JSON 同步 GitHub issue 依赖边")
    ap.add_argument(
        "--source",
        type=Path,
        default=DEFAULT_SOURCE,
        help=f"切片 tickets JSON 路径（默认 {DEFAULT_SOURCE.relative_to(ROOT)}）",
    )
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--dry-run", action="store_true", help="只打印差异，不修改")
    g.add_argument("--apply", action="store_true", help="补齐缺失边、清理多余边")
    args = ap.parse_args(argv)

    source: Path = args.source
    if not source.is_file():
        die(f"tickets 源文件不存在：{source}")

    data = json.loads(source.read_text(encoding="utf-8"))
    name = repo_name()
    drift = 0

    for t in data["tickets"]:
        issue = int(t["issue"])
        want = {int(x) for x in t.get("blocked_by_issues", [])}
        have = actual_deps(name, issue)
        add, rm = sorted(want - have), sorted(have - want)
        if not add and not rm:
            continue

        label = f"#{issue} {t['title']}"
        if args.dry_run:
            print(f"DRIFT {label}: +{add or '[]'} -{rm or '[]'}")
            drift += 1
            continue

        for n in add:
            r = gh("issue", "edit", str(issue), "--add-blocked-by", str(n))
            if r.returncode != 0:
                die(f"{label}: 添加 #{n} 失败：{r.stderr.strip()}")
        for n in rm:
            r = gh("issue", "edit", str(issue), "--remove-blocked-by", str(n))
            if r.returncode != 0:
                die(f"{label}: 移除 #{n} 失败：{r.stderr.strip()}")

        have = actual_deps(name, issue)
        if have != want:
            print(f"FAIL {label}: 期望 {sorted(want)} 实际 {sorted(have)}")
            drift += 1

    if args.dry_run:
        print("DRIFT=0" if drift == 0 else f"DRIFT={drift}")
    else:
        print("FAIL=0" if drift == 0 else f"FAIL={drift}")

    return 0 if drift == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
