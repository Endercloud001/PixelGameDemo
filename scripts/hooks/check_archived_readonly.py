#!/usr/bin/env python3
"""拦截对 docs/archived/ 已归档文档的正文改写与删除。

归档区是历史快照，只读。允许的变更只有两类：

* 在 ``docs/archived/`` 下新增文件（``A``）；
* 从 ``docs/archived/`` 之外以 100% 相似度重命名迁入（``R100``，原路径不在归档区下）。

拦截的变更：

* 修改归档区已有文件（``M``/``T``）；
* 删除归档区已有文件（``D``）；
* 从归档区内重命名、或移出归档区；
* 迁入归档区时改动了正文（``R`` 相似度 < 100）。

用法：

    python -B scripts/hooks/check_archived_readonly.py --staged
    python -B scripts/hooks/check_archived_readonly.py --base origin/main --head HEAD

``--staged`` 用于 ``.githooks/pre-commit``，检查暂存区（``git diff --cached``）。
``--base/--head`` 用于 CI 的 ``pull_request``，检查 ``<base>...<head>`` 差异，并读取
``<base>..<head>`` 的提交说明。

豁免：本地设置环境变量 ``ALLOW_ARCHIVED_EDIT=1``；PR 模式下提交说明包含
``[allow-archived-edit]``。拦截时向 stderr 打印违规文件与豁免方式，退出码 1。

实现注意：这里刻意使用 git 默认的 50% 重命名阈值（``-M``），再单独断言相似度必须为
100%。若直接用 ``--find-renames=100%``，迁移同时改正文会被拆成 ``D`` + ``A``，而 ``A``
（新增归档文件）是允许的，会漏检。
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ARCHIVED = "docs/archived"
ALLOW_ENV = "ALLOW_ARCHIVED_EDIT"
ALLOW_MARKER = "[allow-archived-edit]"

STATUS_LABEL = {
    "M": "修改正文",
    "T": "类型变更",
    "D": "删除",
    "U": "未解决的冲突",
    "B": "断开的配对",
    "A": "新增",
}


def git(repo: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(repo), "-c", "core.quotepath=false", *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
    )


def die(msg: str) -> None:
    sys.stderr.write(msg + "\n")
    raise SystemExit(2)


def in_archived(path: str) -> bool:
    p = path.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p == ARCHIVED or p.startswith(ARCHIVED + "/")


def parse_name_status_z(out: str) -> list[tuple[str, str, str]]:
    """解析 ``git diff --name-status -z`` 的输出。

    每项为 ``(status, old_path, new_path)``；非重命名/复制项的两条路径相同。
    """
    parts = out.split("\0")
    entries: list[tuple[str, str, str]] = []
    i = 0
    while i < len(parts):
        status = parts[i]
        i += 1
        if not status:
            continue
        if status[0] in ("R", "C"):
            if i + 1 >= len(parts):
                break
            entries.append((status, parts[i], parts[i + 1]))
            i += 2
        else:
            if i >= len(parts):
                break
            entries.append((status, parts[i], parts[i]))
            i += 1
    return entries


def rename_score(status: str) -> int:
    suffix = status[1:]
    return int(suffix) if suffix.isdigit() else 100


def find_violations(
    entries: list[tuple[str, str, str]],
) -> list[tuple[str, str, str, str]]:
    """返回 ``(status, old_path, new_path, reason)`` 列表。"""
    bad: list[tuple[str, str, str, str]] = []
    for status, old, new in entries:
        kind = status[0]
        if kind == "R":
            if in_archived(new) and in_archived(old):
                bad.append((status, old, new, "归档区内重命名"))
            elif in_archived(new) and rename_score(status) < 100:
                bad.append((status, old, new, "迁入归档区时改动了正文"))
            elif in_archived(old) and not in_archived(new):
                bad.append((status, old, new, "从归档区移出"))
        elif kind in ("A", "C"):
            # 归档区新增文件、或从归档区复制（原文件未改动）都放行。
            continue
        elif in_archived(old):
            bad.append((status, old, new, STATUS_LABEL.get(kind, "变更")))
    return bad


def diff_entries(
    repo: Path, diff_args: list[str], desc: str
) -> list[tuple[str, str, str]]:
    result = git(repo, "diff", "--name-status", "-M", "-z", *diff_args)
    if result.returncode != 0:
        die(f"无法读取{desc}差异：{result.stderr.strip()}")
    return parse_name_status_z(result.stdout)


def report_violations(bad: list[tuple[str, str, str, str]]) -> int:
    lines = [f"[archived-readonly] 拦截 {len(bad)} 处对 {ARCHIVED}/ 已归档文档的改写："]
    for status, old, new, reason in bad:
        if old != new:
            lines.append(f"  - {status} {old} -> {new}（{reason}）")
        else:
            lines.append(f"  - {status} {old}（{reason}）")
    lines.extend(
        [
            "归档文档只读。若确需改动，请走显式豁免：",
            f"  * 本地提交前：设置环境变量 {ALLOW_ENV}=1；",
            f"  * PR：在提交说明中加入 {ALLOW_MARKER}。",
        ]
    )
    sys.stderr.write("\n".join(lines) + "\n")
    return 1


def has_allow_marker(repo: Path, base: str, head: str) -> bool:
    """仅当提交标题包含标记，或提交正文出现独立成行的标记时豁免，避免说明文字误触发。"""
    subjects = git(repo, "log", "--format=%s", f"{base}..{head}")
    if subjects.returncode != 0:
        die(f"无法读取 {base}..{head} 的提交说明：{subjects.stderr.strip()}")
    if ALLOW_MARKER in subjects.stdout:
        return True
    bodies = git(repo, "log", "--format=%b", f"{base}..{head}")
    if bodies.returncode != 0:
        die(f"无法读取 {base}..{head} 的提交正文：{bodies.stderr.strip()}")
    return bool(re.search(rf"(?m)^\s*{re.escape(ALLOW_MARKER)}\s*$", bodies.stdout))


def _ensure_utf8_streams() -> None:
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if callable(reconfigure):
            reconfigure(encoding="utf-8", errors="replace")


def main(argv: list[str] | None = None) -> int:
    _ensure_utf8_streams()
    ap = argparse.ArgumentParser(
        description="拦截对 docs/archived/ 已归档文档的正文改写与删除"
    )
    ap.add_argument(
        "--staged", action="store_true", help="检查暂存区（供 .githooks/pre-commit 使用）"
    )
    ap.add_argument("--base", metavar="REF", help="差异基准 ref（与 --head 成对使用）")
    ap.add_argument("--head", metavar="REF", help="差异目标 ref（与 --base 成对使用）")
    ap.add_argument(
        "--repo",
        type=Path,
        default=Path("."),
        help="git 仓库目录，默认当前目录（便于单元测试指向临时仓库）",
    )
    args = ap.parse_args(argv)

    if args.staged and (args.base or args.head):
        ap.error("--staged 不能与 --base/--head 同时使用")
    if not args.staged and not (args.base and args.head):
        ap.error("需要 --staged，或同时提供 --base 与 --head")

    if os.environ.get(ALLOW_ENV) == "1":
        print(f"[archived-readonly] {ALLOW_ENV}=1，已豁免归档区检查。")
        return 0

    repo: Path = args.repo

    if args.staged:
        entries = diff_entries(
            repo, ["--cached"], "暂存区"
        )
        bad = find_violations(entries)
    else:
        base, head = args.base, args.head
        entries = diff_entries(repo, [f"{base}...{head}"], "提交范围")
        if has_allow_marker(repo, base, head):
            print(f"[archived-readonly] 提交说明包含 {ALLOW_MARKER}，已豁免归档区检查。")
            return 0
        bad = find_violations(entries)

    if bad:
        return report_violations(bad)

    print(f"[archived-readonly] 通过：未发现对 {ARCHIVED}/ 的违规变更。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
