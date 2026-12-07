#!/usr/bin/env python3
"""scripts/hooks/check_archived_readonly.py 与 scripts/sync_issue_deps.py 的行为测试。

归档守卫的每个场景都在临时 git 仓库里真实执行 git 命令，不依赖当前工作区状态。
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOKS_DIR = Path(__file__).resolve().parent
CHECK = HOOKS_DIR / "check_archived_readonly.py"
ROOT = HOOKS_DIR.parents[1]
SYNC = ROOT / "scripts" / "sync_issue_deps.py"
DEFAULT_SOURCE = (
    ROOT / "docs" / "archived" / "vs1-vs2" / "vertical-slice-1.tickets.json"
)

ARCHIVED_FILE = "docs/archived/vs1-vs2/old.md"
BIG_TEXT = "".join(f"line {i}\n" for i in range(40))


_STRIPPED_ENV_KEYS = {
    "ALLOW_ARCHIVED_EDIT",
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_COMMON_DIR",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_PREFIX",
}


def run(cmd: list[str], cwd: Path | None = None, env: dict | None = None):
    child_env = {k: v for k, v in os.environ.items() if k not in _STRIPPED_ENV_KEYS}
    # Windows 控制台默认用本地代码页；固定 UTF-8，避免中文输出在管道里解码失败。
    child_env["PYTHONUTF8"] = "1"
    child_env["PYTHONIOENCODING"] = "utf-8"
    if env:
        child_env.update(env)
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=child_env,
    )


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def git(root: Path, *args: str):
    result = run(["git", "-C", str(root), *args])
    if result.returncode != 0:
        raise AssertionError(
            f"git {' '.join(args)} 失败（{result.returncode}）：{result.stderr}"
        )
    return result


class ArchivedGuardCase(unittest.TestCase):
    """每个用例一个临时仓库，保证与真实工作区彻底隔离。"""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmp.name)
        git(self.repo, "init", "-q", "-b", "main")
        git(self.repo, "config", "user.name", "Archived Guard Test")
        git(self.repo, "config", "user.email", "archived-guard@example.com")
        git(self.repo, "config", "commit.gpgsign", "false")
        git(self.repo, "config", "core.autocrlf", "false")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def commit(self, message: str = "commit") -> None:
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", message)

    def check(self, *args: str, allow: bool = False):
        env = {"ALLOW_ARCHIVED_EDIT": "1"} if allow else {}
        return run(
            [sys.executable, "-B", str(CHECK), "--repo", str(self.repo), *args],
            env=env,
        )

    def seed_base(self) -> None:
        write(self.repo / "README.md", "base\n")
        write(self.repo / ARCHIVED_FILE, BIG_TEXT)
        self.commit("base")

    # 1. 新增归档文件放行
    def test_added_archived_file_is_allowed(self) -> None:
        self.seed_base()
        write(self.repo / "docs/archived/vs1-vs2/new.md", "新归档\n")
        git(self.repo, "add", "-A")
        result = self.check("--staged")
        self.assertEqual(0, result.returncode, result.stderr)

    # 2. 纯 git mv 迁入放行，且 git 识别为 R100
    def test_pure_move_into_archive_is_allowed(self) -> None:
        self.seed_base()
        write(self.repo / "docs/plans/minimal_bootup_plan.md", BIG_TEXT)
        self.commit("add plan")
        git(self.repo, "mv", "docs/plans/minimal_bootup_plan.md",
            "docs/archived/vs1-vs2/minimal_bootup_plan.md")
        status = git(self.repo, "diff", "--cached", "--name-status", "-M").stdout
        self.assertIn("R100\t", status)
        result = self.check("--staged")
        self.assertEqual(0, result.returncode, result.stderr)

    # 3. 修改已归档文件拦截
    def test_modified_archived_file_is_blocked(self) -> None:
        self.seed_base()
        write(self.repo / ARCHIVED_FILE, BIG_TEXT + "extra line\n")
        git(self.repo, "add", "-A")
        result = self.check("--staged")
        self.assertEqual(1, result.returncode, result.stdout)
        self.assertIn(ARCHIVED_FILE, result.stderr)
        self.assertIn("ALLOW_ARCHIVED_EDIT=1", result.stderr)

    # 4. 删除已归档文件拦截
    def test_deleted_archived_file_is_blocked(self) -> None:
        self.seed_base()
        git(self.repo, "rm", "-q", ARCHIVED_FILE)
        result = self.check("--staged")
        self.assertEqual(1, result.returncode, result.stdout)
        self.assertIn(ARCHIVED_FILE, result.stderr)

    # 5. 改内容迁入（相似度 < 100）拦截
    def test_move_with_content_change_is_blocked(self) -> None:
        write(self.repo / "docs/plans/vertical_slice_2_plan.md", BIG_TEXT)
        self.commit("add plan")
        (self.repo / "docs/archived/vs1-vs2").mkdir(parents=True, exist_ok=True)
        git(self.repo, "mv", "docs/plans/vertical_slice_2_plan.md",
            "docs/archived/vs1-vs2/vertical_slice_2_plan.md")
        moved = self.repo / "docs/archived/vs1-vs2/vertical_slice_2_plan.md"
        moved.write_text(
            BIG_TEXT.replace("line 20", "line 20 改过"), encoding="utf-8", newline="\n"
        )
        git(self.repo, "add", "-A")
        status = git(self.repo, "diff", "--cached", "--name-status", "-M").stdout
        self.assertRegex(status, r"R\d+\t")
        self.assertNotIn("R100\t", status)
        result = self.check("--staged")
        self.assertEqual(1, result.returncode, result.stdout)
        self.assertIn("改动了正文", result.stderr)

    # 6. 从归档区内移出拦截
    def test_move_out_of_archive_is_blocked(self) -> None:
        self.seed_base()
        (self.repo / "docs/plans").mkdir(parents=True, exist_ok=True)
        git(self.repo, "mv", ARCHIVED_FILE, "docs/plans/from_archive.md")
        result = self.check("--staged")
        self.assertEqual(1, result.returncode, result.stdout)
        self.assertIn("从归档区移出", result.stderr)

    # 7. ALLOW_ARCHIVED_EDIT=1 放行本地修改
    def test_allow_env_bypasses_staged_check(self) -> None:
        self.seed_base()
        write(self.repo / ARCHIVED_FILE, BIG_TEXT + "extra line\n")
        git(self.repo, "add", "-A")
        result = self.check("--staged", allow=True)
        self.assertEqual(0, result.returncode, result.stderr)

    # 8. --base/--head 下提交说明含 [allow-archived-edit] 放行
    def test_base_head_marker_bypasses(self) -> None:
        self.seed_base()
        git(self.repo, "checkout", "-q", "-b", "feature")
        write(self.repo / ARCHIVED_FILE, BIG_TEXT + "extra line\n")
        self.commit("更新归档快照 [allow-archived-edit] 例外")
        result = self.check("--base", "main", "--head", "feature")
        self.assertEqual(0, result.returncode, result.stderr)

    # 9. --base/--head 无豁免标记时拦截
    def test_base_head_without_marker_blocks(self) -> None:
        self.seed_base()
        git(self.repo, "checkout", "-q", "-b", "feature")
        write(self.repo / ARCHIVED_FILE, BIG_TEXT + "extra line\n")
        self.commit("更新归档快照")
        result = self.check("--base", "main", "--head", "feature")
        self.assertEqual(1, result.returncode, result.stdout)
        self.assertIn(ARCHIVED_FILE, result.stderr)
        self.assertIn("[allow-archived-edit]", result.stderr)

    # 10. 正文句中顺带提及 [allow-archived-edit] 不应误豁免
    def test_prose_mention_in_body_does_not_bypass(self) -> None:
        self.seed_base()
        git(self.repo, "checkout", "-q", "-b", "feature")
        write(self.repo / ARCHIVED_FILE, BIG_TEXT + "extra line\n")
        git(self.repo, "add", "-A")
        git(
            self.repo,
            "commit",
            "-q",
            "-m",
            "docs: 更新归档守卫说明",
            "-m",
            "- 仅在说明里提及 [allow-archived-edit] 豁免机制",
        )
        result = self.check("--base", "main", "--head", "feature")
        self.assertEqual(1, result.returncode, result.stdout)

    # 11. cp1252 控制台编码下不因打印中文而崩溃
    def test_cp1252_console_encoding_does_not_crash(self) -> None:
        self.seed_base()
        git(self.repo, "checkout", "-q", "-b", "feature")
        write(self.repo / "README.md", "updated\n")
        self.commit("update readme")
        child_env = {
            k: v
            for k, v in os.environ.items()
            if k not in _STRIPPED_ENV_KEYS and k != "PYTHONUTF8"
        }
        child_env["PYTHONIOENCODING"] = "cp1252"
        result = subprocess.run(
            [
                sys.executable,
                "-B",
                str(CHECK),
                "--repo",
                str(self.repo),
                "--base",
                "main",
                "--head",
                "feature",
            ],
            capture_output=True,
            env=child_env,
        )
        self.assertEqual(
            0,
            result.returncode,
            result.stderr.decode("utf-8", errors="replace"),
        )


class SyncIssueDepsCase(unittest.TestCase):
    """sync_issue_deps.py 的 --source 接口契约。"""

    def test_help_exits_zero_and_documents_source(self) -> None:
        result = run([sys.executable, "-B", str(SYNC), "--help"])
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertIn("--source", result.stdout)

    def test_default_source_is_archived_vs1_tickets(self) -> None:
        self.assertTrue(
            DEFAULT_SOURCE.is_file(),
            f"默认源文件应已归档：{DEFAULT_SOURCE}",
        )
        self.assertEqual(
            "vertical-slice-1.tickets.json", DEFAULT_SOURCE.name
        )

    def test_missing_source_exits_two_with_clear_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "missing.tickets.json"
            result = run(
                [
                    sys.executable,
                    "-B",
                    str(SYNC),
                    "--dry-run",
                    "--source",
                    str(missing),
                ]
            )
        self.assertEqual(2, result.returncode)
        self.assertIn(str(missing), result.stderr)
        self.assertIn("不存在", result.stderr)


if __name__ == "__main__":
    unittest.main()
