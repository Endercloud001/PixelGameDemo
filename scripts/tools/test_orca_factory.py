import argparse
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import orca_candidate
import orca_factory
import orca_signoff


class CandidateTests(unittest.TestCase):
    def test_same_run_retry_keeps_failure_and_uses_latest_job(self):
        head = "a" * 40
        pr = {"head": {"sha": head, "ref": "wave"}, "number": 169}
        url = "https://github.com/Endercloud001/PixelGameDemo/actions/runs/9/job/12"
        check = {"details_url": url}
        run = {
            "event": "pull_request", "head_sha": head, "head_branch": "wave",
            "pull_requests": [{"number": 169}], "path": ".github/workflows/ci.yml",
        }
        job = {"head_sha": head, "name": "Windows export gameplay smoke",
               "status": "completed", "html_url": url}
        responses = {
            f"commits/{head}/check-runs?filter=all&per_page=100": [check, check],
            "actions/runs/9": run,
            "actions/runs/9/jobs?filter=all&per_page=100": [
                {**job, "run_attempt": 2, "id": 12, "conclusion": "success"},
                {**job, "run_attempt": 1, "id": 11, "conclusion": "failure"},
            ],
        }
        history, current = orca_candidate.ci_history(pr, lambda path, *_: responses[path])
        self.assertEqual([(j["attempt"], j["conclusion"]) for j in history],
                         [(1, "failure"), (2, "success")])
        self.assertEqual(current, [history[1]])

    def test_body_sha_and_evidence_sha_are_checked_independently(self):
        head = "a" * 40
        old = "b" * 40
        self.assertEqual(orca_candidate.body_evidence(f"候选 `{old}`", head),
                         {"status": "stale", "heads": [old]})
        with self.assertRaisesRegex(ValueError, old):
            orca_candidate.verify_evidence({"head": old, "tree": old}, head, head)


class DispatchTests(unittest.TestCase):
    @patch.object(orca_factory, "workers_for")
    @patch.object(orca_factory, "tasks_for")
    def test_restarted_coordinator_reuses_existing_dispatch(self, tasks, workers):
        tasks.return_value = [{"id": "task_demo", "task_title": "[S7W1/issue-155] 任务", "status": "dispatched"}]
        workers.return_value = [{"taskId": "task_demo", "dispatchId": "ctx_demo"}]
        args = argparse.Namespace(run="run_demo", issue=155, retry_of=None, retry_request=None)
        with tempfile.TemporaryDirectory() as directory, patch.object(orca_factory, "STATE", Path(directory)):
            run_dir = orca_factory.run_path(args.run)
            run_dir.mkdir()
            (run_dir / "plan.json").write_text(json.dumps({"base": "b" * 40}), encoding="utf-8")
            with patch.object(orca_factory.subprocess, "run") as launch:
                result = orca_factory.dispatch(args)
                launch.assert_not_called()
        self.assertEqual(result["dispatch_exists"], "ctx_demo")


class SignoffTests(unittest.TestCase):
    def test_old_apk_cannot_reuse_owner_approval(self):
        head = "a" * 40
        apk = "b" * 64
        packet = {"head": head, "apk_sha256": apk}
        decision = {"head": head, "apk_sha256": "c" * 64, "decision": "approved"}
        with self.assertRaisesRegex(ValueError, "APK"):
            orca_signoff.validate_decision(decision, packet)
        decision["apk_sha256"] = apk
        decision["owner_reference"] = "Orca 用户答复"
        decision["feedback"] = dict.fromkeys(orca_signoff.ITEMS, "通过")
        orca_signoff.validate_decision(decision, packet)

    def test_missing_signature_blocks_downstream(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(orca_factory, "STATE", Path(directory)):
            with self.assertRaisesRegex(ValueError, "尚未取得用户签收"):
                orca_signoff.downstream("run_demo", "a" * 40)


if __name__ == "__main__":
    unittest.main()
