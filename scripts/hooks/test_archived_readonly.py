#!/usr/bin/env python3
"""scripts/hooks/check_archived_readonly.py 与 scripts/sync_issue_deps.py 的行为测试。

归档守卫的每个场景都在临时 git 仓库里真实执行 git 命令，不依赖当前工作区状态。
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

HOOKS_DIR = Path(__file__).resolve().parent
CHECK = HOOKS_DIR / "check_archived_readonly.py"
ROOT = HOOKS_DIR.parents[1]
PRE_COMMIT = ROOT / ".githooks" / "pre-commit"
SYNC = ROOT / "scripts" / "sync_issue_deps.py"
DEFAULT_SOURCE = (
    ROOT / "docs" / "archived" / "vs1-vs2" / "vertical-slice-1.tickets.json"
)

ARCHIVED_FILE = "docs/archived/vs1-vs2/old.md"
CHINESE_ARCHIVED_FILE = "docs/archived/中文目录/旧档.md"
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


def child_env(overrides: dict | None = None) -> dict:
    """构造子进程环境：统一剥离会指向父仓库的 Git 变量。

    这是本文件唯一的子进程环境构造入口，任何用例都不得自行拼装环境，否则
    hook 触发时继承的 ``GIT_DIR`` 等变量会让临时仓库的 git 命令落到父仓库。
    """
    child = {k: v for k, v in os.environ.items() if k not in _STRIPPED_ENV_KEYS}
    # 固定 UTF-8，避免中文输出在管道里按本地代码页解码失败；用例可覆盖。
    child["PYTHONUTF8"] = "1"
    child["PYTHONIOENCODING"] = "utf-8"
    if overrides:
        child.update(overrides)
    return child


def run(cmd: list[str], cwd: Path | None = None, env: dict | None = None):
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=child_env(env),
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
        self.root = Path(self._tmp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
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
        write(self.repo / CHINESE_ARCHIVED_FILE, BIG_TEXT)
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
        result = run(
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
            env={"PYTHONIOENCODING": "cp1252", "PYTHONUTF8": "0"},
        )
        self.assertEqual(0, result.returncode, result.stderr)

    # 12. cp1252 控制台下中文路径与中文诊断完整输出
    def test_cp1252_console_prints_chinese_path_and_diagnostic(self) -> None:
        self.seed_base()
        write(self.repo / CHINESE_ARCHIVED_FILE, BIG_TEXT + "改过\n")
        git(self.repo, "add", "-A")
        result = run(
            [sys.executable, "-B", str(CHECK), "--repo", str(self.repo), "--staged"],
            env={"PYTHONIOENCODING": "cp1252", "PYTHONUTF8": "0"},
        )
        self.assertEqual(1, result.returncode, result.stderr)
        self.assertIn("中文目录", result.stderr)
        self.assertIn("拦截", result.stderr)

    # 13. 唯一环境入口剥离全部父仓库 Git 变量
    def test_child_env_strips_inherited_git_variables(self) -> None:
        probe = (
            "import json, os, sys; "
            "print(json.dumps({k: os.environ.get(k) for k in sys.argv[1:]}))"
        )
        poisoned = {key: str(self.repo / "poison") for key in _STRIPPED_ENV_KEYS}
        with patch.dict(os.environ, poisoned):
            result = run([sys.executable, "-c", probe, *sorted(_STRIPPED_ENV_KEYS)])
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual(
            {key: None for key in _STRIPPED_ENV_KEYS}, json.loads(result.stdout)
        )

    def test_pre_commit_selects_working_python_and_runs_all_checks(self) -> None:
        self.install_pre_commit(self.repo)
        expected = [
            "-B scripts/hooks/check_archived_readonly.py --staged",
            "-B scripts/hooks/check_godot43_api.py --staged",
            "-B scripts/tools/check_art_budget.py",
            "-B scripts/tools/check_art_quality.py",
            "-B scripts/tools/subset_ui_font.py --check",
            "-B -m unittest discover -s scripts/hooks -v",
            "-B -m unittest discover -s scripts/tools -v",
        ]
        # 用 Git 自带的 sh，避免 Windows PATH 没有 sh。只在解释器入口内恢复 git 等工具。
        alias = 'alias.test-hook=!export ORIGINAL_PATH="$PATH"; PATH="$PWD/$TOOLS"; exec /bin/sh .githooks/pre-commit'
        for commands, selected, status in (
            (["python3"], "python3", 0),
            (["python"], "python", 0),
            (["python", "python3"], "python", 0),
            (["python", "python3"], "python3", 1),
            ([], None, 1),
        ):
            with self.subTest(commands=commands, selected=selected):
                bin_dir = self.repo / f"bin-{len(commands)}-{selected}"
                bin_dir.mkdir()
                for name in commands:
                    script = bin_dir / name
                    # 模拟无效的商店别名，或记录实际调用并转发到当前解释器。
                    body = "exit 127\n" if name != selected else (
                        'case "$*" in *"-c "*) ;; *) echo "$*" >> calls ;; esac\n'
                        'export PATH="$ORIGINAL_PATH"\n'
                        'exec "$TEST_PYTHON" "$@"\n'
                    )
                    write(script, "#!/bin/sh\n" + body)
                    script.chmod(0o755)
                if status and selected:
                    write(self.repo / "scripts/tools/check_art_budget.py", "raise SystemExit(7)\n")
                result = run(["git", "-c", alias, "test-hook"], cwd=self.repo,
                             env={"TEST_PYTHON": Path(sys.executable).as_posix(), "TOOLS": bin_dir.name})
                calls = self.repo / "calls"
                actual = calls.read_text("utf-8").splitlines() if calls.exists() else []
                calls.unlink(missing_ok=True)
                self.assertEqual(status, result.returncode, result.stderr)
                self.assertEqual(expected if selected else [], actual, result.stderr)

    # 14. 真实 linked worktree 提交 hook 不受父仓库环境影响
    def test_linked_worktree_hook_keeps_parent_head_and_index_untouched(self) -> None:
        self.seed_base()
        linked = self.root / "linked"
        git(self.repo, "worktree", "add", "-q", "-b", "linked", str(linked))
        self.install_pre_commit(linked)
        parent_head = git(self.repo, "rev-parse", "HEAD").stdout
        parent_index = (self.repo / ".git" / "index").read_bytes()
        # 模拟 git 触发 hook 时注入的仓库环境：linked 的 gitdir 与索引都在父仓库 .git 下。
        hook_env = {
            "GIT_DIR": self.rev_parse(linked, "--git-dir"),
            "GIT_INDEX_FILE": self.rev_parse(linked, "--git-path", "index"),
            "GIT_WORK_TREE": str(linked),
            "GIT_COMMON_DIR": self.rev_parse(linked, "--git-common-dir"),
            "GIT_PREFIX": "",
        }

        # 1. 正常提交放行，HEAD 与索引更新在 linked worktree 自身。
        write(linked / "README.md", "linked change\n")
        git(linked, "add", "-A")
        allowed = run(
            ["git", "-C", str(linked), "commit", "-q", "-m", "linked commit"],
            env=hook_env,
        )
        self.assertEqual(0, allowed.returncode, allowed.stderr)
        self.assertIn("[archived-readonly] 通过", allowed.stderr)
        linked_head = git(linked, "rev-parse", "HEAD").stdout
        self.assertNotEqual(parent_head, linked_head)
        self.assertEqual("", git(linked, "diff", "--cached", "--name-status").stdout)

        # 2. 修改归档文档被真实 hook 拦截，HEAD 不前进且改动保留在 linked 索引。
        write(linked / ARCHIVED_FILE, BIG_TEXT + "改过\n")
        git(linked, "add", "-A")
        blocked = run(
            ["git", "-C", str(linked), "commit", "-q", "-m", "bad"],
            env=hook_env,
        )
        self.assertNotEqual(0, blocked.returncode, blocked.stdout)
        self.assertIn("[archived-readonly] 拦截", blocked.stderr)
        self.assertIn(ARCHIVED_FILE, blocked.stderr)
        self.assertEqual(linked_head, git(linked, "rev-parse", "HEAD").stdout)
        self.assertIn(
            f"M\t{ARCHIVED_FILE}",
            git(linked, "diff", "--cached", "--name-status").stdout,
        )

        # 3. 父仓库 HEAD 与索引丝毫未变。
        self.assertEqual(parent_head, git(self.repo, "rev-parse", "HEAD").stdout)
        self.assertEqual(parent_index, (self.repo / ".git" / "index").read_bytes())
        self.assertEqual("", git(self.repo, "status", "--porcelain").stdout)

    def rev_parse(self, worktree: Path, *args: str) -> str:
        output = git(
            worktree, "rev-parse", "--path-format=absolute", *args
        ).stdout
        return output.strip()

    def install_pre_commit(self, worktree: Path) -> None:
        """复制真实 pre-commit 与守卫脚本，并放入最小桩单测避免 Python 3.12+ 空发现退出码 5 与递归。"""
        (worktree / ".githooks").mkdir()
        hook = worktree / ".githooks" / "pre-commit"
        shutil.copyfile(PRE_COMMIT, hook)
        hook.chmod(0o755)
        (worktree / "scripts" / "hooks").mkdir(parents=True)
        shutil.copyfile(CHECK, worktree / "scripts" / "hooks" / CHECK.name)
        api = HOOKS_DIR / "check_godot43_api.py"
        shutil.copyfile(api, worktree / "scripts" / "hooks" / api.name)
        (worktree / "scripts" / "tools").mkdir()
        # 归档夹具没有正式资产，离线门禁仅核对调用参数。
        for script, args in (("check_art_budget", []), ("check_art_quality", []),
                             ("subset_ui_font", ["--check"])):
            write(worktree / "scripts" / "tools" / f"{script}.py",
                  f"import sys\nassert sys.argv[1:] == {args!r}\n")
        stub = (
            "import unittest\n\n"
            "class StubCase(unittest.TestCase):\n"
            "    def test_ok(self) -> None:\n"
            "        self.assertTrue(True)\n"
        )
        write(worktree / "scripts" / "hooks" / "test_stub.py", stub)
        write(worktree / "scripts" / "tools" / "test_stub.py", stub)
        git(worktree, "config", "core.hooksPath", ".githooks")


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
