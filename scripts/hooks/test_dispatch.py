import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

import dispatch_worker


ROOT = Path(__file__).resolve().parents[2]
HOOK_PATH = ROOT / "scripts" / "hooks" / "require_agent_params.py"
DISPATCH = ROOT / "scripts" / "hooks" / "dispatch_worker.py"
DISPATCH_ARGS = [
    "dispatch_worker.py", "--agent", "codex",
    "--model", "gpt-6.2-sol", "--effort", "medium",
]
AGENT_ARGS = ["--agent", "codex", "--model", "gpt-6.2-sol", "--effort", "medium"]

# 充当 Orca 的 Python 桩：把收到的 argv 与 --spec-file 正文原样写盘。
STUB_SOURCE = """\
import json
import os
import sys
from pathlib import Path

payload = {"argv": sys.argv, "spec_file_content": None}
for index, argument in enumerate(sys.argv):
    if argument == "--spec-file" and index + 1 < len(sys.argv):
        payload["spec_file_content"] = Path(sys.argv[index + 1]).read_text(
            encoding="utf-8"
        )
Path(os.environ["ORCA_STUB_OUT"]).write_text(
    json.dumps(payload, ensure_ascii=False), encoding="utf-8"
)
raise SystemExit(int(os.environ.get("ORCA_STUB_EXIT", "0")))
"""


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


class DispatchSubprocessTests(unittest.TestCase):
    """真实子进程夹具：桩脚本充当 Orca，逐字校验 argv 与退出码契约。

    桩脚本名为 ``orchestration`` 且无扩展名，``ORCA_CLI_COMMAND`` 指向
    ``sys.executable``：Windows 无法直接执行 ``.py``，这样既真实启动子进程，
    又不经批处理或 shell 二次解析引号。
    """

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name).resolve()
        self.parent = self.tmp
        # pre-commit 会传入真实仓库的 GIT_INDEX_FILE，临时仓库必须隔离。
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env["GIT_CONFIG_GLOBAL"] = os.devnull
        self.env["GIT_CONFIG_NOSYSTEM"] = "1"
        self.env["GIT_CEILING_DIRECTORIES"] = str(self.tmp.parent)
        self.stub = self.tmp / "orchestration"
        self.stub.write_text(STUB_SOURCE, encoding="utf-8", newline="\n")
        self.out = self.tmp / "args.json"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def dispatch(self, *argv: str, exit_code: int = 0, orca: str | None = None):
        env = {
            **self.env,
            "ORCA_CLI_COMMAND": sys.executable if orca is None else orca,
            "ORCA_STUB_OUT": str(self.out),
            "ORCA_STUB_EXIT": str(exit_code),
            "PYTHONUTF8": "1",
            "PYTHONIOENCODING": "utf-8",
        }
        return subprocess.run(
            [sys.executable, "-B", str(DISPATCH), *argv],
            cwd=self.parent,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )

    def payload(self) -> dict:
        return json.loads(self.out.read_text(encoding="utf-8"))

    def git(self, *args):
        return subprocess.check_output(
            ["git", *args], cwd=self.parent,
            env=self.env,
        ).decode("utf-8").strip()

    def init_parent(self):
        self.git("init", "-q")
        self.stub.write_text(
            'import subprocess, sys\n'
            'if "--worktree=new-child" in sys.argv:\n'
            '    subprocess.run(["git", "worktree", "add", "-q", "--detach", "child"], check=True)\n'
            + STUB_SOURCE, encoding="utf-8",
        )
        self.git("add", "orchestration")
        self.git("-c", "user.name=test", "-c", "user.email=test@example.org",
                 "commit", "-qm", "baseline")

    def test_unknown_parent_index_fails_closed(self):
        result = self.dispatch(*AGENT_ARGS, "--", "--worktree=new-child")
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn("无法确认父工作树索引", result.stderr)
        self.assertFalse(self.out.exists())

    def test_locked_parent_stops_before_orca(self):
        self.init_parent()
        lock = self.parent / ".git" / "index.lock"
        lock.write_bytes(b"busy")
        result = self.dispatch(*AGENT_ARGS, "--", "--worktree", "new-child")
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn(str(lock), result.stderr)
        self.assertFalse(self.out.exists())
        self.assertEqual(b"busy", lock.read_bytes())

    def test_linked_parent_recovers_then_retry_reuses_child(self):
        self.init_parent()
        self.git("worktree", "add", "-q", "--detach", "linked parent")
        self.parent /= "linked parent"
        index = Path(self.git("rev-parse", "--absolute-git-dir")) / "index"
        lock = index.with_name("index.lock")
        head = self.git("rev-parse", "HEAD")
        original = index.read_bytes()
        trees = self.git("worktree", "list", "--porcelain")
        with subprocess.Popen(
            ["git", "update-index", "--stdin"], cwd=self.parent, stdin=subprocess.PIPE,
            env=self.env,
        ) as sync:
            deadline = time.monotonic() + 5
            while not lock.exists() and time.monotonic() < deadline and sync.poll() is None:
                time.sleep(0.01)
            self.assertTrue(lock.exists())
            result = self.dispatch(*AGENT_ARGS, "--", "--worktree=new-child")
            self.assertEqual(2, result.returncode, result.stderr)
            self.assertIn(str(lock), result.stderr)
            self.assertTrue(lock.exists())
            self.assertFalse(self.out.exists())
            self.assertEqual(trees, self.git("worktree", "list", "--porcelain"))
            self.assertEqual(original, index.read_bytes())
            sync.communicate(timeout=5)
            self.assertEqual(0, sync.returncode)
        result = self.dispatch(*AGENT_ARGS, "--", "--worktree=new-child")
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual("--worktree=new-child", self.payload()["argv"][-1])
        after = self.git("worktree", "list", "--porcelain")
        self.assertEqual(3, len(after.split("\n\n")))
        retry = self.dispatch(*AGENT_ARGS, "--", "--task", "task_example", "--retry-of=ctx_original")
        self.assertEqual(0, retry.returncode, retry.stderr)
        self.assertEqual("--retry-of=ctx_original", self.payload()["argv"][-1])
        self.assertEqual(head, self.git("rev-parse", "HEAD"))
        self.assertEqual(original, index.read_bytes())
        self.assertEqual(after, self.git("worktree", "list", "--porcelain"))

    def test_argv_round_trip_keeps_chinese_spaces_json_and_quotes(self) -> None:
        spec_text = '包含 "双引号" 与 {"k": "值"} 的正文\n第二行'
        spec_file = self.tmp / "规格 含 空格.json"
        spec_file.write_text(spec_text, encoding="utf-8", newline="\n")
        worker_args = [
            "--spec", spec_text,
            "--spec-file", str(spec_file),
            "--worktree", "current",
            "--task", "task_中文 任务",
            "--json",
        ]

        result = self.dispatch(*AGENT_ARGS, "--", *worker_args)

        self.assertEqual(0, result.returncode, result.stderr)
        payload = self.payload()
        self.assertEqual(
            ["orchestration", "worker-start", *AGENT_ARGS, *worker_args],
            payload["argv"],
        )
        self.assertEqual(spec_text, payload["spec_file_content"])

    def test_argument_errors_exit_two_without_launching_orca(self) -> None:
        cases = {
            "缺少 --effort": ["--agent", "codex", "--model", "gpt-6.2-sol"],
            "缺少 -- 分隔符": [*AGENT_ARGS, "--task", "task_example"],
            "缺少 agent": [
                "--agent", " ", "--model", "gpt-6.2-sol",
                "--effort", "medium", "--", "--task", "task_example",
            ],
            "-- 后夹带 --model": [
                *AGENT_ARGS, "--", "--task", "task_example", "--model=implicit",
            ],
            "-- 后夹带 --terminal": [
                *AGENT_ARGS, "--", "--task", "task_example",
                "--terminal", "terminal_example",
            ],
        }
        for name, argv in cases.items():
            with self.subTest(case=name):
                self.out.unlink(missing_ok=True)
                result = self.dispatch(*argv)
                self.assertEqual(2, result.returncode, result.stderr)
                self.assertIn("error:", result.stderr)
                self.assertFalse(self.out.exists(), "参数错误不应启动 Orca")

    def test_missing_orca_exits_127(self) -> None:
        result = self.dispatch(
            *AGENT_ARGS, "--", "--task", "task_example",
            orca=str(self.tmp / "missing-orca.exe"),
        )
        self.assertEqual(127, result.returncode)
        self.assertIn("无法启动 Orca", result.stderr)
        self.assertFalse(self.out.exists())

    def test_orca_nonzero_exit_is_passed_through(self) -> None:
        worker_args = ["--spec", '含 "引号" 与 {"k": "值"} 的正文']
        result = self.dispatch(*AGENT_ARGS, "--", *worker_args, exit_code=17)
        self.assertEqual(17, result.returncode)
        self.assertEqual(
            ["orchestration", "worker-start", *AGENT_ARGS, *worker_args],
            self.payload()["argv"],
        )

    def test_dispatch_retry_uses_original_workspace_or_fails_before_launch(self) -> None:
        retry = [*AGENT_ARGS, "--", "--task", "task_example", "--retry-of", "ctx_original"]
        invalid = self.dispatch(*retry, "--worktree=new-child")
        self.assertEqual(2, invalid.returncode, invalid.stderr)
        self.assertFalse(self.out.exists())
        result = self.dispatch(*retry)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual(
            ["orchestration", "worker-start", *AGENT_ARGS, "--task", "task_example", "--retry-of", "ctx_original"],
            self.payload()["argv"],
        )


if __name__ == "__main__":
    unittest.main()
