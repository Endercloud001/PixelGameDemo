#!/usr/bin/env python3
"""用 GODOT_BIN 在导入后的源码工程运行主流程烟测。"""

import os
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
REQUIRED = (
    r"runtime exported=false\b.*",
    r"settlement=pass m=[1-9]\d*",
    r"route_nodes=24\b.*",
    r"restart currency=99 health=30",
    r"PASS",
)


def check_result(code: int, stdout: str, stderr: str) -> int:
    if code:
        return code
    if re.search(r"\bERROR:|SMOKE_RUN FAIL\b", stdout + "\n" + stderr):
        return 1
    lines = stdout.splitlines()
    for marker in REQUIRED:
        if not any(re.fullmatch("SMOKE_RUN " + marker, line) for line in lines):
            return 1
    return 0


def main() -> int:
    # 不传存档参数，让场景独占随机临时路径并自行清理。预建目录只适用于冷续跑。
    command = [os.environ.get("GODOT_BIN") or "godot", "--headless", "--path", str(ROOT),
               "--fixed-fps", "60", "res://scenes/demo/run_flow_smoke.tscn"]
    result = subprocess.run(command, capture_output=True, encoding="utf-8", errors="replace", timeout=90)
    print(result.stdout, end="")
    print(result.stderr, end="", file=sys.stderr)
    code = check_result(result.returncode, result.stdout, result.stderr)
    print(f"source_smoke native_exit={result.returncode} gate_exit={code}")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
