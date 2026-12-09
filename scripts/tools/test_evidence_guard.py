"""evidence_guard.py 的离线夹具：临时 git 仓库与纯格式化测试。

运行：
    python -B -m unittest scripts/tools/test_evidence_guard.py -v
"""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import evidence_guard as guard  # noqa: E402


def run(command: list[str], cwd: Path | None = None):
    return subprocess.run(
        command,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=guard.git_env(),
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


class ReviewBundleTests(GitFixture):
    def test_snapshot_uses_committed_head_and_copies_readable_evidence(self):
        write(self.repo / "README.md", "candidate\n")
        self.commit("candidate")
        head = self.rev("HEAD")
        write(self.repo / "README.md", "private worktree changes\n")
        attachment = self.repo / "worker" / "issue.json"
        write(attachment, '{"number": 59}\n')
        transfer = self.repo / "reports" / "review"
        guard.write_review_bundle(self.repo, self.base_sha, head, transfer, [attachment])
        expected = hashlib.sha256(attachment.read_bytes()).hexdigest()
        attachment.unlink()
        record = json.loads((transfer / "review.json").read_text(encoding="utf-8"))
        self.assertEqual((self.base_sha, head), (record["base_sha"], record["head_sha"]))
        self.assertEqual({"evidence/issue.json": expected}, record["evidence_sha256"])
        self.assertEqual(expected, hashlib.sha256((transfer / "evidence/issue.json").read_bytes()).hexdigest())
        self.assertIn(b"+candidate", (transfer / "changes.diff").read_bytes())
        with zipfile.ZipFile(transfer / "head.zip") as snapshot:
            self.assertEqual(b"candidate\n", snapshot.read("README.md"))

    def test_missing_attachment_does_not_publish_partial_snapshot(self):
        output = self.repo / "reports" / "incomplete"
        with self.assertRaises(FileNotFoundError):
            guard.write_review_bundle(self.repo, self.base_sha, self.base_sha, output, [self.repo / "missing"])
        self.assertFalse(output.exists())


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


class DispatchRecoveryTests(unittest.TestCase):
    def test_classifies_all_four_dispatch_failure_categories(self):
        self.assertEqual(
            guard.classify_dispatch_error(2, "unknown model option")["category"],
            "parameter_error",
        )
        self.assertEqual(
            guard.classify_dispatch_error(1, "Error: Insufficient Balance")["category"],
            "insufficient_balance",
        )
        self.assertEqual(
            guard.classify_dispatch_error(1, '{"code":"selector_not_found"}')["category"],
            "selector_not_found",
        )
        self.assertEqual(
            guard.classify_dispatch_error(127, "无法启动 Orca")["category"],
            "transport_failure",
        )
        self.assertEqual(
            guard.classify_dispatch_error(1, "runtime_unavailable")["category"],
            "transport_failure",
        )

    def test_validates_dispatch_record_fields_and_full_shas(self):
        valid = {
            "task_id": "task_1",
            "dispatch_id": "ctx_1",
            "workspace": "identity:wt2:local:123",
            "model": "gpt-6.2-sol",
            "effort": "medium",
            "base_sha": "a" * 40,
            "head_sha": "b" * 40,
            "dirty_files": [],
            "evidence_path": "reports/run-1/summary.txt",
        }
        self.assertEqual(guard.validate_dispatch_record(valid), [])
        bad = dict(valid)
        bad["base_sha"] = "short"
        bad.pop("workspace")
        errors = guard.validate_dispatch_record(bad)
        self.assertTrue(any("workspace" in err for err in errors))
        self.assertTrue(any("base_sha" in err for err in errors))


def junit_xml(tests: int = 2, failures: int = 0, errors: int = 0, skipped: int = 0) -> str:
    """构造与 gdUnit4 相同根元素形状的最小 JUnit；计数取自根属性。"""
    return (
        '<?xml version="1.0" encoding="UTF-8" ?>\n'
        f'<testsuites name="report_1" tests="{tests}" failures="{failures}" '
        f'errors="{errors}" skipped="{skipped}">\n'
        f'\t<testsuite name="test_fixture" tests="{tests}" failures="{failures}" '
        f'errors="{errors}" skipped="{skipped}">\n'
        '\t\t<testcase name="case_one"/>\n'
        "\t</testsuite>\n"
        "</testsuites>\n"
    )


class ManifestFixture(GitFixture):
    """构造 run_tests.ps1 会写出的清单；默认是干净、全量、全通过候选。"""

    JUNIT_REL = "reports/test-fixture/report_1/results.xml"

    def candidate(self, message: str = "candidate") -> str:
        write(self.repo / "candidate.txt", "candidate\n")
        self.commit(message)
        return self.rev("HEAD")

    def tree_of(self, ref: str = "HEAD") -> str:
        return self.rev(f"{ref}^{{tree}}")

    def make_manifest(
        self,
        head: str,
        *,
        commit_sha: str | None = None,
        tree_sha: str | None = None,
        worktree_clean: bool = True,
        scope: str = "full",
        junit_text: str | None = None,
        junit_sha256: str | None = None,
        junit_exists: bool = True,
        tests: int = 2,
        failures: int = 0,
        errors: int = 0,
        skipped: int = 0,
        import_exit: int = 0,
        test_exit: int = 0,
        entry_exit: int = 0,
        extra: dict | None = None,
        drop: str | None = None,
        name: str = "test_manifest.json",
    ) -> Path:
        junit_path = self.repo / self.JUNIT_REL
        if junit_text is None and junit_exists:
            junit_text = junit_xml(
                tests=tests, failures=failures, errors=errors, skipped=skipped
            )
        if junit_text is not None:
            write(junit_path, junit_text)
        if junit_sha256 is None and junit_path.is_file():
            junit_sha256 = hashlib.sha256(junit_path.read_bytes()).hexdigest()
        manifest = {
            "schema_version": 1,
            "commit_sha": commit_sha if commit_sha is not None else head,
            "tree_sha": tree_sha if tree_sha is not None else self.tree_of(head),
            "worktree_clean": worktree_clean,
            "scope": scope,
            "godot_version": "4.3.stable.official.77dcf97d8",
            "junit_path": self.JUNIT_REL if junit_exists else None,
            "junit_sha256": junit_sha256,
            "junit_suites": 1,
            "junit_tests": tests,
            "junit_failures": failures,
            "junit_errors": errors,
            "junit_skipped": skipped,
            "import_exit": import_exit,
            "test_exit": test_exit,
            "entry_exit": entry_exit,
        }
        if extra:
            manifest.update(extra)
        if drop:
            manifest.pop(drop)
        path = self.repo / "input" / name
        write(path, json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
        return path


class TestManifestVerificationTests(ManifestFixture):
    def test_clean_full_candidate_passes_and_reports_counts(self):
        head = self.candidate()
        manifest = self.make_manifest(head)
        record = guard.verify_test_manifest(self.repo, manifest, head)
        self.assertTrue(record["passed"])
        self.assertTrue(record["gate"]["passed"])
        self.assertFalse(record["diagnostic_only"])
        self.assertEqual(record["commit_sha"], head)
        self.assertEqual(record["tree_sha"], self.tree_of(head))
        self.assertEqual(record["scope"], "full")
        self.assertEqual(record["junit"]["tests"], 2)
        self.assertEqual(record["junit"]["failures"], 0)
        self.assertIn("测试门禁：PASS", record["summary"])

    def test_old_manifest_commit_is_rejected(self):
        self.candidate()
        stale = self.make_manifest(
            self.base_sha,
            commit_sha=self.base_sha,
            tree_sha=self.tree_of(self.base_sha),
        )
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, stale, self.rev("HEAD"))

    def test_tree_sha_mismatch_is_rejected(self):
        head = self.candidate()
        manifest = self.make_manifest(head, tree_sha=self.tree_of(self.base_sha))
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)

    def test_replaced_junit_is_rejected_by_hash(self):
        head = self.candidate()
        manifest = self.make_manifest(head)
        # 同计数替换附件：哈希必须能发现它不再是被测 JUnit。
        write(self.repo / self.JUNIT_REL, junit_xml(tests=2) + "<!-- replaced -->\n")
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)

    def test_junit_count_mismatch_is_rejected(self):
        head = self.candidate()
        manifest = self.make_manifest(head, junit_text=junit_xml(tests=3), tests=2)
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)

    def test_missing_junit_is_rejected(self):
        head = self.candidate()
        manifest = self.make_manifest(head, junit_exists=False)
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)

    def test_nonzero_exit_codes_are_rejected(self):
        head = self.candidate()
        for field, value in (
            ("import_exit", 42),
            ("test_exit", 100),
            ("entry_exit", 1),
        ):
            with self.subTest(field=field):
                manifest = self.make_manifest(head, **{field: value})
                with self.assertRaises(guard.EvidenceGuardError):
                    guard.verify_test_manifest(self.repo, manifest, head)

    def test_failed_junit_and_empty_junit_are_rejected(self):
        head = self.candidate()
        failed = self.make_manifest(
            head, junit_text=junit_xml(tests=2, failures=1), failures=1
        )
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, failed, head)
        empty = self.make_manifest(
            head, junit_text=junit_xml(tests=0), tests=0
        )
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, empty, head)

    def test_partial_scope_is_rejected_unless_allowed_for_diagnostics(self):
        head = self.candidate()
        manifest = self.make_manifest(head, scope="res://tests/test_weapon_combat.gd")
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)
        record = guard.verify_test_manifest(
            self.repo, manifest, head, require_full_scope=False
        )
        self.assertTrue(record["diagnostic_only"])
        self.assertFalse(record["admissible"])

    def test_dirty_worktree_is_rejected_unless_allowed_for_diagnostics(self):
        head = self.candidate()
        manifest = self.make_manifest(head, worktree_clean=False)
        with self.assertRaises(guard.EvidenceGuardError):
            guard.verify_test_manifest(self.repo, manifest, head)
        record = guard.verify_test_manifest(
            self.repo, manifest, head, require_clean=False
        )
        self.assertTrue(record["diagnostic_only"])

    def test_malformed_manifest_is_rejected(self):
        head = self.candidate()
        with self.subTest("missing field"):
            missing = self.make_manifest(head, drop="tree_sha")
            with self.assertRaises(guard.EvidenceGuardError):
                guard.verify_test_manifest(self.repo, missing, head)
        with self.subTest("schema version"):
            wrong_schema = self.make_manifest(head, extra={"schema_version": 2})
            with self.assertRaises(guard.EvidenceGuardError):
                guard.verify_test_manifest(self.repo, wrong_schema, head)
        with self.subTest("short sha"):
            short = self.make_manifest(head, commit_sha=head[:12])
            with self.assertRaises(guard.EvidenceGuardError):
                guard.verify_test_manifest(self.repo, short, head)
        with self.subTest("file missing"):
            with self.assertRaises(FileNotFoundError):
                guard.verify_test_manifest(
                    self.repo, self.repo / "input" / "absent.json", head
                )

    def test_cli_exit_codes_cover_pass_and_rejection(self):
        head = self.candidate()
        passing = self.make_manifest(head, name="passing.json")
        partial = self.make_manifest(
            head, scope="res://tests/test_weapon_combat.gd", name="partial.json"
        )
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(
                guard.main(
                    ["--repo", str(self.repo), "--verify-manifest", str(passing), "--expected-head", head]
                ),
                0,
            )
            self.assertEqual(
                guard.main(
                    ["--repo", str(self.repo), "--verify-manifest", str(partial), "--expected-head", head]
                ),
                1,
            )
            self.assertEqual(
                guard.main(
                    [
                        "--repo",
                        str(self.repo),
                        "--verify-manifest",
                        str(partial),
                        "--expected-head",
                        head,
                        "--allow-partial",
                    ]
                ),
                0,
            )


class ReviewBundleManifestTests(ManifestFixture):
    def test_bundle_embeds_verified_manifest_and_checksum(self):
        head = self.candidate()
        manifest = self.make_manifest(head)
        expected = hashlib.sha256(manifest.read_bytes()).hexdigest()
        transfer = self.repo / "reports" / "review"
        guard.write_review_bundle(
            self.repo, self.base_sha, head, transfer, test_manifest=manifest
        )
        record = json.loads((transfer / "review.json").read_text(encoding="utf-8"))
        self.assertEqual(record["head_sha"], head)
        self.assertEqual("test_manifest.json", record["test_manifest"]["path"])
        self.assertEqual(expected, record["test_manifest"]["sha256"])
        verified = record["test_manifest"]["verified"]
        self.assertEqual(head, verified["commit_sha"])
        self.assertEqual(self.tree_of(head), verified["tree_sha"])
        self.assertEqual("full", verified["scope"])
        self.assertTrue(verified["worktree_clean"])
        self.assertTrue(verified["gate_passed"])
        self.assertEqual(
            expected, hashlib.sha256((transfer / "test_manifest.json").read_bytes()).hexdigest()
        )

    def test_bundle_rejects_manifest_for_other_candidate(self):
        head = self.candidate()
        stale = self.make_manifest(
            self.base_sha,
            commit_sha=self.base_sha,
            tree_sha=self.tree_of(self.base_sha),
        )
        output = self.repo / "reports" / "stale"
        with self.assertRaises(guard.EvidenceGuardError):
            guard.write_review_bundle(
                self.repo, self.base_sha, head, output, test_manifest=stale
            )
        self.assertFalse(output.exists())

    def test_bundle_without_manifest_keeps_manual_attachment_behavior(self):
        head = self.candidate()
        attachment = self.repo / "worker" / "issue.json"
        write(attachment, '{"number": 59}\n')
        transfer = self.repo / "reports" / "manual"
        guard.write_review_bundle(self.repo, self.base_sha, head, transfer, [attachment])
        record = json.loads((transfer / "review.json").read_text(encoding="utf-8"))
        self.assertNotIn("test_manifest", record)
        self.assertIn("evidence/issue.json", record["evidence_sha256"])


if __name__ == "__main__":
    unittest.main()
