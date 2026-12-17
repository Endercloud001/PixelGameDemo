"""从仓库根目录执行 Godot 4.3 护栏，验证源码范围、行号和索引内容。"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


CHECK = Path(__file__).with_name("check_godot43_api.py").resolve()


class Godot43Case(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env["PYTHONUTF8"] = "1"
        self.git("init", "-q")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, env=self.env, check=True)

    def write(self, path, text):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")

    def scan(self, *args):
        return subprocess.run([sys.executable, "-B", str(CHECK), *args], cwd=self.root,
                              env=self.env, capture_output=True, encoding="utf-8")

    def test_forbidden_api_and_uid(self):
        cases = {
            "AUDIO-LINEAR": ["p.volume_linear = v", "AudioServer.set_bus_volume_linear (0, v)"],
            "TYPED-DICT": ["var d: Dictionary [String, int]"],
            "ABSTRACT": ["@abstract"],
            "VARARGS": ["func collect(first, ...values):"],
            "DUP-DEEP": ["r.duplicate_deep()", "Resource.DEEP_DUPLICATE_ALL"],
            "SCENE-API": ["tree.scene_changed", "tree.change_scene_to_node(n)"],
            "TWEEN-AWAIT": ["t.tween_await()", "var task: AwaitTweener"],
            "CONTROL-46": ["p.pivot_offset_ratio", "p.offset_transform_x", "VirtualJoystick.new()"],
            "ONEWAY-DIR": ["shape.one_way_collision_direction"],
        }
        lines = [(rule, code) for rule, examples in cases.items() for code in examples]
        self.write("scripts/子目录/a.gd", "\n".join(code for _, code in lines))
        self.write("tests/t.gd", "@abstract")
        self.write("prototypes/p.gdshader", "uniform float volume_linear;")
        self.write("other/a.gd.uid", "")
        self.write("scripts/f.gdshader.uid", "")
        result = self.scan()
        self.assertEqual(1, result.returncode, result.stderr)
        for number, (rule, _) in enumerate(lines, 1):
            self.assertIn(f"scripts/子目录/a.gd:{number}: G43-{rule}", result.stderr)
        self.assertIn("tests/t.gd:1: G43-ABSTRACT", result.stderr)
        self.assertIn("prototypes/p.gdshader:1: G43-AUDIO-LINEAR", result.stderr)
        for path in ("other/a.gd.uid", "scripts/f.gdshader.uid"):
            self.assertIn(f"{path}: G43-SCRIPT-UID", result.stderr)

    def test_ignore_literals_comments_and_unrelated_files(self):
        self.write("scripts/a.gd", r'''
# "@abstract"
p.volume_db = linear_to_db(v) # volume_linear
var a = 'VirtualJoystick # @abstract'
var b = "escaped \" Dictionary[String, int]"
var c = """foo
r.duplicate_deep() # volume_linear
"""
var volume_linearized = 1
var scene_changed = "a"
client.set_timeout(5)
await tween.finished
''')
        self.write("tests/b.gd", "var d = '''\n@abstract\n'''\n")
        self.write("prototypes/a.gdshader", '/*\nvolume_linear\n*/ // VirtualJoystick\n#include "volume_linear"\n')
        self.write("addons/b.gd", "@abstract")
        self.write("scripts/a.gd.txt", "@abstract")
        self.write("scripts/texture.png.uid", "")
        self.write(".gitignore", "ignored/\n")
        self.write("ignored/b.gd.uid", "")
        result = self.scan()
        self.assertEqual(0, result.returncode, result.stderr)

    def test_keep_code_after_literals_and_comments(self):
        self.write("tests/t.gd", 'print("""#\n"""); p.volume_linear = 1')
        self.write("scripts/a.gdshader", "/* //\n*/ uniform float volume_linear;")
        result = self.scan()
        self.assertEqual(1, result.returncode)
        for path in ("tests/t.gd", "scripts/a.gdshader"):
            self.assertIn(f"{path}:2: G43-AUDIO-LINEAR", result.stderr)
        self.assertEqual(2, result.stderr.count("G43-"))

    def test_staged_content_wins_over_working_copy(self):
        self.write("scripts/a.gd", "@abstract")
        self.write("assets/a.gd.uid", "")
        self.git("add", "scripts", "assets")
        self.write("scripts/a.gd", "# ok")
        (self.root / "assets/a.gd.uid").unlink()
        self.write("tests/untracked.gd", "VirtualJoystick.new()")
        result = self.scan("--staged")
        self.assertEqual(1, result.returncode)
        self.assertIn("G43-ABSTRACT", result.stderr)
        self.assertIn("G43-SCRIPT-UID", result.stderr)
        self.assertNotIn("untracked", result.stderr)
