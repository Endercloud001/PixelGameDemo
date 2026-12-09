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
import sys
import tempfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence

FULL_SHA_RE = re.compile(r"^[0-9a-f]{40}$")
JUNIT_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")

TEST_MANIFEST_SCHEMA_VERSION = 1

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


def write_review_bundle(repo, base_sha, head_sha, output, attachments=(), test_manifest=None) -> Path:
    """保存提交对象的快照和能实际读取的取证附件，输出目录应由主控持有。

    提供 ``test_manifest`` 时先严格校验它属于 ``head_sha``、工作树干净且全量通过，
    再把清单副本和校验摘要写入 ``review.json``；未提供时保持原有手工附件行为。
    """
    base = resolve_expected_base(repo, _require_full_sha(base_sha, "base_sha"))
    head = resolve_expected_base(repo, _require_full_sha(head_sha, "head_sha"))
    if not _is_ancestor(repo, base, head):
        raise EvidenceGuardError(f"评审 base {base} 不是候选 head {head} 的祖先")
    manifest_record = None
    manifest_bytes = None
    if test_manifest is not None:
        manifest_record = verify_test_manifest(
            repo, test_manifest, head, require_clean=True, require_full_scope=True
        )
        manifest_bytes = Path(manifest_record["manifest_path"]).read_bytes()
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
        if manifest_bytes is not None:
            (bundle / "test_manifest.json").write_bytes(manifest_bytes)
        record = {
            "base_sha": base,
            "head_sha": head,
            "diff": "changes.diff",
            "snapshot": "head.zip",
            "evidence_sha256": copied,
        }
        if manifest_record is not None:
            junit = manifest_record["junit"]
            diagnostics = manifest_record["diagnostics"]
            record["test_manifest"] = {
                "path": "test_manifest.json",
                "sha256": manifest_record["manifest_sha256"],
                "verified": {
                    "commit_sha": manifest_record["commit_sha"],
                    "tree_sha": manifest_record["tree_sha"],
                    "scope": manifest_record["scope"],
                    "worktree_clean": manifest_record["worktree_clean"],
                    "godot_version": manifest_record["godot_version"],
                    "junit_path": junit["path"],
                    "junit_sha256": junit["sha256"],
                    "junit_suites": junit["suites"],
                    "junit_tests": junit["tests"],
                    "junit_failures": junit["failures"],
                    "junit_errors": junit["errors"],
                    "junit_skipped": junit["skipped"],
                    "import_exit": diagnostics["import_exit"],
                    "test_exit": diagnostics["test_exit"],
                    "entry_exit": diagnostics["entry_exit"],
                    "gate_passed": manifest_record["gate"]["passed"],
                },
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

    import_exit: int = 0
    native_exit: int = 0
    entry_exit: int = 0
    junit_tests: int = 0
    junit_failures: int = 0
    junit_errors: int = 0
    junit_skipped: int = 0

    def __post_init__(self) -> None:
        for field in (
            "import_exit",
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
    diagnostics_failed = (
        counts.import_exit != 0 or counts.native_exit != 0 or counts.entry_exit != 0
    )
    junit_failed = counts.junit_failures > 0 or counts.junit_errors > 0
    return {
        "passed": not diagnostics_failed and not junit_failed,
        "diagnostics": {
            "import_exit": counts.import_exit,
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
            f"import_exit={diagnostics['import_exit']} "
            f"native_exit={diagnostics['native_exit']} "
            f"entry_exit={diagnostics['entry_exit']} "
            f"diagnostics_failed={'true' if diagnostics['failed'] else 'false'}",
            "  JUnit："
            f"tests={junit['tests']} failures={junit['failures']} "
            f"errors={junit['errors']} skipped={junit['skipped']} "
            f"junit_failed={'true' if junit['failed'] else 'false'}",
        )
    )


TEST_MANIFEST_FIELDS = (
    "schema_version",
    "commit_sha",
    "tree_sha",
    "worktree_clean",
    "scope",
    "godot_version",
    "junit_path",
    "junit_sha256",
    "junit_suites",
    "junit_tests",
    "junit_failures",
    "junit_errors",
    "junit_skipped",
    "import_exit",
    "test_exit",
    "entry_exit",
)


def _load_test_manifest(manifest_path: str | Path) -> tuple[Path, dict]:
    path = Path(manifest_path).resolve(strict=True)
    if not path.is_file():
        raise EvidenceGuardError(f"测试清单不是文件：{path}")
    try:
        record = json.loads(path.read_text(encoding="utf-8-sig"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise EvidenceGuardError(f"测试清单不是合法 JSON：{path}（{exc}）") from exc
    if not isinstance(record, dict):
        raise EvidenceGuardError(f"测试清单必须是 JSON 对象：{path}")
    return path, record


def _manifest_non_negative_int(manifest: dict, field: str) -> int:
    value = manifest[field]
    if not isinstance(value, int) or isinstance(value, bool) or value < 0:
        raise EvidenceGuardError(f"清单字段 {field} 必须是非负整数：{value!r}")
    return value


def _junit_counts(path: Path) -> dict[str, int]:
    """重新解析 JUnit 根计数；不信任清单里抄下来的数字。"""
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as exc:
        raise EvidenceGuardError(f"JUnit XML 无法解析：{path}（{exc}）") from exc
    tag = root.tag.rsplit("}", 1)[-1]
    if tag not in ("testsuites", "testsuite"):
        raise EvidenceGuardError(f"JUnit 根元素必须是 testsuites 或 testsuite：{root.tag}")
    counts: dict[str, int] = {}
    for field in ("tests", "failures", "errors", "skipped"):
        raw = root.get(field)
        if raw is None:
            counts[field] = 0
            continue
        try:
            value = int(raw)
        except (TypeError, ValueError) as exc:
            raise EvidenceGuardError(f"JUnit {field} 不是整数：{raw!r}") from exc
        if value < 0:
            raise EvidenceGuardError(f"JUnit {field} 不能为负：{value}")
        counts[field] = value
    if tag == "testsuite":
        counts["suites"] = 1
    else:
        counts["suites"] = sum(
            1 for child in root if child.tag.rsplit("}", 1)[-1] == "testsuite"
        )
    return counts


def verify_test_manifest(
    repo: str | Path,
    manifest_path: str | Path,
    expected_head_sha: str,
    require_clean: bool = True,
    require_full_scope: bool = True,
) -> dict:
    """校验 run_tests.ps1 的清单绑定候选提交，并复算 JUnit 哈希与计数。

    默认严格：清单必须属于 ``expected_head_sha``、工作树干净、范围为全量，
    且资源导入、测试进程与入口退出码均为 0、JUnit 有正用例且 0 失败/错误。
    ``require_clean=False`` / ``require_full_scope=False`` 只用于诊断，
    返回记录的 ``diagnostic_only`` 会标记它不得作为合并证据。
    """
    expected = _require_full_sha(expected_head_sha, "expected_head_sha")
    repo_path = Path(repo).resolve()
    path, manifest = _load_test_manifest(manifest_path)

    missing = [field for field in TEST_MANIFEST_FIELDS if field not in manifest]
    if missing:
        raise EvidenceGuardError(f"测试清单缺少字段：{', '.join(missing)}")
    if manifest["schema_version"] != TEST_MANIFEST_SCHEMA_VERSION:
        raise EvidenceGuardError(
            f"测试清单 schema_version 必须是 {TEST_MANIFEST_SCHEMA_VERSION}："
            f"{manifest['schema_version']!r}"
        )
    for field in ("commit_sha", "tree_sha"):
        value = manifest[field]
        if not isinstance(value, str) or not FULL_SHA_RE.match(value):
            raise EvidenceGuardError(f"清单字段 {field} 必须是完整 40 位 SHA：{value!r}")
    if not isinstance(manifest["worktree_clean"], bool):
        raise EvidenceGuardError(
            f"清单字段 worktree_clean 必须是布尔值：{manifest['worktree_clean']!r}"
        )
    scope = manifest["scope"]
    if not isinstance(scope, str) or not scope.strip():
        raise EvidenceGuardError(f"清单字段 scope 必须是非空字符串：{scope!r}")

    candidate = _git_text(
        repo_path,
        "rev-parse",
        "--verify",
        "--quiet",
        f"{expected}^{{commit}}",
        description=f"解析候选提交 {expected}",
    )
    if candidate != expected:
        raise EvidenceGuardError(f"候选提交解析结果 {candidate} 与预期 {expected} 不符")
    if manifest["commit_sha"] != expected:
        raise EvidenceGuardError(
            f"清单被测提交 {manifest['commit_sha']} 与候选 {expected} 不符"
        )
    expected_tree = _git_text(
        repo_path,
        "rev-parse",
        "--verify",
        "--quiet",
        f"{expected}^{{tree}}",
        description=f"解析候选树 {expected}",
    )
    if manifest["tree_sha"] != expected_tree:
        raise EvidenceGuardError(
            f"清单树 {manifest['tree_sha']} 与候选树 {expected_tree} 不符"
        )

    junit_rel = manifest["junit_path"]
    if not isinstance(junit_rel, str) or not junit_rel.strip():
        raise EvidenceGuardError("清单字段 junit_path 必须是工作树相对路径")
    junit_relative = Path(junit_rel)
    if junit_relative.is_absolute() or ".." in junit_relative.parts:
        raise EvidenceGuardError(f"清单 junit_path 必须是工作树内相对路径：{junit_rel!r}")
    junit_file = repo_path / junit_relative
    if not junit_file.is_file():
        raise EvidenceGuardError(f"清单 JUnit 不存在：{junit_rel}")
    actual_digest = hashlib.sha256(junit_file.read_bytes()).hexdigest()
    declared_digest = manifest["junit_sha256"]
    if not isinstance(declared_digest, str) or not JUNIT_SHA256_RE.match(declared_digest):
        raise EvidenceGuardError(
            f"清单字段 junit_sha256 必须是 64 位小写 hex：{declared_digest!r}"
        )
    if declared_digest != actual_digest:
        raise EvidenceGuardError(
            f"JUnit 哈希与清单不符：清单 {declared_digest}，实际 {actual_digest}"
        )
    counts = _junit_counts(junit_file)
    for field, key in (
        ("junit_suites", "suites"),
        ("junit_tests", "tests"),
        ("junit_failures", "failures"),
        ("junit_errors", "errors"),
        ("junit_skipped", "skipped"),
    ):
        declared = _manifest_non_negative_int(manifest, field)
        if declared != counts[key]:
            raise EvidenceGuardError(
                f"清单 {field}={declared} 与重新解析的 JUnit {counts[key]} 不符"
            )

    import_exit = _manifest_non_negative_int(manifest, "import_exit")
    test_exit = _manifest_non_negative_int(manifest, "test_exit")
    entry_exit = _manifest_non_negative_int(manifest, "entry_exit")
    metrics = TestGateMetrics(
        import_exit=import_exit,
        native_exit=test_exit,
        entry_exit=entry_exit,
        junit_tests=counts["tests"],
        junit_failures=counts["failures"],
        junit_errors=counts["errors"],
        junit_skipped=counts["skipped"],
    )
    gate = evaluate_test_gate(metrics)
    if counts["tests"] <= 0:
        raise EvidenceGuardError("清单 JUnit tests 必须大于 0")
    if not gate["passed"]:
        raise EvidenceGuardError("测试门禁未通过：\n" + format_test_gate_summary(metrics))
    if require_full_scope and scope != "full":
        raise EvidenceGuardError(f"清单 scope 不是全量（full）：{scope!r}")
    if require_clean and manifest["worktree_clean"] is not True:
        raise EvidenceGuardError("清单记录的工作树不干净，只能作开发诊断")

    diagnostic_only = manifest["worktree_clean"] is not True or scope != "full"
    return {
        "manifest_path": str(path),
        "manifest_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "schema_version": manifest["schema_version"],
        "commit_sha": manifest["commit_sha"],
        "tree_sha": manifest["tree_sha"],
        "expected_head_sha": expected,
        "worktree_clean": manifest["worktree_clean"],
        "scope": scope,
        "godot_version": manifest["godot_version"],
        "junit": {
            "path": junit_rel,
            "sha256": actual_digest,
            "suites": counts["suites"],
            "tests": counts["tests"],
            "failures": counts["failures"],
            "errors": counts["errors"],
            "skipped": counts["skipped"],
        },
        "diagnostics": {
            "import_exit": import_exit,
            "test_exit": test_exit,
            "entry_exit": entry_exit,
        },
        "gate": gate,
        "summary": format_test_gate_summary(metrics),
        "diagnostic_only": diagnostic_only,
        "admissible": not diagnostic_only,
        "passed": True,
    }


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
    parser.add_argument("--test-manifest", help="组包时要校验并内嵌的 run_tests.ps1 清单。")
    parser.add_argument("--verify-manifest", help="要校验的 run_tests.ps1 清单路径。")
    parser.add_argument("--expected-head", help="清单校验的候选 HEAD 完整 SHA。")
    parser.add_argument("--allow-dirty", action="store_true", help="诊断模式：允许脏工作树清单。")
    parser.add_argument("--allow-partial", action="store_true", help="诊断模式：允许局部套件清单。")
    args = parser.parse_args(argv)
    if args.test_manifest and not args.review_output:
        parser.error("--test-manifest 需要 --review-output")
    if args.expected_ref:
        print(resolve_expected_base(args.repo, args.expected_ref))
    if args.expected_sha:
        record = verify_worktree_base(
            args.repo, args.expected_sha, remote_ref=args.remote_ref
        )
        print(record)
    if args.verify_manifest:
        if not args.expected_head:
            parser.error("--verify-manifest 需要 --expected-head")
        try:
            record = verify_test_manifest(
                args.repo,
                args.verify_manifest,
                args.expected_head,
                require_clean=not args.allow_dirty,
                require_full_scope=not args.allow_partial,
            )
        except (EvidenceGuardError, ValueError) as exc:
            print(f"清单校验失败：{exc}", file=sys.stderr)
            return 1
        print(record["summary"])
        if record["diagnostic_only"]:
            print("诊断模式：清单含脏工作树或局部范围，不得作为合并证据。")
        print(json.dumps(record, ensure_ascii=False, indent=2))
    if args.review_output:
        if not args.review_base or not args.review_head:
            parser.error("--review-output 需要 --review-base 和 --review-head")
        print(
            write_review_bundle(
                args.repo,
                args.review_base,
                args.review_head,
                args.review_output,
                args.attachment,
                test_manifest=args.test_manifest,
            )
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
