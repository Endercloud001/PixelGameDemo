#!/usr/bin/env python3
"""派发基线与证据交接的确定性校验（阶段 2 复盘 P2-8 / P2-9）。

只做机械判断：把目标 ref 解析为完整 40 位 SHA、核对工作树 HEAD、
读取原型分支指针、分栏格式化测试门禁诊断。不做语义评审，不访问网络。
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence

FULL_SHA_RE = re.compile(r"^[0-9a-f]{40}$")

# 父进程可能带着 linked worktree 的 Git 环境；临时仓库校验必须隔离这些变量。
_STRIPPED_GIT_ENV = frozenset(
    {
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_COMMON_DIR",
        "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES",
        "GIT_PREFIX",
    }
)


class EvidenceGuardError(RuntimeError):
    """确定性校验失败；调用方必须按失败处理，不能降级为警告。"""


def git_env() -> dict[str, str]:
    """构建剥离父仓库 Git 变量的子进程环境，供本地与测试夹具共用。"""
    env = {key: value for key, value in os.environ.items() if key not in _STRIPPED_GIT_ENV}
    env["PYTHONUTF8"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    return env


def _git(repo: str | Path, *args: str, binary: bool = False):
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=not binary,
        encoding=None if binary else "utf-8",
        errors=None if binary else "replace",
        env=git_env(),
    )


def _git_text(repo: str | Path, *args: str, description: str | None = None) -> str:
    result = _git(repo, *args)
    if result.returncode != 0:
        label = description or f"git {' '.join(args)}"
        raise EvidenceGuardError(
            f"{label} 失败（{result.returncode}）：{result.stderr.strip()}"
        )
    return result.stdout.strip()


def _git_bytes(repo: str | Path, *args: str) -> bytes:
    result = _git(repo, *args, binary=True)
    if result.returncode != 0:
        raise EvidenceGuardError(
            f"git {' '.join(args)} 失败（{result.returncode}）："
            f"{result.stderr.decode('utf-8', errors='replace').strip()}"
        )
    return result.stdout


def _require_full_sha(value: str, label: str) -> str:
    if not isinstance(value, str) or not FULL_SHA_RE.match(value):
        raise ValueError(f"{label} 必须是完整 40 位 SHA：{value!r}")
    return value


def resolve_expected_base(repo: str | Path, expected_ref: str) -> str:
    """把目标 ref 解析为完整 40 位提交 SHA；短 SHA 与分支名不直接当基线。"""
    if not isinstance(expected_ref, str) or not expected_ref.strip():
        raise ValueError("expected_ref 不能为空")
    sha = _git_text(
        repo,
        "rev-parse",
        "--verify",
        "--quiet",
        f"{expected_ref}^{{commit}}",
        description=f"解析基线 ref {expected_ref!r}",
    )
    return _require_full_sha(sha, f"基线 ref {expected_ref!r}")


def _ahead_behind(repo: str | Path, remote_sha: str, local_sha: str) -> tuple[int, int]:
    counts = _git_text(repo, "rev-list", "--left-right", "--count", f"{remote_sha}...{local_sha}").split()
    if len(counts) != 2:
        raise EvidenceGuardError(f"无法解析 ahead/behind：{counts!r}")
    behind, ahead = int(counts[0]), int(counts[1])
    return ahead, behind


def verify_worktree_base(
    repo: str | Path,
    expected_sha: str,
    remote_ref: str | None = None,
    local_ref: str | None = None,
) -> dict:
    """校验工作树 HEAD 与预期基线 SHA 一致，并记录 local/remote ref 差异。"""
    expected = _require_full_sha(expected_sha, "expected_sha")
    head = _git_text(repo, "rev-parse", "HEAD")
    if head != expected:
        raise EvidenceGuardError(f"工作树 HEAD {head} 与预期基线 {expected} 不匹配")
    record = {
        "expected_sha": expected,
        "head_sha": head,
        "matches": True,
        "local_ref": local_ref,
        "local_sha": resolve_expected_base(repo, local_ref) if local_ref else head,
        "remote_ref": remote_ref,
        "remote_sha": None,
        "diverged": None,
        "ahead": None,
        "behind": None,
    }
    if remote_ref:
        record["remote_sha"] = resolve_expected_base(repo, remote_ref)
        record["diverged"] = record["local_sha"] != record["remote_sha"]
        record["ahead"], record["behind"] = _ahead_behind(
            repo, record["remote_sha"], record["local_sha"]
        )
    return record


def _is_ancestor(repo: str | Path, ancestor_sha: str, descendant_sha: str) -> bool:
    result = _git(repo, "merge-base", "--is-ancestor", ancestor_sha, descendant_sha)
    if result.returncode == 0:
        return True
    if result.returncode == 1:
        return False
    raise EvidenceGuardError(
        f"git merge-base --is-ancestor 失败（{result.returncode}）：{result.stderr.strip()}"
    )


def check_prototype_pointer(
    repo: str | Path,
    branch_ref: str,
    doc_path: str,
    main_ref: str = "main",
) -> dict:
    """核验原型文档可从分支指针读取，并明确标记是否已合入主线。"""
    if not isinstance(doc_path, str) or not doc_path.strip():
        raise ValueError("doc_path 不能为空")
    branch_sha = resolve_expected_base(repo, branch_ref)
    content = _git_bytes(repo, "show", f"{branch_sha}:{doc_path}")
    if not content.strip():
        raise EvidenceGuardError(f"原型文档为空：{branch_ref}:{doc_path}")
    main_sha = resolve_expected_base(repo, main_ref)
    merged = _is_ancestor(repo, branch_sha, main_sha)
    return {
        "branch_ref": branch_ref,
        "branch_sha": branch_sha,
        "main_ref": main_ref,
        "main_sha": main_sha,
        "doc_path": doc_path,
        "pointer": f"{branch_ref}:{doc_path}",
        "doc_sha256": hashlib.sha256(content).hexdigest(),
        "doc_bytes": len(content),
        "merged_into_mainline": merged,
        "status": "merged" if merged else "prototype_not_merged",
    }


def write_review_bundle(repo, base_sha, head_sha, output, attachments=()) -> Path:
    """保存提交对象的快照和能实际读取的取证附件，输出目录应由主控持有。"""
    base = resolve_expected_base(repo, _require_full_sha(base_sha, "base_sha"))
    head = resolve_expected_base(repo, _require_full_sha(head_sha, "head_sha"))
    if not _is_ancestor(repo, base, head):
        raise EvidenceGuardError(f"评审 base {base} 不是候选 head {head} 的祖先")
    output = Path(output).resolve()
    if output.exists():
        raise EvidenceGuardError(f"评审交接目录已存在：{output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temporary:
        bundle = Path(temporary) / "bundle"
        bundle.mkdir()
        (bundle / "changes.diff").write_bytes(_git_bytes(repo, "diff", "--binary", base, head))
        _git_text(repo, "archive", "--format=zip", f"--output={bundle / 'head.zip'}", head)
        copied = {}
        if attachments:
            (bundle / "evidence").mkdir()
        for attachment in attachments:
            source = Path(attachment).resolve(strict=True)
            target = bundle / "evidence" / source.name
            if not source.is_file() or target.exists():
                raise EvidenceGuardError(f"证据不是文件或文件名重复：{source}")
            shutil.copyfile(source, target)
            copied[target.relative_to(bundle).as_posix()] = hashlib.sha256(target.read_bytes()).hexdigest()
        record = {
            "base_sha": base,
            "head_sha": head,
            "diff": "changes.diff",
            "snapshot": "head.zip",
            "evidence_sha256": copied,
        }
        (bundle / "review.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
        bundle.rename(output)
    return output


def _require_non_negative_int(value, label: str) -> int:
    if not isinstance(value, int) or isinstance(value, bool) or value < 0:
        raise ValueError(f"{label} 必须是非负整数：{value!r}")
    return value


@dataclass(frozen=True)
class TestGateMetrics:
    """测试门禁两栏原始计数：资源导入/进程退出诊断 vs JUnit 结果。"""

    native_exit: int = 0
    entry_exit: int = 0
    junit_tests: int = 0
    junit_failures: int = 0
    junit_errors: int = 0
    junit_skipped: int = 0

    def __post_init__(self) -> None:
        for field in (
            "native_exit",
            "entry_exit",
            "junit_tests",
            "junit_failures",
            "junit_errors",
            "junit_skipped",
        ):
            _require_non_negative_int(getattr(self, field), field)


DISPATCH_RECORD_FIELDS = (
    "task_id",
    "dispatch_id",
    "workspace",
    "model",
    "effort",
    "base_sha",
    "head_sha",
    "dirty_files",
    "evidence_path",
)


def classify_dispatch_error(
    returncode: int, stderr: str = "", stdout: str = ""
) -> dict:
    """把派发失败分类为参数错误、余额不足、选择器失效或传输失败，避免误用余额降级策略。"""
    combined = f"{stdout}\n{stderr}".lower()
    if returncode == 2 or any(
        token in combined
        for token in ("unknown model option", "invalid_argument", "unrecognized arguments", "必须显式指定", "受管参数")
    ):
        return {"category": "parameter_error", "action": "fix_arguments"}
    if any(
        token in combined
        for token in ("insufficient balance", "quota", "credit", "余额不足")
    ):
        return {"category": "insufficient_balance", "action": "stop_and_fallback"}
    if any(
        token in combined
        for token in ("selector_not_found", "worktree not found", "unknown dispatch")
    ):
        return {"category": "selector_not_found", "action": "verify_selector_and_retry"}
    if returncode == 127 or any(
        token in combined
        for token in (
            "runtime_unavailable",
            "timeout",
            "timed out",
            "unknown command",
            "connection",
            "无法启动 orca",
        )
    ):
        return {"category": "transport_failure", "action": "inspect_state_before_retry"}
    return {"category": "unknown_failure", "action": "inspect_logs"}


def validate_dispatch_record(record: dict) -> list[str]:
    """校验派发恢复记录是否包含必需的基线、工作树与证据指针。"""
    if not isinstance(record, dict):
        return ["派发记录必须是字典"]
    errors: list[str] = []
    for field in DISPATCH_RECORD_FIELDS:
        if field not in record:
            errors.append(f"缺少派发记录字段：{field}")
    for field in ("task_id", "dispatch_id", "workspace", "model", "effort", "evidence_path"):
        value = record.get(field)
        if field in record and (not isinstance(value, str) or not value.strip()):
            errors.append(f"{field} 必须是非空字符串")
    for sha_field in ("base_sha", "head_sha"):
        if sha_field in record:
            value = record[sha_field]
            if not isinstance(value, str) or not FULL_SHA_RE.match(value):
                errors.append(f"{sha_field} 必须是完整 40 位 SHA")
    if "dirty_files" in record and not isinstance(record["dirty_files"], list):
        errors.append("dirty_files 必须是列表")
    return errors


def evaluate_test_gate(
    metrics: TestGateMetrics | None = None,
    **kwargs: int,
) -> dict:
    """把进程退出诊断与 JUnit 失败数作为两栏分别求值。"""
    counts = metrics if metrics is not None else TestGateMetrics(**kwargs)
    diagnostics_failed = counts.native_exit != 0 or counts.entry_exit != 0
    junit_failed = counts.junit_failures > 0 or counts.junit_errors > 0
    return {
        "passed": not diagnostics_failed and not junit_failed,
        "diagnostics": {
            "native_exit": counts.native_exit,
            "entry_exit": counts.entry_exit,
            "failed": diagnostics_failed,
        },
        "junit": {
            "tests": counts.junit_tests,
            "failures": counts.junit_failures,
            "errors": counts.junit_errors,
            "skipped": counts.junit_skipped,
            "failed": junit_failed,
        },
    }


def format_test_gate_summary(
    metrics: TestGateMetrics | None = None,
    **kwargs: int,
) -> str:
    """分栏输出诊断与 JUnit；非零诊断不隐去，退出码 0 的 JUnit 不改写。"""
    record = evaluate_test_gate(metrics=metrics, **kwargs)
    diagnostics = record["diagnostics"]
    junit = record["junit"]
    return "\n".join(
        (
            f"测试门禁：{'PASS' if record['passed'] else 'FAIL'}",
            "  诊断（资源导入/进程退出）："
            f"native_exit={diagnostics['native_exit']} "
            f"entry_exit={diagnostics['entry_exit']} "
            f"diagnostics_failed={'true' if diagnostics['failed'] else 'false'}",
            "  JUnit："
            f"tests={junit['tests']} failures={junit['failures']} "
            f"errors={junit['errors']} skipped={junit['skipped']} "
            f"junit_failed={'true' if junit['failed'] else 'false'}",
        )
    )


def main(argv: Sequence[str] | None = None) -> int:
    import argparse

    parser = argparse.ArgumentParser(description="派发基线与证据交接的确定性校验。")
    parser.add_argument("--repo", default=".", help="Git 仓库路径。")
    parser.add_argument("--expected-ref", help="派发前要解析为完整 SHA 的目标 ref。")
    parser.add_argument("--expected-sha", help="期望的工作树 HEAD SHA。")
    parser.add_argument("--remote-ref", help="用于记录 local/remote 差异的远端 ref。")
    parser.add_argument("--review-output", help="主工作区持有的快照交接目录。")
    parser.add_argument("--review-base", help="最终候选基线的完整 SHA。")
    parser.add_argument("--review-head", help="最终候选的完整 SHA。")
    parser.add_argument("--attachment", action="append", default=[], help="附带可读取的 Issue 快照或验收文件，可重复。")
    args = parser.parse_args(argv)
    if args.expected_ref:
        print(resolve_expected_base(args.repo, args.expected_ref))
    if args.expected_sha:
        record = verify_worktree_base(
            args.repo, args.expected_sha, remote_ref=args.remote_ref
        )
        print(record)
    if args.review_output:
        if not args.review_base or not args.review_head:
            parser.error("--review-output 需要 --review-base 和 --review-head")
        print(write_review_bundle(args.repo, args.review_base, args.review_head, args.review_output, args.attachment))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
