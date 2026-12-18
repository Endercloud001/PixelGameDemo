"""R6-4 可复跑诊断。先经 run_tests.ps1 导入资源，本工具不替代 S4。"""
import argparse
import json
import os
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path
from uuid import uuid4

SIGNALS = "res://addons/gdUnit4/src/core/GdUnitSignals.gd"
PROBE = "res://tests/support/gdunit_exit_probe.gd"


def diagnose(godot, directory, name, args):
    command = [godot, "--headless", "--verbose", "--path", ".", "-s", *args]
    log = directory / f"{name}.log"
    with log.open("wb") as stream:
        native = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT).returncode
    output = log.read_text(encoding="utf-8", errors="replace")
    resources = re.findall(r"^Resource still in use: (.+) \(.+\)$", output, re.M)
    instances = sorted(re.findall(r"^Leaked instance: ([^:]+):", output, re.M))
    result = dict(command=command, native_exit=native, resources=resources,
                  instances=instances, junit=None)
    result["script_errors"] = re.findall(r"^SCRIPT ERROR: .*", output, re.M)
    if name != "suite":
        result["probe"] = re.findall(r"^(?:singleton_id|meta_after)=.*", output, re.M)
    else:
        try:
            suites = ET.parse(directory / "report_1/results.xml").findall("testsuite")
            result["junit"] = {
                key: sum(int(s.attrib[key]) for s in suites)
                for key in ("tests", "failures", "errors", "skipped")
            }
        except (OSError, ET.ParseError, KeyError, ValueError) as error:
            result["junit_error"] = str(error)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full", action="store_true", help="改跑全部套件，仍只作诊断")
    options = parser.parse_args()
    godot = os.environ["GODOT_BIN"]
    directory = Path("reports/s7-g6-154") / f"exit-{uuid4().hex}"
    directory.mkdir(parents=True)
    suite = "res://tests" if options.full else "res://tests/test_run_state.gd"
    runs = {
        "control": [PROBE, "--", "--control"],
        "dispose": [PROBE],
        "suite": ["addons/gdUnit4/bin/GdUnitCmdTool.gd", "-a", suite,
                  "--ignoreHeadlessMode", "-rd", f"res://{directory.as_posix()}"],
    }
    summary = {
        "head": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
        "worktree_clean": not subprocess.check_output(["git", "status", "--porcelain"]),
        "godot": subprocess.check_output([godot, "--version"], text=True).strip(),
    }
    failed = False
    for name, args in runs.items():
        row = summary[name] = diagnose(godot, directory, name, args)
        counts = row["junit"]
        print(name, "native_exit=", row["native_exit"], "JUnit=", counts,
              "resources=", row["resources"], "instances=", row["instances"])
        failed |= row["native_exit"] != 0 or bool(row["script_errors"])
        if name != "suite":
            exists = "true" if name == "dispose" else "false"
            failed |= f"meta_after=false instance_exists={exists}" not in row["probe"]
        if name == "suite":
            failed |= not counts or counts["tests"] <= 0 or any(
                counts[k] for k in ("failures", "errors", "skipped"))
        expected = [] if name == "control" else [SIGNALS]
        failed |= row["resources"] != expected
        classes = ["GDScript", "GDScriptNativeClass", "RefCounted"] if expected else []
        failed |= row["instances"] != classes
        (directory / "summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(directory, "baseline=mismatch" if failed else "baseline=match (gdUnit4 leak remains)")
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
