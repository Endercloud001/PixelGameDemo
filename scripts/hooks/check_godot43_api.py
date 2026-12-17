#!/usr/bin/env python3
"""在仓库根目录检查 Godot 4.3.stable 禁用 API 和脚本 UID。"""

import argparse
from pathlib import Path
import re
import subprocess
import sys


RULES = (
    ("AUDIO-LINEAR", r"\bvolume_linear\b|\bset_bus_volume_linear\s*\(",
     "改用 volume_db = linear_to_db(v) 或 AudioServer.set_bus_volume_db()"),
    ("TYPED-DICT", r"\bDictionary\s*\[", "使用无类型参数 Dictionary"),
    ("ABSTRACT", r"@abstract\b", "使用常规基类约定"),
    ("VARARGS", r"\.\.\.\s*\w+", "使用显式参数列表或 Array"),
    ("DUP-DEEP", r"\bduplicate_deep\s*\(|\bDEEP_DUPLICATE_ALL\b",
     "使用 duplicate(true) 并显式克隆嵌套字段"),
    ("SCENE-API", r"\.\s*scene_changed\b|\bchange_scene_to_node\s*\(",
     "使用 change_scene_to_file()、change_scene_to_packed() 或 RunController"),
    ("TWEEN-AWAIT", r"\btween_await\s*\(|\bAwaitTweener\b",
     "使用 await tween.finished，超时交给 SceneTreeTimer"),
    ("CONTROL-46", r"\bpivot_offset_ratio\b|\boffset_transform_|\bVirtualJoystick\b",
     "使用 pivot_offset = size / 2 和已有 touch_controls.tscn"),
    ("ONEWAY-DIR", r"\bone_way_collision_direction\b", "旋转碰撞节点调整单向阻挡方向"),
)


# 按顺序整体消费字符串或注释，避免字符串里的 # 或注释里的引号吞掉后续代码。
STRING = r'''(?P<quote>"""|\'\'\'|"|')(?:(?!(?P=quote))[^\\]|\\[\s\S])*(?P=quote)'''
GD_SKIP = re.compile(r"#[^\n]*|" + STRING)
SHADER_SKIP = re.compile(r"//[^\n]*|/\*[\s\S]*?\*/|" + STRING)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--staged", action="store_true", help="只检查本次提交的索引内容")
    staged = parser.parse_args().staged
    command = (["diff", "--cached", "--name-only", "--diff-filter=ACMR"] if staged
               else ["ls-files", "-co", "--exclude-standard"])
    files = subprocess.check_output(["git", *command, "-z"])
    errors = 0
    scanned = 0
    for path in files.decode("utf-8").split("\0"):
        if not path.endswith((".gd", ".gdshader", ".gd.uid", ".gdshader.uid")):
            continue
        if not staged and not Path(path).is_file():
            continue
        if path.endswith((".gd.uid", ".gdshader.uid")):
            print(f"{path}: G43-SCRIPT-UID 删除 4.4+ 脚本或着色器 UID 伴随文件", file=sys.stderr)
            errors += 1
            continue
        if not path.startswith(("scripts/", "tests/", "prototypes/")):
            continue
        scanned += 1
        raw = subprocess.check_output(["git", "show", ":" + path]) if staged else Path(path).read_bytes()
        skip = GD_SKIP if path.endswith(".gd") else SHADER_SKIP
        source = skip.sub(lambda m: " " + "\n" * m[0].count("\n"), raw.decode("utf-8-sig"))
        for rule, pattern, hint in RULES:
            for match in re.finditer(pattern, source):
                line = source.count("\n", 0, match.start()) + 1
                print(f"{path}:{line}: G43-{rule} {hint}", file=sys.stderr)
                errors += 1
    print(f"godot43_api files={scanned} errors={errors}")
    return int(errors > 0)


if __name__ == "__main__":
    sys.stderr.reconfigure(encoding="utf-8")
    raise SystemExit(main())
