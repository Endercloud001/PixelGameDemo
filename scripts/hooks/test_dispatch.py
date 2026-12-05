import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import dispatch_worker


ROOT = Path(__file__).resolve().parents[2]
HOOK_PATH = ROOT / "scripts" / "hooks" / "require_agent_params.py"
DISPATCH_ARGS = [
    "dispatch_worker.py", "--agent", "codex",
    "--model", "gpt-6.2-sol", "--effort", "medium",
]


class ClaudeHookTests(unittest.TestCase):
    def test_project_configuration_runs_hook_from_another_directory(self):
        settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
        hooks = settings["hooks"]["PreToolUse"]
        entry = next(entry for entry in hooks if "Agent" in entry["matcher"].split("|"))
        self.assertIn("Task", entry["matcher"].split("|"))
        hook = entry["hooks"][0]
        self.assertEqual(hook["command"], "python")
        self.assertEqual(hook["onFailure"], "block")
        self.assertEqual(hook["args"], ["${CLAUDE_PROJECT_DIR}/scripts/hooks/require_agent_params.py"])
        command = [
            sys.executable,
            *(arg.replace("${CLAUDE_PROJECT_DIR}", str(ROOT)) for arg in hook["args"]),
        ]
        for payload, exit_code in (
            (b'{"tool_name":"Agent","tool_input":{"model":"sonnet","effort":"medium"}}', 0),
            (b'{"tool_name":"Task","tool_input":{"model":"sonnet"}}', 2),
            (b'{"tool_name":"Agent","tool_input":{"model":" ","effort":42}}', 2),
            (b'{"tool_name":"Agent","tool_input":{"subagent_type":"Explore"}}', 0),
            (b'{"tool_name":"Agent","tool_input":[]}', 2),
            (b'{"tool_name":"Read"}', 0),
            (b'null', 2),
            (b'\xff', 2),
        ):
            with self.subTest(payload=payload):
                result = subprocess.run(command, cwd=ROOT.parent, input=payload, capture_output=True)
                self.assertEqual(result.returncode, exit_code, result.stderr.decode("utf-8"))
                if exit_code:
                    self.assertIn("派发被拦截", result.stderr.decode("utf-8"))


class OrcaDispatchTests(unittest.TestCase):
    def test_valid_dispatch_preserves_arguments_and_original_exit_code(self):
        worker_args = ["--spec-file", "含 空格.md", "--worktree", "current", "--json"]
        with (
            patch.object(sys, "argv", [*DISPATCH_ARGS, "--", *worker_args]),
            patch.dict("os.environ", {"ORCA_CLI_COMMAND": "test-orca"}),
            patch("dispatch_worker.subprocess.run") as run,
        ):
            run.return_value.returncode = 17
            self.assertEqual(dispatch_worker.main(), 17)
            run.assert_called_once_with(
                ["test-orca", "orchestration", "worker-start", *DISPATCH_ARGS[1:], *worker_args],
                check=False,
            )

    def test_invalid_dispatch_never_launches_orca(self):
        worker_args = ["--", "--task", "task_example"]
        cases = (
            [*DISPATCH_ARGS[:-2], *worker_args],
            [*DISPATCH_ARGS[:-1], " ", *worker_args],
            [*DISPATCH_ARGS, "--task", "task_example"],
            [*DISPATCH_ARGS, *worker_args, "--model=implicit"],
            [*DISPATCH_ARGS, *worker_args, "--terminal", "terminal_example"],
        )
        for argv in cases:
            with (
                self.subTest(argv=argv),
                patch.object(sys, "argv", argv),
                patch("dispatch_worker.subprocess.run") as run,
                patch("sys.stderr"),
                self.assertRaises(SystemExit) as failure,
            ):
                dispatch_worker.main()
            self.assertEqual(failure.exception.code, 2)
            run.assert_not_called()

    def test_unavailable_orca_has_distinct_exit_code(self):
        with (
            patch.object(sys, "argv", [*DISPATCH_ARGS, "--", "--task", "task_example"]),
            patch("dispatch_worker.subprocess.run", side_effect=FileNotFoundError),
            patch("sys.stderr"),
        ):
            self.assertEqual(dispatch_worker.main(), 127)


if __name__ == "__main__":
    unittest.main()
