"""evidence_guard.py 的离线夹具：临时 git 仓库与纯格式化测试。

运行：
    python -B -m unittest scripts/tools/test_evidence_guard.py -v
"""

from __future__ import annotations

import hashlib
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import evidence_guard as guard  # noqa: E402

_STRIPPED_ENV = {
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_COMMON_DIR",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_PREFIX",
}


def git_env() -> dict[str, str]:
    env = {key: value for key, value in os.environ.items() if key not in _STRIPPED_ENV}
    env["PYTHONUTF8"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    return env


def run(command: list[str], cwd: Path | None = None):
    return subprocess.run(
        command,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=git_env(),
    )


def git(root: Path, *args: str):
    result = run(["git", "-C", str(root), *args])
    if result.returncode != 0:
        raise AssertionError(f"git {' '.join(args)} 失败（{result.returncode}）：{result.stderr}")
    return result


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


class GitFixture(unittest.TestCase):
    """每个用例一个临时仓库，且模拟 origin/main 停在旧基线。"""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmp.name)
        git(self.repo, "init", "-q", "-b", "main")
        git(self.repo, "config", "user.name", "Evidence Guard Test")
        git(self.repo, "config", "user.email", "evidence-guard@example.com")
        git(self.repo, "config", "commit.gpgsign", "false")
        git(self.repo, "config", "core.autocrlf", "false")
        write(self.repo / "README.md", "base\n")
        self.commit("base")
        self.base_sha = self.rev("HEAD")
        git(self.repo, "update-ref", "refs/remotes/origin/main", self.base_sha)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def commit(self, message: str = "commit") -> None:
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", message)

    def rev(self, ref: str) -> str:
        return git(self.repo, "rev-parse", ref).stdout.strip()


class BaseResolutionTests(GitFixture):
    def test_resolves_branch_and_remote_to_full_sha(self):
        git(self.repo, "checkout", "-q", "-b", "feature")
        write(self.repo / "feature.txt", "feature\n")
        self.commit("feature")
        feature_sha = self.rev("HEAD")
        self.assertRegex(feature_sha, r"^[0-9a-f]{40}$")
        self.assertEqual(guard.resolve_expected_base(self.repo, "feature"), feature_sha)
        self.assertEqual(guard.resolve_expected_base(self.repo, "main"), self.base_sha)
        self.assertEqual(guard.resolve_expected_base(self.repo, "origin/main"), self.base_sha)

    def test_local_main_ahead_of_origin_main_is_recorded(self):
        write(self.repo / "local.txt", "local\n")
        self.commit("local ahead")
        local_sha = self.rev("main")
        self.assertNotEqual(local_sha, self.base_sha)
        record = guard.verify_worktree_base(self.repo, local_sha, remote_ref="origin/main")
        self.assertTrue(record["matches"])
        self.assertEqual(record["head_sha"], local_sha)
        self.assertEqual(record["remote_sha"], self.base_sha)
        self.assertTrue(record["diverged"])
        self.assertEqual(record["ahead"], 1)
        self.assertEqual(record["behind"], 0)
        # 显式按预期 ref 选择起点，而不是只写分支名。
        self.assertEqual(guard.resolve_expected_base(self.repo, "origin/main"), self.base_sha)

    def test_mismatched_head_is_rejected(self):
        write(self.repo / "local.txt", "local\n")
        self.commit("local ahead")
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_worktree_base(self.repo, self.base_sha)

    def test_invalid_arguments_are_rejected(self):
        with self.assertRaises(ValueError):
            guard.verify_worktree_base(self.repo, self.base_sha[:12])
        with self.assertRaises(ValueError):
            guard.resolve_expected_base(self.repo, "  ")
        with self.assertRaises(guard.EvidenceGuardError):
            guard.resolve_expected_base(self.repo, "does-not-exist")


class PrototypePointerTests(GitFixture):
    DOC = "docs/prototypes/d5_bow_findings.md"
    CONTENT = "# D5 弓原型\n\n真机试玩未完成。\n"

    def _prototype(self) -> str:
        git(self.repo, "checkout", "-q", "-b", "prototype/d5-bow")
        write(self.repo / self.DOC, self.CONTENT)
        self.commit("prototype d5 bow")
        prototype_sha = self.rev("HEAD")
        git(self.repo, "checkout", "-q", "main")
        return prototype_sha

    def test_reads_doc_from_branch_and_marks_not_merged(self):
        prototype_sha = self._prototype()
        result = guard.check_prototype_pointer(self.repo, "prototype/d5-bow", self.DOC)
        self.assertEqual(result["branch_sha"], prototype_sha)
        self.assertEqual(result["doc_path"], self.DOC)
        self.assertEqual(result["doc_bytes"], len(self.CONTENT.encode("utf-8")))
        self.assertEqual(
            result["doc_sha256"], hashlib.sha256(self.CONTENT.encode("utf-8")).hexdigest()
        )
        self.assertFalse(result["merged_into_mainline"])
        self.assertEqual(result["status"], "prototype_not_merged")

    def test_reads_doc_from_remote_pointer(self):
        prototype_sha = self._prototype()
        git(self.repo, "update-ref", "refs/remotes/origin/prototype/d5-bow", prototype_sha)
        result = guard.check_prototype_pointer(self.repo, "origin/prototype/d5-bow", self.DOC)
        self.assertEqual(result["branch_sha"], prototype_sha)
        self.assertEqual(result["pointer"], f"origin/prototype/d5-bow:{self.DOC}")
        self.assertFalse(result["merged_into_mainline"])

    def test_merge_into_main_flips_status(self):
        self._prototype()
        git(
            self.repo,
            "merge",
            "-q",
            "--no-ff",
            "-m",
            "merge prototype",
            "prototype/d5-bow",
        )
        result = guard.check_prototype_pointer(self.repo, "prototype/d5-bow", self.DOC)
        self.assertTrue(result["merged_into_mainline"])
        self.assertEqual(result["status"], "merged")

    def test_missing_doc_is_rejected(self):
        self._prototype()
        with self.assertRaises(guard.EvidenceGuardError):
            guard.check_prototype_pointer(
                self.repo, "prototype/d5-bow", "docs/prototypes/missing.md"
            )


class TestGateSummaryTests(unittest.TestCase):
    def test_clean_run_passes(self):
        summary = guard.format_test_gate_summary(
            native_exit=0, entry_exit=0, junit_tests=460, junit_failures=0
        )
        self.assertIn("测试门禁：PASS", summary)
        self.assertIn("native_exit=0", summary)
        self.assertIn("failures=0", summary)
        self.assertNotIn("FAIL", summary)

    def test_native_exit_failure_keeps_junit_zero(self):
        summary = guard.format_test_gate_summary(
            native_exit=1, entry_exit=0, junit_tests=460, junit_failures=0
        )
        self.assertIn("测试门禁：FAIL", summary)
        self.assertIn("native_exit=1", summary)
        self.assertIn("failures=0", summary)
        self.assertIn("junit_failed=false", summary)
        self.assertIn("diagnostics_failed=true", summary)

    def test_junit_failures_are_recorded_without_hiding_zero_exits(self):
        summary = guard.format_test_gate_summary(
            native_exit=0, entry_exit=0, junit_tests=460, junit_failures=2
        )
        self.assertIn("测试门禁：FAIL", summary)
        self.assertIn("native_exit=0", summary)
        self.assertIn("failures=2", summary)
        self.assertIn("junit_failed=true", summary)
        self.assertIn("diagnostics_failed=false", summary)

    def test_entry_exit_failure_is_a_diagnostic(self):
        summary = guard.format_test_gate_summary(native_exit=0, entry_exit=1)
        self.assertIn("测试门禁：FAIL", summary)
        self.assertIn("entry_exit=1", summary)

    def test_negative_counts_are_rejected(self):
        with self.assertRaises(ValueError):
            guard.evaluate_test_gate(native_exit=-1)
        with self.assertRaises(ValueError):
            guard.evaluate_test_gate(junit_failures=-1)


if __name__ == "__main__":
    unittest.main()
